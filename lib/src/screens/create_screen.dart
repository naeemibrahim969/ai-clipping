import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../video/clip_render_controller.dart';
import '../video/clip_edit_controller.dart';
import '../video/clip_format.dart';
import '../video/clip_analysis_controller.dart';
import '../video/clip_analysis_service.dart';
import '../theme/app_theme.dart';
import '../video/video_selection_controller.dart';
import '../video/video_source.dart';
import '../video/clip_library_service.dart';
import '../ads/ads_coordinator.dart';
import '../ads/suggestion_unlock_controller.dart';

class CreateScreen extends ConsumerWidget {
  const CreateScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final selection = ref.watch(videoSelectionProvider);
    final controller = ref.read(videoSelectionProvider.notifier);
    final renderState = ref.watch(clipRenderProvider);
    final renderController = ref.read(clipRenderProvider.notifier);
    final analysisState = ref.watch(clipAnalysisProvider);
    final analysisController = ref.read(clipAnalysisProvider.notifier);
    final editState = ref.watch(clipEditProvider);
    final editController = ref.read(clipEditProvider.notifier);
    ref.listen(clipRenderProvider, (previous, next) {
      if (previous?.clip == null && next.clip != null) {
        ref.read(clipLibraryProvider.notifier).refresh();
      }
    });
    ref.listen(videoSelectionProvider, (previous, next) {
      if (previous?.source?.uri != next.source?.uri) editController.clear();
    });

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 30),
        children: [
          Text(
            'CREATE',
            style: theme.textTheme.labelSmall?.copyWith(
              color: AppTheme.muted,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 10),
          Text('Choose your video', style: theme.textTheme.headlineMedium),
          const SizedBox(height: 8),
          Text(
            'Select a video on your phone, up to 30 minutes long. Your original stays where it is.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 22),
          _PickerCard(selection: selection, onTap: controller.pickVideo),
          if (selection.errorMessage != null) ...[
            const SizedBox(height: 12),
            _MessageCard(
              key: const ValueKey('video-error'),
              icon: Icons.error_outline_rounded,
              title: 'Could not use this video',
              message: selection.errorMessage!,
              color: const Color(0xFFB73E4B),
              background: const Color(0xFFFFF0F0),
            ),
          ],
          if (selection.source case final source?) ...[
            const SizedBox(height: 16),
            _SelectedVideoCard(source: source),
            const SizedBox(height: 12),
            if (!source.isWithinDurationLimit)
              _MessageCard(
                key: const ValueKey('duration-warning'),
                icon: Icons.schedule_rounded,
                title: 'This video is longer than 30 minutes',
                message: 'Choose a shorter video to continue. The selected file has not been changed.',
                color: const Color(0xFF9A5A10),
                background: const Color(0xFFFFF5E8),
              )
            else if (!selection.hasEnoughSpace)
              _MessageCard(
                key: const ValueKey('storage-warning'),
                icon: Icons.storage_rounded,
                title: 'Free up some phone storage',
                message:
                    'We estimate about ${formatBytes(selection.requiredBytes!)} for the first 5 clips and temporary work space. ${formatBytes(selection.availableBytes ?? 0)} is available.',
                color: const Color(0xFF9A5A10),
                background: const Color(0xFFFFF5E8),
              )
            else
              _MessageCard(
                key: const ValueKey('storage-ready'),
                icon: Icons.check_circle_outline_rounded,
                title: 'Storage check passed',
                message:
                    '${formatBytes(selection.availableBytes!)} free. Estimated need: ${formatBytes(selection.requiredBytes!)} for the first 5 clips and temporary work space.',
                color: const Color(0xFF268262),
                background: const Color(0xFFECF8F2),
              ),
            if (selection.isReady) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: const Color(0xFFECE9FA),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.check_rounded, color: AppTheme.violet, size: 18),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Source and storage checks passed. Choose a segment to render.',
                        style: TextStyle(
                          color: Color(0xFF51457D),
                          fontSize: 12,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _AnalysisPanel(
                source: source,
                state: analysisState,
                onAnalyze: () => analysisController.analyze(source),
                onCancel: analysisController.cancel,
                onUseSuggestion: (suggestion) {
                  controller.setTrimRange(suggestion.startMs, suggestion.endMs);
                  editController.loadSuggestion(
                    hook: suggestion.hook,
                    caption: suggestion.excerpt,
                  );
                },
              ),
              if (source.durationMs >= 1000) ...[
                const SizedBox(height: 18),
                _TrimRangeEditor(
                  source: source,
                  selection: selection,
                  enabled: !renderState.isRendering,
                  onChanged: controller.setTrimRange,
                ),
                const SizedBox(height: 14),
                _CreatorReviewPanel(
                  source: source,
                  selection: selection,
                  editState: editState,
                  onHookChanged: editController.setHook,
                  onCaptionChanged: editController.setCaption,
                  onAspectRatioChanged: editController.setAspectRatio,
                  onReframeChanged: editController.setReframeX,
                ),
                const SizedBox(height: 14),
                _RenderPanel(
                  source: source,
                  selection: selection,
                  state: renderState,
                  onRender: () async {
                    // The preview owns a hardware video decoder. Release it
                    // before Media3 starts its decoder/encoder pipeline.
                    await _SourceVideoPreviewSession.instance
                        .releaseForRender();
                    try {
                      await renderController.render(
                        source: source,
                        startMs: selection.trimStartMs,
                        endMs: selection.trimEndMs,
                        hook: editState.hook,
                        caption: editState.caption,
                        aspectRatio: editState.aspectRatio,
                        reframeX: editState.reframeX,
                      );
                    } finally {
                      await _SourceVideoPreviewSession.instance
                          .restoreAfterRender();
                    }
                  },
                  onCancel: renderController.cancel,
                ),
              ],
            ],
          ],
          const SizedBox(height: 20),
          const _PrivacyNote(),
        ],
      ),
    );
  }
}

