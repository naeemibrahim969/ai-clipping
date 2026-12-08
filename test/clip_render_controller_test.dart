import 'dart:async';

import 'package:clipcraft/src/video/clip_render_controller.dart';
import 'package:clipcraft/src/video/clip_render_service.dart';
import 'package:clipcraft/src/video/clip_format.dart';
import 'package:clipcraft/src/video/video_source.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeClipRenderService implements ClipRenderService {
  int freeBytes = 1024 * StorageEstimate.bytesPerMiB;
  int renderCount = 0;
  bool cancelRequested = false;
  final started = Completer<void>();
  final result = Completer<RenderedClip>();

  @override
  Future<int> availableBytes() async => freeBytes;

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
    renderCount++;
    onProgress(.4);
    if (!started.isCompleted) started.complete();
    return result.future;
  }

  @override
  Future<void> cancel() async {
    cancelRequested = true;
    if (!result.isCompleted) {
      result.completeError(PlatformException(code: 'cancelled'));
    }
  }
}

final _source = VideoSource(
  uri: 'content://media/video/1',
  name: 'Interview.mp4',
  mimeType: 'video/mp4',
  sizeBytes: 100 * StorageEstimate.bytesPerMiB,
  durationMs: 5 * 60 * 1000,
  width: 1920,
  height: 1080,
);

final _clip = RenderedClip(
  path: '/private/app/clips/Interview/clip_1.mp4',
  sourceUri: _source.uri,
  folderName: 'Interview',
  fileName: 'clip_1.mp4',
  sizeBytes: 12 * StorageEstimate.bytesPerMiB,
  durationMs: 30000,
  actualStartMs: 0,
);

void main() {
  test('blocks rendering before work when free space is too low', () async {
    final service = FakeClipRenderService()
      ..freeBytes = 8 * StorageEstimate.bytesPerMiB;
    final container = ProviderContainer(
      overrides: [clipRenderServiceProvider.overrideWithValue(service)],
    );
    addTearDown(container.dispose);

    await container.read(clipRenderProvider.notifier).render(
          source: _source,
          startMs: 0,
          endMs: 30000,
        );

    final state = container.read(clipRenderProvider);
    expect(service.renderCount, 0);
    expect(state.isRendering, isFalse);
    expect(state.errorMessage, contains('not enough free space'));
  });

  test('reports completion and the saved clip', () async {
    final service = FakeClipRenderService();
    final container = ProviderContainer(
      overrides: [clipRenderServiceProvider.overrideWithValue(service)],
    );
    addTearDown(container.dispose);
    service.result.complete(_clip);

    await container.read(clipRenderProvider.notifier).render(
          source: _source,
          startMs: 0,
          endMs: 30000,
        );

    final state = container.read(clipRenderProvider);
    expect(service.renderCount, 1);
    expect(state.progress, 1);
    expect(state.clip?.fileName, 'clip_1.mp4');
    expect(state.errorMessage, isNull);
  });

  test('cancels an active render and clears progress', () async {
    final service = FakeClipRenderService();
    final container = ProviderContainer(
      overrides: [clipRenderServiceProvider.overrideWithValue(service)],
    );
    addTearDown(container.dispose);
    final renderFuture = container.read(clipRenderProvider.notifier).render(
          source: _source,
          startMs: 0,
          endMs: 30000,
        );

    await service.started.future;
    expect(container.read(clipRenderProvider).isRendering, isTrue);
    await container.read(clipRenderProvider.notifier).cancel();
    await renderFuture;

    expect(service.cancelRequested, isTrue);
    expect(container.read(clipRenderProvider).isRendering, isFalse);
    expect(container.read(clipRenderProvider).errorMessage, isNull);
  });
}
