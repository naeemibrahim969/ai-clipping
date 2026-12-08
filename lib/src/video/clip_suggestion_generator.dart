import 'clip_analysis_service.dart';

abstract final class ClipSuggestionGenerator {
  static const defaultClipDurationMs = 30_000;
  static const _strideMs = 10_000;

  static List<ClipSuggestion> generate(
    List<TranscriptSegment> transcript,
    int sourceDurationMs, {
    int clipDurationMs = defaultClipDurationMs,
    int limit = 5,
  }) {
    if (transcript.isEmpty || sourceDurationMs <= 0 || limit <= 0) {
      return const [];
    }
    final durationMs = sourceDurationMs < clipDurationMs
        ? sourceDurationMs
        : clipDurationMs;
    final lastStartMs = sourceDurationMs - durationMs;
    final starts = <int>{0};
    for (var start = _strideMs; start < lastStartMs; start += _strideMs) {
      starts.add(start);
    }
    starts.add(lastStartMs);

    final candidates = <ClipSuggestion>[];
    for (final startMs in starts) {
      final endMs = startMs + durationMs;
      final excerpt = transcript
          .where(
            (segment) => segment.endMs > startMs && segment.startMs < endMs,
          )
          .map((segment) => segment.text)
          .join(' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final words = _words(excerpt);
      if (words.length < 8) continue;

      var score = (words.length / 18).clamp(0, 2).toDouble();
      var reason = 'Clear speech in this moment';
      final lower = excerpt.toLowerCase();
      if (RegExp(r'\b(why|how|what|when|where|who|which)\b').hasMatch(lower) ||
          excerpt.contains('?')) {
        score += 1.4;
        reason = 'Opens with a question';
      }
      if (RegExp(
        r'\b(here is|here’s|the reason|the secret|the key|the truth|what happened)\b',
      ).hasMatch(lower)) {
        score += 1.2;
        reason = 'Has a strong opening line';
      }
      if (RegExp(r'\b(one|two|three|first|second|step|tip|lesson)\b')
          .hasMatch(lower)) {
        score += 0.8;
        if (reason == 'Clear speech in this moment') {
          reason = 'Contains a specific takeaway';
        }
      }
      if (RegExp(r'[.!?]$').hasMatch(excerpt)) {
        score += 0.4;
      }

      candidates.add(
        ClipSuggestion(
          startMs: startMs,
          endMs: endMs,
          hook: _makeHook(words),
          excerpt: excerpt,
          reason: reason,
          score: score,
        ),
      );
    }

    candidates.sort((a, b) => b.score.compareTo(a.score));
    final selected = <ClipSuggestion>[];
    for (final candidate in candidates) {
      final overlaps = selected.any((picked) {
        final overlap =
            (candidate.endMs < picked.endMs ? candidate.endMs : picked.endMs) -
            (candidate.startMs > picked.startMs
                ? candidate.startMs
                : picked.startMs);
        return overlap > durationMs ~/ 2;
      });
      if (!overlaps) selected.add(candidate);
      if (selected.length == limit) break;
    }
    selected.sort((a, b) => a.startMs.compareTo(b.startMs));
    return List.unmodifiable(selected);
  }

  static List<String> _words(String text) =>
      text.split(RegExp(r'\s+')).where((word) => word.isNotEmpty).toList();

  static String _makeHook(List<String> words) {
    final selected = words.take(9).join(' ').replaceAll(RegExp(r'[,;:]+$'), '');
    if (words.length <= 9) return selected;
    final clean = selected.replaceAll(RegExp(r'[.!?]+$'), '');
    return '$clean…';
  }
}