class _AnalysisPanel extends ConsumerWidget {
  const _AnalysisPanel({
    required this.source,
    required this.state,
    required this.onAnalyze,
    required this.onCancel,
    required this.onUseSuggestion,
  });

  final VideoSource source;
  final ClipAnalysisState state;
  final VoidCallback onAnalyze;
  final VoidCallback onCancel;
  final void Function(ClipSuggestion suggestion) onUseSuggestion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isForSource = state.sourceUri == source.uri;
    final result = isForSource ? state.result : null;
    final errorMessage = isForSource ? state.errorMessage : null;
    final requiredBytes = StorageEstimate.requiredBytesForAnalysis(source);
    final unlockState = ref.watch(suggestionUnlockProvider(source.uri));
    final unlockedBatches = unlockState.valueOrNull ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (errorMessage != null) ...[
          _MessageCard(
            key: const ValueKey('analysis-error'),
            icon: Icons.error_outline_rounded,
            title: 'Analysis could not finish',
            message: errorMessage,
            color: const Color(0xFFB73E4B),
            background: const Color(0xFFFFF0F0),
          ),
          const SizedBox(height: 10),
        ],
        if (state.isAnalyzing && isForSource)
          Container(
            key: const ValueKey('analysis-progress'),
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(17),
              border: Border.all(color: const Color(0xFFEDEDF2)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  state.stage ?? 'Analyzing video…',
                  style: const TextStyle(
                    color: AppTheme.ink,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                LinearProgressIndicator(
                  value: state.progress > 0 ? state.progress : null,
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: state.isCancelling ? null : onCancel,
                    child: const Text('Cancel'),
                  ),
                ),
              ],
            ),
          )
        else if (result != null)
          _SuggestionList(
            result: result,
            onUseSuggestion: onUseSuggestion,
            unlockedBatches: unlockedBatches,
            onUnlock: () async {
              if (!AdsCoordinator.instance.initialized) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Set your ad privacy choice in Settings before watching an ad.',
                    ),
                  ),
                );
                return;
              }
              final earned = await ref
                  .read(suggestionUnlockProvider(source.uri).notifier)
                  .unlockAfterReward(source.uri);
              if (!earned && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'No rewarded ad is ready right now. Your unlocked suggestions are still available.',
                    ),
                  ),
                );
              }
            },
          )
        else
          OutlinedButton.icon(
            key: const ValueKey('analyze-video-button'),
            onPressed: state.isAnalyzing ? null : onAnalyze,
            icon: const Icon(Icons.auto_awesome_rounded, size: 18),
            label: const Text('Find clip suggestions'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.violet,
              side: const BorderSide(color: Color(0xFFDAD5F1)),
              minimumSize: const Size(0, 49),
              textStyle: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        if (result == null && !(state.isAnalyzing && isForSource)) ...[
          const SizedBox(height: 6),
          Text(
            'Runs on this phone. First use downloads the multilingual speech model once (about ${formatBytes(StorageEstimate.tinySpeechModelBytes)}), plus temporary audio space.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppTheme.muted,
              fontSize: 10,
              height: 1.4,
            ),
          ),
          Text(
            'Estimated first-use space: ${formatBytes(requiredBytes)}',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppTheme.muted,
              fontSize: 10,
              height: 1.4,
            ),
          ),
        ],
      ],
    );
  }
}

