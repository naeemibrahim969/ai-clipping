import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'video_import_service.dart';
import 'video_source.dart';
import 'clip_render_controller.dart';

final videoImportServiceProvider = Provider<VideoImportService>(
  (ref) => AndroidVideoImportService(),
);

final videoSelectionProvider =
    NotifierProvider<VideoSelectionController, VideoSelectionState>(
      VideoSelectionController.new,
    );

class VideoSelectionState {
  const VideoSelectionState({
    this.source,
    this.availableBytes,
    this.trimStartMs = 0,
    this.trimEndMs = 0,
    this.isPicking = false,
    this.errorMessage,
  });

  final VideoSource? source;
  final int? availableBytes;
  final int trimStartMs;
  final int trimEndMs;
  final bool isPicking;
  final String? errorMessage;

  int? get requiredBytes =>
      source == null ? null : StorageEstimate.requiredBytesFor(source!);

  bool get hasEnoughSpace =>
      source != null &&
      availableBytes != null &&
      StorageEstimate.hasEnoughSpace(source!, availableBytes!);

  bool get isReady => source?.isWithinDurationLimit == true && hasEnoughSpace;

  VideoSelectionState copyWith({
    VideoSource? source,
    int? availableBytes,
    int? trimStartMs,
    int? trimEndMs,
    bool? isPicking,
    String? errorMessage,
    bool clearSelection = false,
    bool clearError = false,
  }) {
    return VideoSelectionState(
      source: clearSelection ? null : source ?? this.source,
      availableBytes: clearSelection
          ? null
          : availableBytes ?? this.availableBytes,
      trimStartMs: clearSelection ? 0 : trimStartMs ?? this.trimStartMs,
      trimEndMs: clearSelection ? 0 : trimEndMs ?? this.trimEndMs,
      isPicking: isPicking ?? this.isPicking,
      errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
    );
  }
}

class VideoSelectionController extends Notifier<VideoSelectionState> {
  @override
  VideoSelectionState build() => const VideoSelectionState();

  Future<void> pickVideo() async {
    if (state.isPicking) return;
    state = state.copyWith(isPicking: true, clearError: true);

    try {
      final selection = await ref.read(videoImportServiceProvider).pickVideo();
      if (selection == null) {
        state = state.copyWith(isPicking: false);
        return;
      }
      state = VideoSelectionState(
        source: selection.source,
        availableBytes: selection.availableBytes,
        trimEndMs: math.min(30000, selection.source.durationMs),
      );
    } on FormatException catch (error) {
      state = state.copyWith(isPicking: false, errorMessage: error.message);
    } on PlatformException catch (error) {
      state = state.copyWith(
        isPicking: false,
        errorMessage: error.message ?? 'Could not open that video.',
      );
    } catch (_) {
      state = state.copyWith(
        isPicking: false,
        errorMessage: 'Could not read this video. Please choose another file.',
      );
    }
  }

  void clearSelection() {
    state = const VideoSelectionState();
  }

  Future<void> loadSource(
    VideoSource source, {
    required int startMs,
    required int endMs,
  }) async {
    final available = await ref
        .read(clipRenderServiceProvider)
        .availableBytes();
    state = VideoSelectionState(
      source: source,
      availableBytes: available,
      trimStartMs: startMs,
      trimEndMs: endMs,
    );
  }

  void setTrimRange(int startMs, int endMs) {
    final source = state.source;
    if (source == null || endMs <= startMs) return;
    final maxMs = source.durationMs;
    state = state.copyWith(
      trimStartMs: startMs.clamp(0, maxMs).toInt(),
      trimEndMs: endMs.clamp(0, maxMs).toInt(),
    );
  }
}
