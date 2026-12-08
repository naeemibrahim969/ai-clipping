import 'package:clipcraft/src/video/clip_analysis_service.dart';
import 'package:clipcraft/src/video/clip_suggestion_generator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ranks transcript moments and keeps suggestions within 30 seconds', () {
    final transcript = [
      const TranscriptSegment(
        startMs: 0,
        endMs: 14000,
        text: 'Why do most creators struggle? Here is the key lesson: start with one clear idea and explain it simply.',
      ),
      const TranscriptSegment(
        startMs: 15000,
        endMs: 29000,
        text: 'The first tip is to open with a question. Then tell people what changed and why it matters.',
      ),
      const TranscriptSegment(
        startMs: 31000,
        endMs: 59000,
        text: 'The truth is that consistency helps. Choose a useful topic, share your experience, and give viewers a practical takeaway.',
      ),
    ];

    final suggestions = ClipSuggestionGenerator.generate(transcript, 60000);

    expect(suggestions, isNotEmpty);
    expect(suggestions.length, lessThanOrEqualTo(5));
    expect(suggestions.first.reason, isNot('Clear speech in this moment'));
    for (final suggestion in suggestions) {
      expect(suggestion.endMs - suggestion.startMs, 30000);
      expect(suggestion.hook, isNotEmpty);
      expect(suggestion.excerpt, isNotEmpty);
    }
  });

  test('returns no clip suggestions for an empty transcript', () {
    expect(ClipSuggestionGenerator.generate(const [], 60000), isEmpty);
  });

  test('uses the whole source when it is shorter than 30 seconds', () {
    final suggestions = ClipSuggestionGenerator.generate(const [
      TranscriptSegment(
        startMs: 0,
        endMs: 9000,
        text: 'How can you make a useful change today? Pick one small action and follow through.',
      ),
    ], 12000);

    expect(suggestions, hasLength(1));
    expect(suggestions.single.startMs, 0);
    expect(suggestions.single.endMs, 12000);
  });

  test(
    'supports up to fifteen candidate moments when the caller requests them',
    () {
      final suggestions = ClipSuggestionGenerator.generate(
        const [
          TranscriptSegment(
            startMs: 0,
            endMs: 1200000,
            text: 'How do creators make short videos useful for their viewers every day?',
          ),
        ],
        1200000,
        limit: 15,
      );
      expect(suggestions, hasLength(15));
    },
  );
}
