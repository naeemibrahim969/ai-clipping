import 'dart:math' as math;

const maxSourceDuration = Duration(minutes: 30);

class VideoSource {
  const VideoSource({
    required this.uri,
    required this.name,
    required this.mimeType,
    required this.sizeBytes,
    required this.durationMs,
    required this.width,
    required this.height,
  });

  final String uri;
  final String name;
  final String mimeType;
  final int sizeBytes;
  final int durationMs;
  final int width;
  final int height;

  Duration get duration => Duration(milliseconds: durationMs);
  bool get isWithinDurationLimit =>
      durationMs > 0 && duration <= maxSourceDuration;

  factory VideoSource.fromMap(Map<Object?, Object?> value) => VideoSource(
    uri: value['uri'] as String? ?? '',
    name: value['name'] as String? ?? 'Selected video',
    mimeType: value['mimeType'] as String? ?? 'video/*',
    sizeBytes: (value['sizeBytes'] as num?)?.toInt() ?? 0,
    durationMs: (value['durationMs'] as num?)?.toInt() ?? 0,
    width: (value['width'] as num?)?.toInt() ?? 0,
    height: (value['height'] as num?)?.toInt() ?? 0,
  );
}

class StorageEstimate {
  const StorageEstimate._();

  static const bytesPerMiB = 1024 * 1024;
  static const minimumClipOutputBytes = 128 * bytesPerMiB;
  static const temporaryWorkspaceBytes = 128 * bytesPerMiB;
  static const defaultClipCount = 5;
  static const defaultClipDuration = Duration(seconds: 30);
  static const safetyFactor = 1.5;
  static const tinySpeechModelBytes = 77691713;

  /// Estimates space for the first five 30-second clips plus render workspace.
  /// Output bitrate is approximated from the selected source video.
  static int requiredBytesFor(VideoSource source) {
    if (source.durationMs <= 0 || source.sizeBytes <= 0) {
      return minimumClipOutputBytes + temporaryWorkspaceBytes;
    }

    final totalClipDurationMs =
        defaultClipCount * defaultClipDuration.inMilliseconds;
    final estimatedOutputBytes =
        (source.sizeBytes *
                totalClipDurationMs /
                source.durationMs *
                safetyFactor)
            .ceil();
    return math.max(minimumClipOutputBytes, estimatedOutputBytes) +
        temporaryWorkspaceBytes;
  }

  static bool hasEnoughSpace(VideoSource source, int availableBytes) =>
      availableBytes >= requiredBytesFor(source);

  static int requiredBytesForClip(VideoSource source, int clipDurationMs) {
    if (source.durationMs <= 0 ||
        source.sizeBytes <= 0 ||
        clipDurationMs <= 0) {
      return 48 * bytesPerMiB;
    }
    final estimatedOutputBytes =
        (source.sizeBytes * clipDurationMs / source.durationMs * safetyFactor)
            .ceil();
    return math.max(16 * bytesPerMiB, estimatedOutputBytes) + 32 * bytesPerMiB;
  }

  /// First analysis includes a one-time multilingual tiny model download plus
  /// mono 16 kHz temporary audio and workspace.
  static int requiredBytesForAnalysis(VideoSource source) {
    final audioBytes = (source.durationMs * 32).ceil() + 8 * bytesPerMiB;
    return tinySpeechModelBytes + audioBytes;
  }
}

String formatBytes(int bytes) {
  if (bytes < bytesPerKilobyte) return '$bytes B';
  if (bytes < StorageEstimate.bytesPerMiB * 1024) {
    return '${(bytes / StorageEstimate.bytesPerMiB).toStringAsFixed(0)} MB';
  }
  return '${(bytes / (StorageEstimate.bytesPerMiB * 1024)).toStringAsFixed(1)} GB';
}

const bytesPerKilobyte = 1024;

String formatDuration(Duration duration) {
  final hours = duration.inHours;
  final minutes = duration.inMinutes.remainder(60);
  final seconds = duration.inSeconds.remainder(60);
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}
