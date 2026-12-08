import 'package:flutter_test/flutter_test.dart';
import 'package:clipcraft/src/video/video_source.dart';

VideoSource _video({
  int durationMs = 300000,
  int sizeBytes = 100 * StorageEstimate.bytesPerMiB,
}) =>
    VideoSource(
      uri: 'content://media/video/1',
      name: 'Creator interview.mp4',
      mimeType: 'video/mp4',
      sizeBytes: sizeBytes,
      durationMs: durationMs,
      width: 1920,
      height: 1080,
    );

void main() {
  group('VideoSource duration limit', () {
    test('accepts a video exactly 30 minutes long', () {
      expect(
        _video(durationMs: maxSourceDuration.inMilliseconds)
            .isWithinDurationLimit,
        isTrue,
      );
    });

    test('rejects a video longer than 30 minutes', () {
      expect(
        _video(durationMs: maxSourceDuration.inMilliseconds + 1)
            .isWithinDurationLimit,
        isFalse,
      );
    });

    test('rejects videos with missing duration metadata', () {
      expect(_video(durationMs: 0).isWithinDurationLimit, isFalse);
    });
  });

  group('StorageEstimate', () {
    test('includes output space and a temporary workspace reserve', () {
      final estimate = StorageEstimate.requiredBytesFor(_video());
      expect(estimate, greaterThanOrEqualTo(256 * StorageEstimate.bytesPerMiB));
      expect(
        StorageEstimate.hasEnoughSpace(_video(), estimate - 1),
        isFalse,
      );
      expect(StorageEstimate.hasEnoughSpace(_video(), estimate), isTrue);
    });

    test('uses a conservative minimum when file size is unavailable', () {
      final estimate = StorageEstimate.requiredBytesFor(_video(sizeBytes: 0));
      expect(estimate, 256 * StorageEstimate.bytesPerMiB);
    });

    test('estimates one clip and reserves temporary workspace', () {
      final source = _video();
      final estimate = StorageEstimate.requiredBytesForClip(source, 30000);
      expect(estimate, 48 * StorageEstimate.bytesPerMiB);
    });
  });

  test('formats clip duration as minutes and seconds', () {
    expect(formatDuration(const Duration(minutes: 7, seconds: 4)), '7:04');
    expect(formatDuration(const Duration(hours: 1, seconds: 2)), '1:00:02');
  });
}
