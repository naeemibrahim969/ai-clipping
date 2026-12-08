package com.fog.myclipcraft.makingshortclips

import android.content.Context
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.CancellationException
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.ceil
import kotlin.math.floor

/** Decodes a selected video's first audio track to a temporary 16 kHz mono WAV. */
internal object OfflineAudioExtractor {
    private const val targetRate = 16_000
    private const val timeoutUs = 10_000L

    fun extract(
        context: Context,
        source: Uri,
        output: File,
        cancelled: AtomicBoolean,
    ): Long {
        var extractor: MediaExtractor? = null
        var decoder: MediaCodec? = null
        var outputBytes = 0L
        var wav: RandomAccessFile? = null

        try {
            output.parentFile?.mkdirs()
            val wavFile = RandomAccessFile(output, "rw").apply {
                setLength(0)
                write(ByteArray(44))
            }
            wav = wavFile

            val mediaExtractor = MediaExtractor().apply {
                setDataSource(context, source, emptyMap())
            }
            extractor = mediaExtractor
            var audioTrack = -1
            var inputFormat: MediaFormat? = null
            for (index in 0 until mediaExtractor.trackCount) {
                val format = mediaExtractor.getTrackFormat(index)
                val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("audio/")) {
                    audioTrack = index
                    inputFormat = format
                    break
                }
            }
            if (audioTrack < 0 || inputFormat == null) {
                throw IllegalArgumentException("This video does not contain an audio track.")
            }

            mediaExtractor.selectTrack(audioTrack)
            val mime = inputFormat.getString(MediaFormat.KEY_MIME)
                ?: throw IllegalArgumentException("The audio format could not be read.")
            val mediaDecoder = MediaCodec.createDecoderByType(mime)
            decoder = mediaDecoder
            mediaDecoder.configure(inputFormat, null, null, 0)
            mediaDecoder.start()

            var inputDone = false
            var outputDone = false
            var inputFramesSeen = 0L
            var nextOutputSourceFrame = 0L
            var outputRate = 0
            var outputChannels = 0
            var pcmEncoding = AudioFormat.ENCODING_PCM_16BIT
            val info = MediaCodec.BufferInfo()

            while (!outputDone) {
                if (cancelled.get()) throw CancellationException("Audio preparation cancelled.")

                if (!inputDone) {
                    val inputIndex = mediaDecoder.dequeueInputBuffer(timeoutUs)
                    if (inputIndex >= 0) {
                        val input = mediaDecoder.getInputBuffer(inputIndex)
                            ?: throw IllegalStateException("The audio decoder returned no input buffer.")
                        input.clear()
                        val sampleSize = mediaExtractor.readSampleData(input, 0)
                        if (sampleSize < 0) {
                            mediaDecoder.queueInputBuffer(
                                inputIndex,
                                0,
                                0,
                                0,
                                MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                            )
                            inputDone = true
                        } else {
                            mediaDecoder.queueInputBuffer(
                                inputIndex,
                                0,
                                sampleSize,
                                mediaExtractor.sampleTime.coerceAtLeast(0L),
                                0,
                            )
                            mediaExtractor.advance()
                        }
                    }
                }

                when (val outputIndex = mediaDecoder.dequeueOutputBuffer(info, timeoutUs)) {
                    MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        val format = mediaDecoder.outputFormat
                        outputRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        outputChannels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        pcmEncoding = if (format.containsKey(MediaFormat.KEY_PCM_ENCODING)) {
                            format.getInteger(MediaFormat.KEY_PCM_ENCODING)
                        } else {
                            AudioFormat.ENCODING_PCM_16BIT
                        }
                    }

                    MediaCodec.INFO_TRY_AGAIN_LATER,
                    MediaCodec.INFO_OUTPUT_BUFFERS_CHANGED -> Unit

                    else -> if (outputIndex >= 0) {
                        if (info.size > 0) {
                            val buffer = mediaDecoder.getOutputBuffer(outputIndex)
                                ?: throw IllegalStateException("The audio decoder returned an empty buffer.")
                            if (outputRate <= 0 || outputChannels <= 0) {
                                val format = mediaDecoder.outputFormat
                                outputRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                                outputChannels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                                pcmEncoding = if (format.containsKey(MediaFormat.KEY_PCM_ENCODING)) {
                                    format.getInteger(MediaFormat.KEY_PCM_ENCODING)
                                } else {
                                    AudioFormat.ENCODING_PCM_16BIT
                                }
                            }
                            val sampleBytes = when (pcmEncoding) {
                                AudioFormat.ENCODING_PCM_16BIT -> 2
                                AudioFormat.ENCODING_PCM_FLOAT -> 4
                                else -> throw IllegalArgumentException(
                                    "This phone returned an unsupported decoded audio format.",
                                )
                            }
                            val frameBytes = sampleBytes * outputChannels
                            val frameCount = info.size / frameBytes
                            val pcm = buffer.duplicate().order(ByteOrder.LITTLE_ENDIAN).apply {
                                position(info.offset)
                                limit(info.offset + frameCount * frameBytes)
                            }
                            val converted = ByteBuffer.allocate(
                                ceil(frameCount.toDouble() * targetRate / outputRate).toInt() * 2 + 4,
                            ).order(ByteOrder.LITTLE_ENDIAN)
                            var outputFramesWritten = outputBytes / 2
                            for (frame in 0 until frameCount) {
                                val globalFrame = inputFramesSeen + frame
                                var mono = 0.0
                                repeat(outputChannels) {
                                    mono += if (pcmEncoding == AudioFormat.ENCODING_PCM_FLOAT) {
                                        pcm.getFloat().toDouble()
                                    } else {
                                        pcm.getShort() / 32768.0
                                    }
                                }
                                mono /= outputChannels
                                if (nextOutputSourceFrame <= globalFrame) {
                                    val scaled = (mono * Short.MAX_VALUE)
                                        .toInt()
                                        .coerceIn(Short.MIN_VALUE.toInt(), Short.MAX_VALUE.toInt())
                                    converted.putShort(scaled.toShort())
                                    outputFramesWritten++
                                    nextOutputSourceFrame = floor(
                                        outputFramesWritten.toDouble() * outputRate / targetRate,
                                    ).toLong()
                                }
                            }
                            inputFramesSeen += frameCount
                            val convertedSize = converted.position()
                            if (convertedSize > 0) {
                                wavFile.write(converted.array(), 0, convertedSize)
                                outputBytes += convertedSize
                            }
                        }
                        mediaDecoder.releaseOutputBuffer(outputIndex, false)
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) {
                            outputDone = true
                        }
                    }
                }
            }

            if (outputBytes == 0L) {
                throw IllegalArgumentException("No audio samples could be read from this video.")
            }
            writeHeader(wavFile, outputBytes)
            return outputBytes
        } catch (error: Exception) {
            output.delete()
            throw error
        } finally {
            try { decoder?.stop() } catch (_: Exception) { }
            try { decoder?.release() } catch (_: Exception) { }
            try { extractor?.release() } catch (_: Exception) { }
            try { wav?.close() } catch (_: Exception) { }
        }
    }

    private fun writeHeader(file: RandomAccessFile, dataBytes: Long) {
        if (dataBytes > Int.MAX_VALUE - 36) {
            throw IllegalArgumentException("The temporary audio file is too large to process.")
        }
        val header = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
        header.put("RIFF".toByteArray(Charsets.US_ASCII))
        header.putInt((36 + dataBytes).toInt())
        header.put("WAVE".toByteArray(Charsets.US_ASCII))
        header.put("fmt ".toByteArray(Charsets.US_ASCII))
        header.putInt(16)
        header.putShort(1)
        header.putShort(1)
        header.putInt(targetRate)
        header.putInt(targetRate * 2)
        header.putShort(2)
        header.putShort(16)
        header.put("data".toByteArray(Charsets.US_ASCII))
        header.putInt(dataBytes.toInt())
        file.seek(0)
        file.write(header.array())
    }
}
