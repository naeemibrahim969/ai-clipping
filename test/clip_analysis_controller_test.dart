import 'dart:async';

import 'package:clipcraft/src/video/clip_analysis_controller.dart';
import 'package:clipcraft/src/video/clip_analysis_service.dart';
import 'package:clipcraft/src/video/video_source.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeClipAnalysisService implements ClipAnalysisService {
  FakeClipAnalysisService(this.result, {this.holdUntilCancelled = false});

  final ClipAnalysisResult result;
  final bool holdUntilCancelled;
  final started = Completer<void>();
  final cancelledResult = Completer<ClipAnalysisResult>();
  int cancelCount = 0;

  @override
  Future<int> availableBytes() async => 1024 * StorageEstimate.bytesPerMiB;

  @override
  Future<ClipAnalysisResult> analyze({
    required VideoSource source,
    required void Function(String stage) onStage,
    required void Function(double progress) onProgress,
  }) async {
    onStage('Transcribing on this phone…');
    onProgress(.5);
    if (!started.isCompleted) started.complete();
    if (holdUntilCancelled) return cancelledResult.future;
    return result;
  }

  @override
  Future<void> cancel() async {
    cancelCount++;
    if (holdUntilCancelled && !cancelledResult.isCompleted) {
      cancelledResult.completeError(const AnalysisCancelledException());
    }
  }
}

final _source = VideoSource(
  uri: 'content://media/video/analysis',
  name: 'Interview.mp4',
  mimeType: 'video/mp4',
  sizeBytes: 100 * StorageEstimate.bytesPerMiB,
  durationMs: 60000,
  width: 1920,
  height: 1080,
);

const _result = ClipAnalysisResult(
  language: 'en',
  transcript: [
    TranscriptSegment(
      startMs: 0,
      endMs: 25000,
      text:
          'Why is this the best lesson? Start with one clear idea and tell people how to use it.',
    ),
  ],
  suggestions: [
    ClipSuggestion(
      startMs: 0,
      endMs: 30000,
      hook: 'Why is this the best lesson?',
      excerpt: 'Why is this the best lesson? Start with one clear idea.',
      reason: 'Opens with a question',
      score: 2,
    ),
  ],
);

void main() {
  test('publishes on-device analysis stages and suggestions', () async {
    final service = FakeClipAnalysisService(_result);
    final container = ProviderContainer(
      overrides: [clipAnalysisServiceProvider.overrideWithValue(service)],
    );
    addTearDown(container.dispose);

    await container.read(clipAnalysisProvider.notifier).analyze(_source);

    final state = container.read(clipAnalysisProvider);
    expect(state.isAnalyzing, isFalse);
    expect(state.sourceUri, _source.uri);
    expect(state.result?.language, 'en');
    expect(state.result?.suggestions, hasLength(1));
    expect(state.errorMessage, isNull);
  });

  test('requests cancellation of an active analysis', () async {
    final service = FakeClipAnalysisService(_result, holdUntilCancelled: true);
    final container = ProviderContainer(
      overrides: [clipAnalysisServiceProvider.overrideWithValue(service)],
    );
    addTearDown(container.dispose);

    final future = container.read(clipAnalysisProvider.notifier).analyze(_source);
    await service.started.future;
    await container.read(clipAnalysisProvider.notifier).cancel();
    await future;

    expect(service.cancelCount, 1);
    expect(container.read(clipAnalysisProvider).isAnalyzing, isFalse);
  });
}
