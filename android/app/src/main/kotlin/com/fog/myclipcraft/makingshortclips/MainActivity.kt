package com.fog.myclipcraft.makingshortclips

import android.app.Activity
import android.content.Intent
import android.database.Cursor
import android.media.MediaCodec
import android.media.MediaExtractor
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import android.provider.OpenableColumns
import android.provider.MediaStore
import android.os.Build
import org.json.JSONObject
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import android.media.MediaFormat
import android.graphics.Color
import android.text.SpannableString
import android.text.style.BackgroundColorSpan
import android.text.style.ForegroundColorSpan
import android.text.style.AbsoluteSizeSpan
import android.text.style.StyleSpan
import android.graphics.Typeface
import java.io.File
import java.nio.ByteBuffer
import java.util.UUID
import java.util.concurrent.CancellationException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.OverlayEffect
import androidx.media3.effect.Crop
import androidx.media3.effect.Presentation
import androidx.media3.effect.StaticOverlaySettings
import androidx.media3.effect.TextOverlay
import androidx.media3.effect.TextureOverlay
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "clipcraft/video_import"
    private val progressChannelName = "clipcraft/render_progress"
    private val pickerRequestCode = 7341
    private val galleryPermissionRequestCode = 7342
    private var pendingPickerResult: MethodChannel.Result? = null
    private var pendingGalleryResult: MethodChannel.Result? = null
    private var pendingGalleryPath: String? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val renderExecutor = Executors.newSingleThreadExecutor()
    private val renderJobs = ConcurrentHashMap<String, AtomicBoolean>()
    private val renderTransformers = ConcurrentHashMap<String, Transformer>()
    private val styledRenderResults = ConcurrentHashMap<String, MethodChannel.Result>()
    private val styledRenderOutputs = ConcurrentHashMap<String, File>()
    private val analysisExecutor = Executors.newSingleThreadExecutor()
    private val analysisJobs = ConcurrentHashMap<String, AtomicBoolean>()
    @Volatile private var renderEventSink: EventChannel.EventSink? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickVideo" -> launchVideoPicker(result)
                    "getAvailableBytes" -> result.success(availableBytes())
                    "listClips" -> result.success(listClips())
                    "getClipStorageBytes" -> result.success(clipStorageBytes())
                    "renameClip" -> renameClip(call.argument<String>("path"), call.argument<String>("name"), result)
                    "deleteClip" -> deleteClip(call.argument<String>("path"), result)
                    "clearClips" -> { File(filesDir, "clips").deleteRecursively(); result.success(null) }
                    "exportToGallery" -> exportToGallery(call.argument<String>("path"), result)
                    "cleanTemporaryFiles" -> { cleanTemporaryFiles(); result.success(null) }
                    "renderClip" -> startClipRender(call, result)
                    "cancelRender" -> cancelClipRender(call, result)
                    "prepareAudio" -> startAudioPreparation(call, result)
                    "cancelAudioPreparation" -> cancelAudioPreparation(call, result)
                    else -> result.notImplemented()
                }
            }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, progressChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    renderEventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    renderEventSink = null
                }
            })
    }

    private fun launchVideoPicker(result: MethodChannel.Result) {
        if (pendingPickerResult != null) {
            result.error("picker_busy", "A video picker is already open.", null)
            return
        }

        pendingPickerResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "video/*"
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
        }

        try {
            startActivityForResult(intent, pickerRequestCode)
        } catch (error: Exception) {
            pendingPickerResult = null
            result.error("picker_unavailable", "The video picker could not be opened.", error.message)
        }
    }

    @Deprecated("Uses the Activity result callback for the system document picker")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != pickerRequestCode) return

        val result = pendingPickerResult ?: return
        pendingPickerResult = null

        if (resultCode != Activity.RESULT_OK) {
            result.success(null)
            return
        }

        val uri = data?.data
        if (uri == null) {
            result.error("missing_uri", "The selected video could not be opened.", null)
            return
        }

        try {
            val readPermission =
                (data?.flags ?: 0) and Intent.FLAG_GRANT_READ_URI_PERMISSION
            if (readPermission != 0) {
                try {
                    contentResolver.takePersistableUriPermission(uri, readPermission)
                } catch (_: SecurityException) {
                    // Some document providers grant a temporary read-only URI.
                }
            }
            result.success(readVideoMetadata(uri))
        } catch (error: Exception) {
            result.error(
                "video_read_failed",
                "Could not read the selected video. Choose another file.",
                error.message,
            )
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != galleryPermissionRequestCode) return
        val result = pendingGalleryResult ?: return
        val path = pendingGalleryPath
        pendingGalleryResult = null
        pendingGalleryPath = null
        if (grantResults.firstOrNull() == android.content.pm.PackageManager.PERMISSION_GRANTED) exportToGalleryNow(path, result)
        else result.error("gallery_permission_denied", "Allow storage access to export this clip to Gallery.", null)
    }

    private fun readVideoMetadata(uri: Uri): Map<String, Any?> {
        var displayName = "Selected video"
        var sizeBytes = 0L
        var cursor: Cursor? = null
        try {
            cursor = contentResolver.query(uri, null, null, null, null)
            if (cursor?.moveToFirst() == true) {
                val nameColumn = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (nameColumn >= 0) displayName = cursor.getString(nameColumn) ?: displayName
                val sizeColumn = cursor.getColumnIndex(OpenableColumns.SIZE)
                if (sizeColumn >= 0 && !cursor.isNull(sizeColumn)) {
                    sizeBytes = cursor.getLong(sizeColumn)
                }
            }
        } finally {
            cursor?.close()
        }

        val retriever = MediaMetadataRetriever()
        val durationMs: Long
        val width: Int
        val height: Int
        try {
            retriever.setDataSource(this, uri)
            durationMs = retriever.extractMetadata(
                MediaMetadataRetriever.METADATA_KEY_DURATION,
            )?.toLongOrNull() ?: 0L
            width = retriever.extractMetadata(
                MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH,
            )?.toIntOrNull() ?: 0
            height = retriever.extractMetadata(
                MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT,
            )?.toIntOrNull() ?: 0
        } finally {
            retriever.release()
        }

        val availableBytes = availableBytes()
        return mapOf(
            "uri" to uri.toString(),
            "name" to displayName,
            "mimeType" to (contentResolver.getType(uri) ?: "video/*"),
            "sizeBytes" to sizeBytes,
            "durationMs" to durationMs,
            "width" to width,
            "height" to height,
            "availableBytes" to availableBytes,
        )
    }

    private fun availableBytes(): Long = StatFs(filesDir.absolutePath).availableBytes

    private fun startClipRender(call: io.flutter.plugin.common.MethodCall, result: MethodChannel.Result) {
        val jobId = call.argument<String>("jobId")
        val sourceUri = call.argument<String>("uri")
        val sourceName = call.argument<String>("sourceName") ?: "Video"
        val startUs = call.argument<Number>("startUs")?.toLong()
        val endUs = call.argument<Number>("endUs")?.toLong()
        val requiredBytes = call.argument<Number>("requiredBytes")?.toLong() ?: 0L

        if (jobId.isNullOrBlank() || sourceUri.isNullOrBlank() || startUs == null || endUs == null || endUs <= startUs) {
            result.error("invalid_range", "Choose a valid clip range.", null)
            return
        }
        if (availableBytes() < requiredBytes) {
            result.error("insufficient_storage", "There is not enough free storage for this clip.", null)
            return
        }

        val cancelled = AtomicBoolean(false)
        if (renderJobs.putIfAbsent(jobId, cancelled) != null) {
            result.error("duplicate_job", "This clip is already being rendered.", null)
            return
        }

        val hook = call.argument<String>("hook").orEmpty()
        val caption = call.argument<String>("caption").orEmpty()
        val aspectRatio = call.argument<Number>("aspectRatio")?.toFloat() ?: (16f / 9f)
        val aspectRatioLabel = call.argument<String>("aspectRatioLabel") ?: "16:9"
        val reframeX = call.argument<Number>("reframeX")?.toFloat()?.coerceIn(-1f, 1f) ?: 0f
        if (hook.isNotBlank() || caption.isNotBlank() || kotlin.math.abs(aspectRatio - 16f / 9f) > .01f) {
            startStyledClipRender(
                jobId, sourceUri, sourceName, startUs, endUs, requiredBytes,
                hook, caption, aspectRatio, aspectRatioLabel, reframeX, cancelled, result,
            )
            return
        }

        renderExecutor.execute {
            renderClip(jobId, sourceUri, sourceName, startUs, endUs, cancelled, result)
        }
    }

    private fun cancelClipRender(call: io.flutter.plugin.common.MethodCall, result: MethodChannel.Result) {
        val jobId = call.argument<String>("jobId")
        val cancelled = jobId?.let { renderJobs[it] }
        cancelled?.set(true)
        jobId?.let { id ->
            renderTransformers[id]?.cancel()
            val styledResult = styledRenderResults.remove(id)
            if (styledResult != null) {
                styledRenderOutputs.remove(id)?.delete()
                renderTransformers.remove(id)
                renderJobs.remove(id)
                styledResult.error("cancelled", "Rendering was cancelled.", null)
            }
        }
        result.success(cancelled != null)
    }

    @OptIn(UnstableApi::class)
    private fun startStyledClipRender(
        jobId: String,
        sourceUri: String,
        sourceName: String,
        startUs: Long,
        endUs: Long,
        requiredBytes: Long,
        hook: String,
        caption: String,
        aspectRatio: Float,
        aspectRatioLabel: String,
        reframeX: Float,
        cancelled: AtomicBoolean,
        result: MethodChannel.Result,
    ) {
        val sourceFolder = safeFolderName(sourceName)
        val outputFolder = File(File(filesDir, "clips"), sourceFolder)
        if (!outputFolder.exists() && !outputFolder.mkdirs()) {
            renderJobs.remove(jobId)
            result.error("render_failed", "Could not create the clips folder.", null)
            return
        }
        val outputFile = File(outputFolder, "clip_${System.currentTimeMillis()}_${UUID.randomUUID().toString().take(8)}.mp4")
        styledRenderResults[jobId] = result
        styledRenderOutputs[jobId] = outputFile
        try {
            val mediaItem = MediaItem.Builder()
                .setUri(Uri.parse(sourceUri))
                .setClippingConfiguration(
                    MediaItem.ClippingConfiguration.Builder()
                        .setStartPositionMs(startUs / 1000L)
                        .setEndPositionMs(endUs / 1000L)
                        .build(),
                )
                .build()
            val effects = mutableListOf<androidx.media3.common.Effect>()
            val retriever = MediaMetadataRetriever()
            val (sourceWidth, sourceHeight) = try {
                retriever.setDataSource(this, Uri.parse(sourceUri))
                val width = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toFloatOrNull() ?: 0f
                val height = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toFloatOrNull() ?: 0f
                val rotation = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
                if (rotation == 90 || rotation == 270) height to width else width to height
            } finally {
                retriever.release()
            }
            val sourceAspect = if (sourceHeight > 0f) sourceWidth / sourceHeight else aspectRatio
            if (sourceAspect > aspectRatio) {
                val visibleWidth = (aspectRatio / sourceAspect).coerceIn(0.01f, 1f)
                val left = -1f + (1f - visibleWidth) * (reframeX + 1f)
                effects.add(Crop(left, left + 2f * visibleWidth, -1f, 1f))
            } else if (sourceAspect < aspectRatio) {
                val visibleHeight = (sourceAspect / aspectRatio).coerceIn(0.01f, 1f)
                val bottom = -1f + (1f - visibleHeight)
                effects.add(Crop(-1f, 1f, bottom, bottom + 2f * visibleHeight))
            }
            effects.add(
                Presentation.createForAspectRatio(
                    aspectRatio,
                    Presentation.LAYOUT_SCALE_TO_FIT,
                ),
            )
            // Keep the title and caption in separate safe zones.
            val textOverlays = mutableListOf<TextureOverlay>()
            val frameWidth = minOf(sourceWidth, sourceHeight * aspectRatio)
            if (hook.isNotBlank()) {
                textOverlays.add(
                    makeTextOverlay(hook, 0.76f, sourceHeight, frameWidth),
                )
            }
            if (caption.isNotBlank()) {
                textOverlays.add(
                    makeTextOverlay(caption, -0.72f, sourceHeight, frameWidth),
                )
            }
            if (textOverlays.isNotEmpty()) {
                effects.add(OverlayEffect(textOverlays))
            }
            val editedItem = EditedMediaItem.Builder(mediaItem)
                .setEffects(Effects(emptyList(), effects))
                .build()
            val transformer = Transformer.Builder(this)
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(
                        composition: androidx.media3.transformer.Composition,
                        exportResult: ExportResult,
                    ) {
                        if (styledRenderResults.remove(jobId) == null) return
                        styledRenderOutputs.remove(jobId)
                        renderTransformers.remove(jobId)
                        renderJobs.remove(jobId)
                        if (cancelled.get()) {
                            outputFile.delete()
                            result.error("cancelled", "Rendering was cancelled.", null)
                            return
                        }
                        val duration = ((endUs - startUs) / 1000L)
                        writeClipMetadata(outputFile, sourceUri, sourceName, startUs / 1000L, endUs / 1000L, hook, caption, aspectRatioLabel, reframeX)
                        sendRenderProgress(jobId, 1.0)
                        result.success(
                            mapOf(
                                "path" to outputFile.absolutePath,
                                "sourceUri" to sourceUri,
                                "folderName" to sourceFolder,
                                "fileName" to outputFile.name,
                                "sizeBytes" to outputFile.length(),
                                "durationMs" to duration,
                                "actualStartMs" to startUs / 1000L,
                                "aspectRatio" to aspectRatioLabel,
                                "hook" to hook,
                                "caption" to caption,
                            ),
                        )
                    }

                    override fun onError(
                        composition: androidx.media3.transformer.Composition,
                        exportResult: ExportResult,
                        exportException: ExportException,
                    ) {
                        if (styledRenderResults.remove(jobId) == null) return
                        styledRenderOutputs.remove(jobId)
                        renderTransformers.remove(jobId)
                        renderJobs.remove(jobId)
                        outputFile.delete()
                        val diagnostics = generateSequence<Throwable>(exportException) { it.cause }
                            .joinToString(" ") { it.message.orEmpty() }
                        val userMessage = if (
                            diagnostics.contains("NO_MEMORY", ignoreCase = true) ||
                            diagnostics.contains("allocateDecoderId failed", ignoreCase = true) ||
                            diagnostics.contains("INSUFFICIENT_RESOURCE", ignoreCase = true)
                        ) {
                            "Your phone is temporarily low on video-processing resources. Close other apps playing video, then try again."
                        } else {
                            "This video could not be processed. Try again, or choose another video format."
                        }
                        result.error(
                            "render_failed",
                            userMessage,
                            null,
                        )
                    }
                })
                .build()
            renderTransformers[jobId] = transformer
            transformer.start(editedItem, outputFile.absolutePath)
            sendRenderProgress(jobId, 0.02)
            val progressHolder = ProgressHolder()
            val poll = object : Runnable {
                override fun run() {
                    if (!styledRenderResults.containsKey(jobId)) return
                    if (cancelled.get()) {
                        transformer.cancel()
                        outputFile.delete()
                        styledRenderResults.remove(jobId)?.error(
                            "cancelled", "Rendering was cancelled.", null,
                        )
                        styledRenderOutputs.remove(jobId)
                        renderTransformers.remove(jobId)
                        renderJobs.remove(jobId)
                        return
                    }
                    if (transformer.getProgress(progressHolder) == Transformer.PROGRESS_STATE_AVAILABLE) {
                        sendRenderProgress(jobId, (progressHolder.progress / 100.0).coerceIn(0.02, 0.99))
                    }
                    mainHandler.postDelayed(this, 250)
                }
            }
            mainHandler.postDelayed(poll, 250)
        } catch (error: Exception) {
            styledRenderResults.remove(jobId)
            styledRenderOutputs.remove(jobId)
            renderTransformers.remove(jobId)
            renderJobs.remove(jobId)
            outputFile.delete()
            result.error("render_failed", error.message ?: "This clip could not be rendered.", null)
        }
    }

    @OptIn(UnstableApi::class)
    private fun makeTextOverlay(
        text: String,
        yAnchor: Float,
        frameHeight: Float,
        frameWidth: Float,
    ): TextOverlay {
        val fontSizePx = (frameHeight * 0.065f).toInt().coerceIn(18, 52)
        val maxLineCharacters =
            (frameWidth * 0.88f / (fontSizePx * 0.58f)).toInt().coerceIn(8, 48)
        val content = SpannableString(wrapOverlayText(text.take(160), maxLineCharacters))
        content.setSpan(
            AbsoluteSizeSpan(fontSizePx, false),
            0,
            content.length,
            0,
        )
        content.setSpan(ForegroundColorSpan(Color.WHITE), 0, content.length, 0)
        content.setSpan(BackgroundColorSpan(0xB8000000.toInt()), 0, content.length, 0)
        content.setSpan(StyleSpan(Typeface.BOLD), 0, content.length, 0)
        val settings = StaticOverlaySettings.Builder()
            .setBackgroundFrameAnchor(0f, yAnchor)
            .setOverlayFrameAnchor(0f, yAnchor)
            .build()
        return TextOverlay.createStaticTextOverlay(content, settings)
    }

    private fun wrapOverlayText(text: String, maxCharacters: Int): String {
        val lines = mutableListOf<String>()
        var line = StringBuilder()
        for (word in text.trim().split(Regex("\\s+"))) {
            if (word.isEmpty()) continue
            if (line.isNotEmpty() && line.length + word.length + 1 > maxCharacters) {
                lines.add(line.toString())
                line = StringBuilder()
            }
            var remaining = word
            while (remaining.length > maxCharacters) {
                if (line.isNotEmpty()) {
                    lines.add(line.toString())
                    line = StringBuilder()
                }
                lines.add(remaining.take(maxCharacters))
                remaining = remaining.drop(maxCharacters)
            }
            if (line.isNotEmpty()) line.append(' ')
            line.append(remaining)
        }
        if (line.isNotEmpty()) lines.add(line.toString())
        return lines.joinToString("\n")
    }

    private fun startAudioPreparation(
        call: io.flutter.plugin.common.MethodCall,
        result: MethodChannel.Result,
    ) {
        val jobId = call.argument<String>("jobId")
        val sourceUri = call.argument<String>("uri")
        val requiredBytes = call.argument<Number>("requiredBytes")?.toLong() ?: 0L
        if (jobId.isNullOrBlank() || sourceUri.isNullOrBlank()) {
            result.error("invalid_audio_job", "The selected video could not be analyzed.", null)
            return
        }
        if (availableBytes() < requiredBytes) {
            result.error(
                "insufficient_storage",
                "There is not enough free space to prepare audio for analysis.",
                null,
            )
            return
        }

        val cancelled = AtomicBoolean(false)
        if (analysisJobs.putIfAbsent(jobId, cancelled) != null) {
            result.error("duplicate_audio_job", "Video analysis is already running.", null)
            return
        }

        analysisExecutor.execute {
            val output = File(cacheDir, "clipcraft_audio_$jobId.wav")
            try {
                OfflineAudioExtractor.extract(
                    this,
                    Uri.parse(sourceUri),
                    output,
                    cancelled,
                )
                mainHandler.post {
                    analysisJobs.remove(jobId)
                    result.success(mapOf("path" to output.absolutePath))
                }
            } catch (error: Exception) {
                output.delete()
                mainHandler.post {
                    analysisJobs.remove(jobId)
                    if (cancelled.get()) {
                        result.error("cancelled", "Video analysis was cancelled.", null)
                    } else {
                        result.error(
                            "audio_prepare_failed",
                            error.message ?: "The video's audio could not be prepared.",
                            null,
                        )
                    }
                }
            }
        }
    }

    private fun cancelAudioPreparation(
        call: io.flutter.plugin.common.MethodCall,
        result: MethodChannel.Result,
    ) {
        val jobId = call.argument<String>("jobId")
        val cancelled = jobId?.let { analysisJobs[it] }
        cancelled?.set(true)
        result.success(cancelled != null)
    }

    private fun renderClip(
        jobId: String,
        sourceUri: String,
        sourceName: String,
        requestedStartUs: Long,
        endUs: Long,
        cancelled: AtomicBoolean,
        result: MethodChannel.Result,
    ) {
        val sourceFolder = safeFolderName(sourceName)
        val outputFolder = File(File(filesDir, "clips"), sourceFolder)
        val outputFile = File(outputFolder, "clip_${System.currentTimeMillis()}_${UUID.randomUUID().toString().take(8)}.mp4")
        var extractor: MediaExtractor? = null
        var muxer: MediaMuxer? = null
        var muxerStarted = false
        var muxerStopped = false
        var writtenSamples = 0L
        var firstSampleUs = 0L
        var lastSampleUs = 0L

        try {
            if (!outputFolder.exists() && !outputFolder.mkdirs()) {
                throw IllegalStateException("Could not create the clips folder.")
            }
            extractor = MediaExtractor().apply {
                setDataSource(this@MainActivity, Uri.parse(sourceUri), emptyMap())
            }
            muxer = MediaMuxer(outputFile.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)

            val trackMap = mutableMapOf<Int, Int>()
            var videoTrack = -1
            var rotation = 0
            for (trackIndex in 0 until extractor.trackCount) {
                val format = extractor.getTrackFormat(trackIndex)
                val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
                val isVideo = mime.startsWith("video/")
                val isAudio = mime.startsWith("audio/")
                if (!isVideo && !isAudio) continue
                if (isVideo && videoTrack >= 0) continue
                if (isAudio && trackMap.keys.any { index ->
                        (extractor.getTrackFormat(index).getString(MediaFormat.KEY_MIME) ?: "").startsWith("audio/")
                    }) continue
                try {
                    trackMap[trackIndex] = muxer.addTrack(format)
                    extractor.selectTrack(trackIndex)
                    if (isVideo) videoTrack = trackIndex
                } catch (error: Exception) {
                    if (isVideo) throw IllegalArgumentException(
                        "This video's codec is not supported for fast clipping on this phone. Try an H.264 MP4.",
                        error,
                    )
                }
            }
            if (videoTrack < 0) {
                throw IllegalArgumentException("No supported video track was found.")
            }

            val retriever = MediaMetadataRetriever()
            try {
                retriever.setDataSource(this, Uri.parse(sourceUri))
                rotation = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
                    ?.toIntOrNull() ?: 0
            } finally {
                retriever.release()
            }
            if (rotation != 0) muxer.setOrientationHint(rotation)

            val activeExtractor = extractor
                ?: throw IllegalStateException("Could not open the selected video.")

            // A freshly opened extractor can report sampleTime == -1 until it
            // advances, and some phone videos have a non-zero first PTS. Find
            // the first real video sample first, then interpret the UI range
            // relative to that timestamp instead of assuming the file starts
            // at PTS zero.
            fun advanceToVideoSample(): Boolean {
                if (activeExtractor.sampleTrackIndex < 0 && !activeExtractor.advance()) {
                    return false
                }
                while (activeExtractor.sampleTrackIndex >= 0) {
                    if (activeExtractor.sampleTrackIndex == videoTrack &&
                        activeExtractor.sampleTime >= 0L
                    ) return true
                    if (!activeExtractor.advance()) return false
                }
                return false
            }

            if (!advanceToVideoSample()) {
                throw IllegalArgumentException("No video frames were found in the selected range.")
            }
            val sourceStartUs = activeExtractor.sampleTime
            val clipEndUs = sourceStartUs + endUs

            if (requestedStartUs > 0L) {
                activeExtractor.seekTo(
                    sourceStartUs + requestedStartUs,
                    MediaExtractor.SEEK_TO_PREVIOUS_SYNC,
                )
                if (!advanceToVideoSample()) {
                    throw IllegalArgumentException("No video frames were found in the selected range.")
                }
            }
            firstSampleUs = activeExtractor.sampleTime
            if (firstSampleUs >= clipEndUs) {
                throw IllegalArgumentException("No video frames were found in the selected range.")
            }

            muxer.start()
            muxerStarted = true
            var buffer = ByteBuffer.allocateDirect(1024 * 1024)
            val bufferInfo = MediaCodec.BufferInfo()
            sendRenderProgress(jobId, 0.0)

            while (extractor.sampleTrackIndex >= 0) {
                if (cancelled.get()) throw CancellationException("Rendering cancelled.")
                val sampleTimeUs = extractor.sampleTime
                if (sampleTimeUs < 0L || sampleTimeUs > clipEndUs) break
                val sourceTrack = extractor.sampleTrackIndex
                val outputTrack = trackMap[sourceTrack]
                val sampleSize = extractor.sampleSize
                if (outputTrack != null && sampleSize > 0L) {
                    if (sampleSize > Int.MAX_VALUE) {
                        throw IllegalArgumentException("A video frame is too large to process on this phone.")
                    }
                    if (sampleSize > buffer.capacity()) {
                        buffer = ByteBuffer.allocateDirect(sampleSize.toInt())
                    }
                    buffer.clear()
                    val bytesRead = extractor.readSampleData(buffer, 0)
                    if (bytesRead > 0) {
                        bufferInfo.set(
                            0,
                            bytesRead,
                            (sampleTimeUs - firstSampleUs).coerceAtLeast(0L),
                            extractor.sampleFlags,
                        )
                        muxer.writeSampleData(outputTrack, buffer, bufferInfo)
                        writtenSamples++
                        lastSampleUs = sampleTimeUs
                    }
                }
                val progress = ((sampleTimeUs - firstSampleUs).toDouble() /
                    (clipEndUs - firstSampleUs).coerceAtLeast(1L).toDouble()).coerceIn(0.0, 1.0)
                sendRenderProgress(jobId, progress)
                if (!extractor.advance()) break
            }

            if (cancelled.get()) throw CancellationException("Rendering cancelled.")
            if (writtenSamples == 0L) {
                throw IllegalArgumentException("No video samples were written for this clip.")
            }
            muxer.stop()
            muxerStopped = true
            val resultMap = mapOf(
                "path" to outputFile.absolutePath,
                "sourceUri" to sourceUri,
                "folderName" to sourceFolder,
                "fileName" to outputFile.name,
                "sizeBytes" to outputFile.length(),
                "durationMs" to ((lastSampleUs - firstSampleUs).coerceAtLeast(0L) / 1000L),
                "actualStartMs" to ((firstSampleUs - sourceStartUs) / 1000L),
            )
            writeClipMetadata(outputFile, sourceUri, sourceName, requestedStartUs / 1000L, endUs / 1000L, "", "", "16:9", 0f)
            sendRenderProgress(jobId, 1.0)
            mainHandler.post {
                renderJobs.remove(jobId)
                result.success(resultMap)
            }
        } catch (_: CancellationException) {
            outputFile.delete()
            mainHandler.post {
                renderJobs.remove(jobId)
                result.error("cancelled", "Rendering was cancelled.", null)
            }
        } catch (error: Exception) {
            outputFile.delete()
            val message = error.message ?: "The clip could not be created."
            mainHandler.post {
                renderJobs.remove(jobId)
                result.error("render_failed", message, null)
            }
        } finally {
            if (muxerStarted && !muxerStopped && writtenSamples > 0L) {
                try { muxer?.stop() } catch (_: Exception) { }
            }
            try { muxer?.release() } catch (_: Exception) { }
            try { extractor?.release() } catch (_: Exception) { }
        }
    }

    private fun sendRenderProgress(jobId: String, progress: Double) {
        mainHandler.post {
            renderEventSink?.success(mapOf("jobId" to jobId, "progress" to progress))
        }
    }

    private fun safeFolderName(sourceName: String): String {
        val withoutExtension = sourceName.substringBeforeLast('.', sourceName)
        val safe = withoutExtension
            .replace(Regex("[^A-Za-z0-9 _.-]"), "")
            .trim()
            .trim('.')
            .take(64)
        return safe.ifBlank { "Video" }
    }

    private fun writeClipMetadata(file: File, sourceUri: String, sourceName: String, startMs: Long, endMs: Long, hook: String, caption: String, ratio: String, reframeX: Float) {
        val source = JSONObject().put("uri", sourceUri).put("name", sourceName)
            .put("mimeType", "video/*")
        runCatching {
            val uri = Uri.parse(sourceUri)
            contentResolver.query(uri, arrayOf(OpenableColumns.SIZE), null, null, null)?.use { c ->
                if (c.moveToFirst()) { val i = c.getColumnIndex(OpenableColumns.SIZE); if (i >= 0) source.put("sizeBytes", c.getLong(i)) }
            }
            val retriever = MediaMetadataRetriever()
            try {
                retriever.setDataSource(this, uri)
                source.put("durationMs", retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L)
                source.put("width", retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0)
                source.put("height", retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0)
                source.put("mimeType", contentResolver.getType(uri) ?: "video/*")
            } finally { retriever.release() }
            val metadata = JSONObject().put("source", source).put("startMs", startMs).put("endMs", endMs)
                .put("hook", hook).put("caption", caption).put("aspectRatio", ratio).put("reframeX", reframeX)
            File(file.parentFile, file.nameWithoutExtension + ".json").writeText(metadata.toString())
        }
    }

    private fun listClips(): List<Map<String, Any?>> {
        val root = File(filesDir, "clips")
        return root.walkTopDown().filter { it.isFile && it.extension.equals("mp4", true) }.mapNotNull { file ->
            runCatching {
                val metaFile = File(file.parentFile, file.nameWithoutExtension + ".json")
                val meta = if (metaFile.exists()) JSONObject(metaFile.readText()) else JSONObject()
                val source = meta.optJSONObject("source")?.let { obj -> mapOf("uri" to obj.optString("uri"), "name" to obj.optString("name", file.parentFile.name), "mimeType" to obj.optString("mimeType", "video/*"), "sizeBytes" to obj.optLong("sizeBytes"), "durationMs" to obj.optLong("durationMs"), "width" to obj.optInt("width"), "height" to obj.optInt("height")) }
                val retriever = MediaMetadataRetriever()
                val duration = try { retriever.setDataSource(file.absolutePath); retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L } finally { retriever.release() }
                mapOf("path" to file.absolutePath, "folderName" to file.parentFile?.name.orEmpty(), "fileName" to file.name, "sizeBytes" to file.length(), "durationMs" to duration, "createdAtMs" to file.lastModified(), "source" to source, "hook" to meta.optString("hook"), "caption" to meta.optString("caption"), "startMs" to meta.optLong("startMs"), "endMs" to meta.optLong("endMs"), "aspectRatio" to meta.optString("aspectRatio", "16:9"), "reframeX" to meta.optDouble("reframeX", 0.0))
            }.getOrNull()
        }.sortedByDescending { it["createdAtMs"] as Long }.toList()
    }

    private fun clipStorageBytes(): Long = File(filesDir, "clips").walkTopDown().filter { it.isFile }.sumOf { it.length() }

    private fun clipForPath(path: String?): File? {
        if (path.isNullOrBlank()) return null
        val root = File(filesDir, "clips").canonicalFile
        val file = File(path).canonicalFile
        return file.takeIf { it.path.startsWith(root.path + File.separator) && it.isFile }
    }

    private fun renameClip(path: String?, name: String?, result: MethodChannel.Result) {
        val file = clipForPath(path)
        val clean = name.orEmpty().trim().replace(Regex("[\\\\/:*?\"<>|]"), "").take(70)
        if (file == null || clean.isBlank()) { result.error("invalid_clip", "Choose a valid clip name.", null); return }
        val target = File(file.parentFile, "$clean.mp4")
        if (target.exists() || !file.renameTo(target)) { result.error("rename_failed", "That name is already used or could not be saved.", null); return }
        File(file.parentFile, file.nameWithoutExtension + ".json").renameTo(File(file.parentFile, target.nameWithoutExtension + ".json"))
        result.success(null)
    }

    private fun deleteClip(path: String?, result: MethodChannel.Result) {
        val file = clipForPath(path)
        if (file == null) { result.error("invalid_clip", "That clip could not be found.", null); return }
        val sidecar = File(file.parentFile, file.nameWithoutExtension + ".json")
        if (!file.delete()) { result.error("delete_failed", "The clip could not be deleted.", null); return }
        sidecar.delete(); file.parentFile?.takeIf { it.list()?.isEmpty() == true }?.delete(); result.success(null)
    }

    private fun exportToGallery(path: String?, result: MethodChannel.Result) {
        val file = clipForPath(path)
        if (file == null) { result.error("invalid_clip", "That clip could not be found.", null); return }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q && checkSelfPermission(android.Manifest.permission.WRITE_EXTERNAL_STORAGE) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
            pendingGalleryResult = result
            pendingGalleryPath = file.absolutePath
            requestPermissions(arrayOf(android.Manifest.permission.WRITE_EXTERNAL_STORAGE), galleryPermissionRequestCode)
            return
        }
        exportToGalleryNow(file.absolutePath, result)
    }

    private fun exportToGalleryNow(path: String?, result: MethodChannel.Result) {
        val file = clipForPath(path)
        if (file == null) { result.error("invalid_clip", "That clip could not be found.", null); return }
        var galleryUri: Uri? = null
        try {
            val values = android.content.ContentValues().apply {
                put(MediaStore.Video.Media.DISPLAY_NAME, file.name)
                put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    put(MediaStore.Video.Media.RELATIVE_PATH, "Movies/Clipcraft")
                    put(MediaStore.Video.Media.IS_PENDING, 1)
                }
            }
            galleryUri = contentResolver.insert(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, values) ?: error("Could not create gallery entry.")
            contentResolver.openOutputStream(galleryUri!!)?.use { output -> file.inputStream().use { it.copyTo(output) } } ?: error("Could not write clip to Gallery.")
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) contentResolver.update(galleryUri!!, android.content.ContentValues().apply { put(MediaStore.Video.Media.IS_PENDING, 0) }, null, null)
            result.success(galleryUri.toString())
        } catch (error: Exception) {
            galleryUri?.let { contentResolver.delete(it, null, null) }
            result.error("export_failed", error.message ?: "Could not export clip.", null)
        }
    }

    private fun cleanTemporaryFiles() {
        cacheDir.listFiles()?.filter { it.name.startsWith("clipcraft_audio_") || it.name.endsWith(".partial") }?.forEach { it.delete() }
        val clipRoot = File(filesDir, "clips")
        val staleBefore = System.currentTimeMillis() - 24L * 60L * 60L * 1000L
        clipRoot.walkTopDown().filter { it.isFile && it.extension.equals("mp4", true) && it.lastModified() < staleBefore }.forEach { file ->
            val sidecar = File(file.parentFile, file.nameWithoutExtension + ".json")
            if (!sidecar.exists()) {
                val retriever = MediaMetadataRetriever()
                val duration = try { retriever.setDataSource(file.absolutePath); retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L } catch (_: Exception) { 0L } finally { retriever.release() }
                if (duration <= 0L) file.delete()
            }
        }
        clipRoot.walkTopDown().filter { it.isFile && it.extension.equals("json", true) && !File(it.parentFile, it.nameWithoutExtension + ".mp4").exists() }.forEach { it.delete() }
    }
}
