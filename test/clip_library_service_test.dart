import 'package:clipcraft/src/video/clip_library_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('restores a clip and its source metadata from a library record', () {
    final clip = ClipRecord.fromMap({
      'path': '/app/clips/interview/clip.mp4',
      'folderName': 'interview',
      'fileName': 'clip.mp4',
      'sizeBytes': 4200,
      'durationMs': 30000,
      'createdAtMs': 100,
      'startMs': 90000,
      'endMs': 120000,
      'hook': 'A useful opening',
      'caption': 'A transcript line',
      'aspectRatio': '9:16',
      'reframeX': .5,
      'source': {
        'uri': 'content://video/1',
        'name': 'interview.mp4',
        'mimeType': 'video/mp4',
        'sizeBytes': 900000,
        'durationMs': 300000,
        'width': 1920,
        'height': 1080,
      },
    });
    expect(clip.title, 'A useful opening');
    expect(clip.source?.uri, 'content://video/1');
    expect(clip.startMs, 90000);
    expect(clip.aspectRatio, '9:16');
    expect(clip.reframeX, .5);
  });
}
