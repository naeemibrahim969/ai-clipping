import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'clip_format.dart';

final clipEditProvider = NotifierProvider<ClipEditController, ClipEditState>(
  ClipEditController.new,
);

class ClipEditState {
  const ClipEditState({
    this.hook = '',
    this.caption = '',
    this.aspectRatio = ClipAspectRatio.vertical,
    this.reframeX = 0,
  });

  final String hook;
  final String caption;
  final ClipAspectRatio aspectRatio;
  final double reframeX;

  ClipEditState copyWith({
    String? hook,
    String? caption,
    ClipAspectRatio? aspectRatio,
    double? reframeX,
  }) => ClipEditState(
    hook: hook ?? this.hook,
    caption: caption ?? this.caption,
    aspectRatio: aspectRatio ?? this.aspectRatio,
    reframeX: reframeX ?? this.reframeX,
  );
}

class ClipEditController extends Notifier<ClipEditState> {
  @override
  ClipEditState build() => const ClipEditState();

  void setHook(String value) => state = state.copyWith(hook: value);
  void setCaption(String value) => state = state.copyWith(caption: value);
  void setAspectRatio(ClipAspectRatio value) =>
      state = state.copyWith(aspectRatio: value);
  void setReframeX(double value) =>
      state = state.copyWith(reframeX: value.clamp(-1, 1).toDouble());

  void loadSuggestion({required String hook, required String caption}) {
    state = state.copyWith(hook: hook, caption: caption);
  }

  void clear() => state = const ClipEditState();
}
