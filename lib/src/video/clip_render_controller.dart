import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'clip_render_service.dart';
import 'clip_format.dart';
import 'video_source.dart';

final clipRenderServiceProvider = Provider<ClipRenderService>(
  (ref) => AndroidClipRenderService(),
);

final clipRenderProvider =
    NotifierProvider<ClipRenderController, ClipRenderState>(
      ClipRenderController.new,
    );

class ClipRenderState {
  const ClipRenderState({
    this.isRendering = false,
    this.isCancelling = false,
    this.progress = 0,
    this.clip,
    this.errorMessage,
  });

  final bool isRendering;
  final bool isCancelling;
  final double progress;
  final RenderedClip? clip;
  final String? errorMessage;
}

class ClipRenderController extends Notifier<ClipRenderState> {
  @override
  ClipRenderState build() => const ClipRenderState();

  Future<void> render({
    required VideoSource source,
    required int startMs,
    required int endMs,
    String hook = '',
    String caption = '',
    ClipAspectRatio aspectRatio = ClipAspectRatio.landscape,
    double reframeX = 0,
  }) async {
    if (state.isRendering) return;
    state = const ClipRenderState(isRendering: true);

    try {
      final requiredBytes = StorageEstimate.requiredBytesForClip(
        source,
        endMs - startMs,
      );
      final availableBytes = await ref
          .read(clipRenderServiceProvider)
          .availableBytes();
      if (availableBytes < requiredBytes) {
        state = ClipRenderState(
          errorMessage:
              'There is not enough free space. This clip needs about ${formatBytes(requiredBytes)}; ${formatBytes(availableBytes)} is available.',
        );
        return;
      }

      final clip = await ref
          .read(clipRenderServiceProvider)
          .render(
            source: source,
            startMs: startMs,
            endMs: endMs,
            hook: hook,
            caption: caption,
            aspectRatio: aspectRatio,
            reframeX: reframeX,
            onProgress: (progress) {
              state = ClipRenderState(isRendering: true, progress: progress);
            },
          );
      state = ClipRenderState(progress: 1, clip: clip);
    } on PlatformException catch (error) {
      if (error.code == 'cancelled') {
        state = const ClipRenderState();
      } else {
        state = ClipRenderState(
          errorMessage: error.message ?? 'The clip could not be created.',
        );
      }
    } on FormatException catch (error) {
      state = ClipRenderState(errorMessage: error.message);
    } catch (_) {
      state = const ClipRenderState(
        errorMessage: 'The clip could not be created. Please try again.',
      );
    }
  }

  Future<void> cancel() async {
    if (!state.isRendering || state.isCancelling) return;
    state = ClipRenderState(
      isRendering: true,
      isCancelling: true,
      progress: state.progress,
    );
    try {
      await ref.read(clipRenderServiceProvider).cancel();
    } catch (_) {
      // The render request reports its final state through render().
    }
  }
}
