import 'package:clipcraft/src/video/clip_edit_controller.dart';
import 'package:clipcraft/src/video/clip_format.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('keeps hook, caption, and aspect ratio in Riverpod state', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final controller = container.read(clipEditProvider.notifier);
    controller.setHook('A short opening');
    controller.setCaption('Review this quote.');
    controller.setAspectRatio(ClipAspectRatio.square);

    final state = container.read(clipEditProvider);
    expect(state.hook, 'A short opening');
    expect(state.caption, 'Review this quote.');
    expect(state.aspectRatio, ClipAspectRatio.square);
  });

  test('clears edits when requested for a newly selected source', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final controller = container.read(clipEditProvider.notifier);
    controller.loadSuggestion(hook: 'Hook', caption: 'Transcript excerpt');
    controller.setAspectRatio(ClipAspectRatio.landscape);
    controller.clear();

    expect(container.read(clipEditProvider), const ClipEditState());
  });
}