class _SuggestionList extends StatelessWidget {
  const _SuggestionList({
    required this.result,
    required this.onUseSuggestion,
    required this.unlockedBatches,
    required this.onUnlock,
  });

  final ClipAnalysisResult result;
  final void Function(ClipSuggestion suggestion) onUseSuggestion;
  final int unlockedBatches;
  final VoidCallback onUnlock;

  @override
  Widget build(BuildContext context) {
    if (result.transcript.isEmpty) {
      return const _MessageCard(
        key: ValueKey('no-speech-result'),
        icon: Icons.record_voice_over_outlined,
        title: 'No clear speech found',
        message: 'Try a video with spoken dialogue or choose another source.',
        color: Color(0xFF9A5A10),
        background: Color(0xFFFFF5E8),
      );
    }
    if (result.suggestions.isEmpty) {
      return const _MessageCard(
        key: ValueKey('no-suggestions-result'),
        icon: Icons.lightbulb_outline_rounded,
        title: 'No clip suggestions yet',
        message: 'There was not enough speech in a 30-second section to suggest a moment. You can still choose a segment below.',
        color: Color(0xFF9A5A10),
        background: Color(0xFFFFF5E8),
      );
    }

    return Column(
      key: const ValueKey('clip-suggestions'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Suggested moments',
                style: TextStyle(
                  color: AppTheme.ink,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Text(
              'On-device · ${result.language}',
              style: const TextStyle(color: AppTheme.muted, fontSize: 10),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Text(
          'These are transcript-based ideas. Review each one before creating a clip.',
          style: TextStyle(color: AppTheme.muted, fontSize: 11, height: 1.4),
        ),
        const SizedBox(height: 9),
        for (
          var index = 0;
          index < result.suggestions.length && index < 5 + unlockedBatches * 5;
          index++
        ) ...[
          _SuggestionCard(
            suggestion: result.suggestions[index],
            index: index + 1,
            onUse: () => onUseSuggestion(result.suggestions[index]),
          ),
          if (index != result.suggestions.length - 1 &&
              index < 5 + unlockedBatches * 5 - 1)
            const SizedBox(height: 8),
        ],
        if (result.suggestions.length > 5 + unlockedBatches * 5 &&
            unlockedBatches < 2) ...[
          const SizedBox(height: 10),
          if (AdsCoordinator.instance.rewardedEnabled)
            OutlinedButton.icon(
              onPressed: AdsCoordinator.instance.initialized ? onUnlock : null,
              icon: const Icon(Icons.play_circle_outline),
              label: const Text(
                'Watch an optional ad to unlock 5 more moments',
              ),
            )
          else
            const Text(
              'Up to 10 more moments can be unlocked after AppLovin ad IDs are configured.',
              style: TextStyle(color: AppTheme.muted, fontSize: 11),
            ),
        ],
      ],
    );
  }
}

class _SuggestionCard extends StatelessWidget {
  const _SuggestionCard({
    required this.suggestion,
    required this.index,
    required this.onUse,
  });

  final ClipSuggestion suggestion;
  final int index;
  final VoidCallback onUse;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: ValueKey('suggestion-$index'),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: const Color(0xFFEDEDF2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: Color(0xFFECE9FA),
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '$index',
                  style: const TextStyle(
                    color: AppTheme.violet,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  suggestion.hook,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppTheme.ink,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '${formatDuration(Duration(milliseconds: suggestion.startMs))}–${formatDuration(Duration(milliseconds: suggestion.endMs))}',
                style: const TextStyle(color: AppTheme.muted, fontSize: 10),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            suggestion.reason,
            style: const TextStyle(
              color: AppTheme.violet,
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            suggestion.excerpt,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppTheme.muted,
              fontSize: 10,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 7),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: onUse,
              icon: const Icon(Icons.tune_rounded, size: 15),
              label: const Text('Use this moment'),
              style: TextButton.styleFrom(
                foregroundColor: AppTheme.violet,
                visualDensity: VisualDensity.compact,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TrimRangeEditor extends StatelessWidget {
  const _TrimRangeEditor({
    required this.source,
    required this.selection,
    required this.enabled,
    required this.onChanged,
  });

  final VideoSource source;
  final VideoSelectionState selection;
  final bool enabled;
  final void Function(int startMs, int endMs) onChanged;

  @override
  Widget build(BuildContext context) {
    final maxSeconds = source.durationMs / 1000;
    final startSeconds = selection.trimStartMs / 1000;
    final endSeconds = selection.trimEndMs / 1000;

    return Container(
      padding: const EdgeInsets.fromLTRB(15, 15, 15, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFEDEDF2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Choose a 30-second segment',
            style: TextStyle(
              color: AppTheme.ink,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          const Text(
            'Drag either handle to set the clip start and end.',
            style: TextStyle(color: AppTheme.muted, fontSize: 11),
          ),
          const SizedBox(height: 8),
          RangeSlider(
            key: const ValueKey('trim-range'),
            values: RangeValues(startSeconds, endSeconds),
            min: 0,
            max: maxSeconds,
            divisions: source.duration.inSeconds.clamp(1, 1800),
            labels: RangeLabels(
              formatDuration(Duration(milliseconds: selection.trimStartMs)),
              formatDuration(Duration(milliseconds: selection.trimEndMs)),
            ),
            onChanged: enabled
                ? (range) {
                    var start = (range.start * 1000).round();
                    var end = (range.end * 1000).round();
                    if (end - start > 30000) {
                      if (range.start != startSeconds) {
                        end = start + 30000;
                        if (end > source.durationMs) {
                          end = source.durationMs;
                          start = end - 30000;
                        }
                      } else {
                        start = end - 30000;
                      }
                    }
                    onChanged(
                      start.clamp(0, source.durationMs).toInt(),
                      end.clamp(0, source.durationMs).toInt(),
                    );
                  }
                : null,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                Text(
                  'Start ${formatDuration(Duration(milliseconds: selection.trimStartMs))}',
                  style: const TextStyle(color: AppTheme.muted, fontSize: 10),
                ),
                const Spacer(),
                Text(
                  'End ${formatDuration(Duration(milliseconds: selection.trimEndMs))}',
                  style: const TextStyle(color: AppTheme.muted, fontSize: 10),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CreatorReviewPanel extends StatelessWidget {
  const _CreatorReviewPanel({
    required this.source,
    required this.selection,
    required this.editState,
    required this.onHookChanged,
    required this.onCaptionChanged,
    required this.onAspectRatioChanged,
    required this.onReframeChanged,
  });

  final VideoSource source;
  final VideoSelectionState selection;
  final ClipEditState editState;
  final ValueChanged<String> onHookChanged;
  final ValueChanged<String> onCaptionChanged;
  final ValueChanged<ClipAspectRatio> onAspectRatioChanged;
  final ValueChanged<double> onReframeChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text(
        'Review your clip',
        style: TextStyle(
          color: AppTheme.ink,
          fontSize: 14,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 9),
      _SourceVideoPreview(
        source: source,
        startMs: selection.trimStartMs,
        aspectRatio: editState.aspectRatio,
        reframeX: editState.reframeX,
        hook: editState.hook,
        caption: editState.caption,
      ),
      const SizedBox(height: 12),
      const Text(
        'Format',
        style: TextStyle(
          color: AppTheme.ink,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 6),
      SegmentedButton<ClipAspectRatio>(
        key: const ValueKey('clip-format-selector'),
        segments: [
          for (final ratio in ClipAspectRatio.values)
            ButtonSegment(value: ratio, label: Text(ratio.label)),
        ],
        selected: {editState.aspectRatio},
        onSelectionChanged: (values) => onAspectRatioChanged(values.first),
      ),
      const SizedBox(height: 12),
      if (editState.aspectRatio != ClipAspectRatio.landscape) ...[
        const Text(
          'Reframe horizontally',
          style: TextStyle(
            color: AppTheme.ink,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        Slider(
          key: const ValueKey('clip-reframe-slider'),
          min: -1,
          max: 1,
          divisions: 20,
          value: editState.reframeX,
          onChanged: onReframeChanged,
        ),
      ],
      _ClipTextFields(
        hook: editState.hook,
        caption: editState.caption,
        onHookChanged: onHookChanged,
        onCaptionChanged: onCaptionChanged,
      ),
      const SizedBox(height: 4),
      const Text(
        'The title and caption are previewed here and burned into the saved MP4.',
        style: TextStyle(color: AppTheme.muted, fontSize: 10, height: 1.4),
      ),
    ],
  );
}

class _SourceVideoPreview extends StatefulWidget {
  const _SourceVideoPreview({
    required this.source,
    required this.startMs,
    required this.aspectRatio,
    required this.reframeX,
    required this.hook,
    required this.caption,
  });

  final VideoSource source;
  final int startMs;
  final ClipAspectRatio aspectRatio;
  final double reframeX;
  final String hook;
  final String caption;

  @override
  State<_SourceVideoPreview> createState() => _SourceVideoPreviewState();
}

class _SourceVideoPreviewState extends State<_SourceVideoPreview> {
  VideoPlayerController? _controller;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _SourceVideoPreviewSession.instance.register(
      release: _releaseForRender,
      restore: _restoreAfterRender,
    );
    _open();
  }

  @override
  void didUpdateWidget(covariant _SourceVideoPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source.uri != widget.source.uri) {
      _disposeController();
      _open();
    } else if (oldWidget.startMs != widget.startMs && _ready) {
      _controller?.seekTo(Duration(milliseconds: widget.startMs));
    }
  }

  Future<void> _open() async {
    final controller = VideoPlayerController.contentUri(
      Uri.parse(widget.source.uri),
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _controller = controller;
    try {
      await controller.initialize();
      if (!mounted || _controller != controller) {
        await controller.dispose();
        return;
      }
      await controller.seekTo(Duration(milliseconds: widget.startMs));
      await controller.setLooping(true);
      await controller.play();
      if (mounted && _controller == controller) {
        setState(() => _ready = true);
      }
    } catch (_) {
      if (mounted) setState(() => _ready = false);
    }
  }

  void _disposeController() {
    final controller = _controller;
    _controller = null;
    _ready = false;
    controller?.dispose();
  }

  Future<void> _releaseForRender() async {
    final controller = _controller;
    _controller = null;
    _ready = false;
    if (mounted) setState(() {});
    if (controller == null) return;
    try {
      await controller.pause();
    } catch (_) {
      // Disposing still releases the platform decoder if pause fails.
    }
    await controller.dispose();
  }

  Future<void> _restoreAfterRender() async {
    if (!mounted || _controller != null) return;
    await _open();
  }

  @override
  void dispose() {
    _SourceVideoPreviewSession.instance.unregister();
    _disposeController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Container(
      key: const ValueKey('clip-preview'),
      height: 250,
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFF17151F),
        borderRadius: BorderRadius.circular(18),
      ),
      child: _ready && controller != null
          ? Center(
              child: AspectRatio(
                aspectRatio: widget.aspectRatio.value,
                child: ClipRect(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      FittedBox(
                        fit: BoxFit.cover,
                        alignment: Alignment(widget.reframeX, 0),
                        child: SizedBox(
                          width: controller.value.size.width,
                          height: controller.value.size.height,
                          child: VideoPlayer(controller),
                        ),
                      ),
                      Align(
                        alignment: Alignment.topCenter,
                        child: _PreviewText(widget.hook),
                      ),
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: _PreviewText(widget.caption),
                      ),
                      Center(
                        child: IconButton.filledTonal(
                          key: const ValueKey('preview-play-pause'),
                          onPressed: () => controller.value.isPlaying
                              ? controller.pause()
                              : controller.play(),
                          icon: Icon(
                            controller.value.isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          : const Center(
              child: Text(
                'Video preview is unavailable for this file.',
                style: TextStyle(color: Colors.white70, fontSize: 11),
              ),
            ),
    );
  }
}

class _SourceVideoPreviewSession {
  _SourceVideoPreviewSession._();

  static final instance = _SourceVideoPreviewSession._();

  Future<void> Function()? _release;
  Future<void> Function()? _restore;

  void register({
    required Future<void> Function() release,
    required Future<void> Function() restore,
  }) {
    _release = release;
    _restore = restore;
  }

  void unregister() {
    _release = null;
    _restore = null;
  }

  Future<void> releaseForRender() async => await _release?.call();

  Future<void> restoreAfterRender() async => await _restore?.call();
}

class _ClipTextFields extends StatefulWidget {
  const _ClipTextFields({
    required this.hook,
    required this.caption,
    required this.onHookChanged,
    required this.onCaptionChanged,
  });

  final String hook;
  final String caption;
  final ValueChanged<String> onHookChanged;
  final ValueChanged<String> onCaptionChanged;

  @override
  State<_ClipTextFields> createState() => _ClipTextFieldsState();
}

class _ClipTextFieldsState extends State<_ClipTextFields> {
  late final TextEditingController _hookController;
  late final TextEditingController _captionController;

  @override
  void initState() {
    super.initState();
    _hookController = TextEditingController(text: widget.hook);
    _captionController = TextEditingController(text: widget.caption);
  }

  @override
  void didUpdateWidget(covariant _ClipTextFields oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.hook != widget.hook && _hookController.text != widget.hook) {
      _hookController.value = TextEditingValue(
        text: widget.hook,
        selection: TextSelection.collapsed(offset: widget.hook.length),
      );
    }
    if (oldWidget.caption != widget.caption &&
        _captionController.text != widget.caption) {
      _captionController.value = TextEditingValue(
        text: widget.caption,
        selection: TextSelection.collapsed(offset: widget.caption.length),
      );
    }
  }

  @override
  void dispose() {
    _hookController.dispose();
    _captionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TextField(
        key: const ValueKey('clip-hook-field'),
        controller: _hookController,
        maxLength: 80,
        decoration: const InputDecoration(
          labelText: 'Hook / title',
          hintText: 'Add a short opening line',
          border: OutlineInputBorder(),
          counterText: '',
        ),
        onChanged: widget.onHookChanged,
      ),
      const SizedBox(height: 10),
      TextField(
        key: const ValueKey('clip-caption-field'),
        controller: _captionController,
        minLines: 2,
        maxLines: 4,
        maxLength: 240,
        decoration: const InputDecoration(
          labelText: 'Caption',
          hintText: 'Edit the caption shown on the clip',
          border: OutlineInputBorder(),
        ),
        onChanged: widget.onCaptionChanged,
      ),
    ],
  );
}

class _PreviewText extends StatelessWidget {
  const _PreviewText(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    if (text.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
      child: Text(
        text,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.w800,
          shadows: [Shadow(color: Colors.black, blurRadius: 6)],
          backgroundColor: Color(0x99000000),
        ),
      ),
    );
  }
}

class _RenderPanel extends StatelessWidget {
  const _RenderPanel({
    required this.source,
    required this.selection,
    required this.state,
    required this.onRender,
    required this.onCancel,
  });

  final VideoSource source;
  final VideoSelectionState selection;
  final ClipRenderState state;
  final VoidCallback onRender;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final clipDurationMs = selection.trimEndMs - selection.trimStartMs;
    final requiredBytes = StorageEstimate.requiredBytesForClip(
      source,
      clipDurationMs,
    );
    final hasEnoughSpace = (selection.availableBytes ?? 0) >= requiredBytes;
    final savedClip = state.clip?.sourceUri == source.uri ? state.clip : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state.errorMessage != null) ...[
          _MessageCard(
            key: const ValueKey('render-error'),
            icon: Icons.error_outline_rounded,
            title: 'Clip not created',
            message: state.errorMessage!,
            color: const Color(0xFFB73E4B),
            background: const Color(0xFFFFF0F0),
          ),
          const SizedBox(height: 12),
        ],
        if (state.isRendering)
          Container(
            key: const ValueKey('render-progress'),
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFEDEDF2)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  state.isCancelling
                      ? 'Cancelling clip…'
                      : 'Creating your clip…',
                  style: const TextStyle(
                    color: AppTheme.ink,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                LinearProgressIndicator(value: state.progress),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: state.isCancelling ? null : onCancel,
                    child: const Text('Cancel'),
                  ),
                ),
              ],
            ),
          )
        else
          FilledButton.icon(
            key: const ValueKey('render-clip-button'),
            onPressed: hasEnoughSpace && clipDurationMs >= 1000
                ? onRender
                : null,
            icon: const Icon(Icons.movie_creation_outlined, size: 19),
            label: const Text('Create clip'),
          ),
        const SizedBox(height: 8),
        Text(
          hasEnoughSpace
              ? 'Estimated space for this clip: ${formatBytes(requiredBytes)}'
              : 'This clip needs about ${formatBytes(requiredBytes)}. Select a shorter segment or free up storage.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: hasEnoughSpace ? AppTheme.muted : const Color(0xFF9A5A10),
            fontSize: 10,
          ),
        ),
        if (savedClip != null) ...[
          const SizedBox(height: 13),
          Container(
            key: const ValueKey('rendered-clip'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFECF8F2),
              borderRadius: BorderRadius.circular(15),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.check_circle_rounded,
                  color: Color(0xFF268262),
                  size: 19,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Clip saved on this phone',
                        style: TextStyle(
                          color: Color(0xFF268262),
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${savedClip.folderName}/${savedClip.fileName}  ·  ${formatBytes(savedClip.sizeBytes)}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF477766),
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'The start may move slightly earlier to the nearest video keyframe.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.muted, fontSize: 10),
          ),
        ],
      ],
    );
  }
}

class _PickerCard extends StatelessWidget {
  const _PickerCard({required this.selection, required this.onTap});

  final VideoSelectionState selection;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isSelected = selection.source != null;

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        key: const ValueKey('pick-video'),
        onTap: selection.isPicking ? null : onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.all(17),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFFDAD5F1)
                  : const Color(0xFFE8E5F4),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: const Color(0xFFF1EEFF),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: selection.isPicking
                    ? const Padding(
                        padding: EdgeInsets.all(13),
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        isSelected
                            ? Icons.video_file_rounded
                            : Icons.add_to_drive_rounded,
                        color: AppTheme.violet,
                        size: 22,
                      ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      selection.isPicking
                          ? 'Opening videos…'
                          : isSelected
                          ? 'Choose a different video'
                          : 'Browse videos',
                      style: const TextStyle(
                        color: AppTheme.ink,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'MP4, MOV and other phone video formats',
                      style: TextStyle(color: AppTheme.muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: AppTheme.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectedVideoCard extends StatelessWidget {
  const _SelectedVideoCard({required this.source});

  final VideoSource source;

  @override
  Widget build(BuildContext context) {
    final resolution = source.width > 0 && source.height > 0
        ? '${source.width} × ${source.height}'
        : 'Resolution unavailable';

    return Container(
      key: const ValueKey('selected-video'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(19),
        border: Border.all(color: const Color(0xFFEDEDF2)),
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 62,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFAD9AEF), Color(0xFF5842A6)],
              ),
              borderRadius: BorderRadius.circular(13),
            ),
            child: const Icon(
              Icons.play_arrow_rounded,
              color: Colors.white,
              size: 29,
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  source.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppTheme.ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${formatDuration(source.duration)}  ·  ${formatBytes(source.sizeBytes)}',
                  style: const TextStyle(color: AppTheme.muted, fontSize: 10),
                ),
                const SizedBox(height: 3),
                Text(
                  resolution,
                  style: const TextStyle(color: AppTheme.muted, fontSize: 10),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    required this.color,
    required this.background,
  });

  final IconData icon;
  final String title;
  final String message;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(15),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 19),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: color,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  message,
                  style: TextStyle(color: color, fontSize: 11, height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PrivacyNote extends StatelessWidget {
  const _PrivacyNote();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: const Color(0xFFECE9FA),
        borderRadius: BorderRadius.circular(16),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lock_outline_rounded, color: AppTheme.violet, size: 18),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'The app reads the video directly from your phone. It does not upload or move your original.',
              style: TextStyle(
                color: Color(0xFF51457D),
                fontSize: 12,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
