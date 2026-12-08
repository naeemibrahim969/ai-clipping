import 'dart:async';

import 'package:flutter/services.dart';

import 'video_source.dart';
import 'clip_format.dart';

class RenderedClip {
  const RenderedClip({
    required this.path,
    required this.sourceUri,
    required this.folderName,
    required this.fileName,
    required this.sizeBytes,
    required this.durationMs,
    required this.actualStartMs,
    this.aspectRatio = '16:9',
    this.hook = '',
    this.caption = '',
  });

  final String path;
  final String sourceUri;
  final String folderName;
  final String fileName;
  final int sizeBytes;
  final int durationMs;
  final int actualStartMs;
  final String aspectRatio;
  final String hook;
  final String caption;

  factory RenderedClip.fromMap(Map<Object?, Object?> value) => RenderedClip(
    path: value['path'] as String? ?? '',
    sourceUri: value['sourceUri'] as String? ?? '',
    folderName: value['folderName'] as String? ?? 'Clips',
    fileName: value['fileName'] as String? ?? 'clip.mp4',
    sizeBytes: (value['sizeBytes'] as num?)?.toInt() ?? 0,
    durationMs: (value['durationMs'] as num?)?.toInt() ?? 0,
    actualStartMs: (value['actualStartMs'] as num?)?.toInt() ?? 0,
    aspectRatio: value['aspectRatio'] as String? ?? '16:9',
    hook: value['hook'] as String? ?? '',
    caption: value['caption'] as String? ?? '',
  );
}

abstract interface class ClipRenderService {
  Future<int> availableBytes();

  Future<RenderedClip> render({
    required VideoSource source,
    required int startMs,
    required int endMs,
    String hook = '',
    String caption = '',
    ClipAspectRatio aspectRatio = ClipAspectRatio.landscape,
    double reframeX = 0,
    required void Function(double progress) onProgress,
  });

  Future<void> cancel();
}

class AndroidClipRenderService implements ClipRenderService {
  static const _methodChannel = MethodChannel('clipcraft/video_import');
  static const _progressChannel = EventChannel('clipcraft/render_progress');

  StreamSubscription<dynamic>? _progressSubscription;
  String? _activeJobId;

  @override
  Future<int> availableBytes() async =>
      await _methodChannel.invokeMethod<int>('getAvailableBytes') ?? 0;

  @override
  Future<RenderedClip> render({
    required VideoSource source,
    required int startMs,
    required int endMs,
    String hook = '',
    String caption = '',
    ClipAspectRatio aspectRatio = ClipAspectRatio.landscape,
    double reframeX = 0,
    required void Function(double progress) onProgress,
  }) async {
    final jobId = DateTime.now().microsecondsSinceEpoch.toString();
    _activeJobId = jobId;
    await _progressSubscription?.cancel();
    _progressSubscription = _progressChannel.receiveBroadcastStream().listen((
      event,
    ) {
      if (event is Map && event['jobId'] == jobId) {
        final value = (event['progress'] as num?)?.toDouble();
        if (value != null) onProgress(value.clamp(0, 1).toDouble());
      }
    }, onError: (Object _) {});

    try {
      final result = await _methodChannel.invokeMapMethod<Object?, Object?>(
        'renderClip',
        {
          'jobId': jobId,
          'uri': source.uri,
          'sourceName': source.name,
          'sourceMimeType': source.mimeType,
          'sourceSizeBytes': source.sizeBytes,
          'sourceDurationMs': source.durationMs,
          'sourceWidth': source.width,
          'sourceHeight': source.height,
          'startUs': startMs * 1000,
          'endUs': endMs * 1000,
          'hook': hook,
          'caption': caption,
          'aspectRatio': aspectRatio.value,
          'aspectRatioLabel': aspectRatio.label,
          'reframeX': reframeX,
          'requiredBytes': StorageEstimate.requiredBytesForClip(
            source,
            endMs - startMs,
          ),
        },
      );
      if (result == null) {
        throw const FormatException('The clip renderer returned no result.');
      }
      return RenderedClip.fromMap(result);
    } finally {
      _activeJobId = null;
      await _progressSubscription?.cancel();
      _progressSubscription = null;
    }
  }

  @override
  Future<void> cancel() async {
    final jobId = _activeJobId;
    if (jobId == null) return;
    await _methodChannel.invokeMethod<void>('cancelRender', {'jobId': jobId});
  }
}
