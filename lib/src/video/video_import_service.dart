import 'package:flutter/services.dart';

import 'video_source.dart';

class VideoSelection {
  const VideoSelection({required this.source, required this.availableBytes});

  final VideoSource source;
  final int availableBytes;
}

abstract interface class VideoImportService {
  Future<VideoSelection?> pickVideo();
}

class AndroidVideoImportService implements VideoImportService {
  static const _channel = MethodChannel('clipcraft/video_import');

  @override
  Future<VideoSelection?> pickVideo() async {
    final result = await _channel.invokeMapMethod<Object?, Object?>(
      'pickVideo',
    );
    if (result == null) return null;

    final source = VideoSource.fromMap(result);
    final availableBytes = (result['availableBytes'] as num?)?.toInt() ?? 0;
    if (source.uri.isEmpty || source.durationMs <= 0) {
      throw const FormatException(
        'This file does not contain a readable video.',
      );
    }
    return VideoSelection(source: source, availableBytes: availableBytes);
  }
}
