import 'dart:io';

import 'package:flutter/services.dart';
import 'package:whisper_cpp_flutter_plus/whisper_cpp_flutter_plus.dart';

import 'clip_suggestion_generator.dart';
import 'video_source.dart';

final class AnalysisCancelledException implements Exception {
  const AnalysisCancelledException();
}

class TranscriptSegment {
  const TranscriptSegment({
    required this.startMs,
    required this.endMs,
    required this.text,
  });

  final int startMs;
  final int endMs;
  final String text;
}

class ClipSuggestion {
  const ClipSuggestion({
    required this.startMs,
    required this.endMs,
    required this.hook,
    required this.excerpt,
    required this.reason,
    required this.score,
  });

  final int startMs;
  final int endMs;
  final String hook;
  final String excerpt;
  final String reason;
  final double score;
}

class ClipAnalysisResult {
  const ClipAnalysisResult({
    required this.transcript,
    required this.language,
    required this.suggestions,
  });

  final List<TranscriptSegment> transcript;
  final String language;
  final List<ClipSuggestion> suggestions;
}

abstract interface class ClipAnalysisService {
  Future<int> availableBytes();

  Future<ClipAnalysisResult> analyze({
    required VideoSource source,
    required void Function(String stage) onStage,
    required void Function(double progress) onProgress,
  });

  Future<void> cancel();
}

final class AndroidClipAnalysisService implements ClipAnalysisService {
  static const _channel = MethodChannel('clipcraft/video_import');
  static const _audioPreparationBytesPerSecond = 32_000;
  static const _audioWorkspaceBytes = 8 * StorageEstimate.bytesPerMiB;

  WhisperTask? _activeTask;
  String? _activeAudioJobId;
  bool _cancelRequested = false;

  @override
  Future<int> availableBytes() async =>
      await _channel.invokeMethod<int>('getAvailableBytes') ?? 0;

  @override
  Future<ClipAnalysisResult> analyze({
    required VideoSource source,
    required void Function(String stage) onStage,
    required void Function(double progress) onProgress,
  }) async {
    _cancelRequested = false;
    final modelManager = WhisperModelManager();
    File? wavFile;
    WhisperEngine? engine;

    try {
      final modelDescriptor = WhisperModelCatalog.tiny;
      var model = await modelManager.findCatalogModel(modelDescriptor);
      final audioWorkspaceBytes =
          (source.durationMs * _audioPreparationBytesPerSecond / 1000).ceil() +
          _audioWorkspaceBytes;
      var available = await availableBytes();
      if (model == null) {
        final needed = modelDescriptor.approximateBytes + audioWorkspaceBytes;
        if (available < needed) {
          throw StateError(
            'Analysis needs about ${formatBytes(needed)} free, including a one-time ${formatBytes(modelDescriptor.approximateBytes)} speech model. ${formatBytes(available)} is available.',
          );
        }
        onStage('Downloading the offline speech model…');
        await for (final progress in modelManager.downloadCatalogModel(
          modelDescriptor,
        )) {
          if (_cancelRequested) throw const AnalysisCancelledException();
          onProgress(progress.fraction ?? 0);
        }
        model = await modelManager.findCatalogModel(modelDescriptor);
        if (model == null) {
          throw StateError(
            'The offline speech model did not finish downloading.',
          );
        }
      }

      if (_cancelRequested) throw const AnalysisCancelledException();
      available = await availableBytes();
      if (available < audioWorkspaceBytes) {
        throw StateError(
          'Audio preparation needs about ${formatBytes(audioWorkspaceBytes)} free. ${formatBytes(available)} is available.',
        );
      }

      final audioJobId = DateTime.now().microsecondsSinceEpoch.toString();
      _activeAudioJobId = audioJobId;
      onStage('Preparing audio on this phone…');
      final preparedAudio = await _channel.invokeMapMethod<Object?, Object?>(
        'prepareAudio',
        {
          'jobId': audioJobId,
          'uri': source.uri,
          'requiredBytes': audioWorkspaceBytes,
        },
      );
      _activeAudioJobId = null;
      if (_cancelRequested) throw const AnalysisCancelledException();
      final audioPath = preparedAudio?['path'] as String?;
      if (audioPath == null || audioPath.isEmpty) {
        throw const FormatException("The video's audio could not be prepared.");
      }
      wavFile = File(audioPath);

      onStage('Loading the offline speech model…');
      engine = await WhisperEngine.load(
        model.path,
        config: const WhisperConfig(backend: WhisperBackend.cpu),
      );
      if (_cancelRequested) throw const AnalysisCancelledException();

      onStage('Transcribing on this phone…');
      final samples = await WhisperAudio.readWav(wavFile);
      final task = engine.transcribe(
        samples,
        options: const TranscribeOptions(
          language: 'auto',
          threads: 2,
          greedyBestOf: 1,
          tokenTimestamps: false,
          noTimestamps: false,
          noContext: true,
        ),
      );
      _activeTask = task;
      final progressSubscription = task.progress.listen(
        (percent) => onProgress(percent / 100),
      );
      try {
        final result = await task.result;
        if (_cancelRequested) throw const AnalysisCancelledException();
        final transcript = result.segments
            .where((segment) => segment.text.trim().isNotEmpty)
            .map(
              (segment) => TranscriptSegment(
                startMs: segment.start.inMilliseconds,
                endMs: segment.end.inMilliseconds,
                text: segment.text.trim(),
              ),
            )
            .toList(growable: false);
        return ClipAnalysisResult(
          transcript: transcript,
          language: result.language,
          suggestions: ClipSuggestionGenerator.generate(
            transcript,
            source.durationMs,
            limit: 15,
          ),
        );
      } finally {
        await progressSubscription.cancel();
      }
    } catch (_) {
      if (_cancelRequested) throw const AnalysisCancelledException();
      rethrow;
    } finally {
      _activeAudioJobId = null;
      _activeTask = null;
      try {
        await wavFile?.delete();
      } on FileSystemException {
        // The cache is also cleaned up by Android when the OS evicts it.
      }
      engine?.dispose();
      modelManager.close();
    }
  }

  @override
  Future<void> cancel() async {
    _cancelRequested = true;
    _activeTask?.cancel();
    final jobId = _activeAudioJobId;
    if (jobId != null) {
      await _channel.invokeMethod<void>('cancelAudioPreparation', {
        'jobId': jobId,
      });
    }
  }
}
