import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'clip_analysis_service.dart';
import 'video_source.dart';

final clipAnalysisServiceProvider = Provider<ClipAnalysisService>(
  (ref) => AndroidClipAnalysisService(),
);

final clipAnalysisProvider =
    NotifierProvider<ClipAnalysisController, ClipAnalysisState>(
      ClipAnalysisController.new,
    );

class ClipAnalysisState {
  const ClipAnalysisState({
    this.isAnalyzing = false,
    this.isCancelling = false,
    this.stage,
    this.progress = 0,
    this.sourceUri,
    this.result,
    this.errorMessage,
  });

  final bool isAnalyzing;
  final bool isCancelling;
  final String? stage;
  final double progress;
  final String? sourceUri;
  final ClipAnalysisResult? result;
  final String? errorMessage;
}

class ClipAnalysisController extends Notifier<ClipAnalysisState> {
  @override
  ClipAnalysisState build() => const ClipAnalysisState();

  Future<void> analyze(VideoSource source) async {
    if (state.isAnalyzing) return;
    state = ClipAnalysisState(
      isAnalyzing: true,
      stage: 'Getting ready…',
      sourceUri: source.uri,
    );

    try {
      final result = await ref
          .read(clipAnalysisServiceProvider)
          .analyze(
            source: source,
            onStage: (stage) {
              state = ClipAnalysisState(
                isAnalyzing: true,
                stage: stage,
                progress: 0,
                sourceUri: source.uri,
              );
            },
            onProgress: (progress) {
              state = ClipAnalysisState(
                isAnalyzing: true,
                stage: state.stage,
                progress: progress.clamp(0, 1).toDouble(),
                sourceUri: source.uri,
              );
            },
          );
      state = ClipAnalysisState(sourceUri: source.uri, result: result);
    } on AnalysisCancelledException catch (_) {
      state = const ClipAnalysisState();
    } on StateError catch (error) {
      state = ClipAnalysisState(
        sourceUri: source.uri,
        errorMessage: error.message,
      );
    } on FormatException catch (error) {
      state = ClipAnalysisState(
        sourceUri: source.uri,
        errorMessage: error.message,
      );
    } catch (error) {
      final message = error.toString();
      state = ClipAnalysisState(
        sourceUri: source.uri,
        errorMessage: message.startsWith('WhisperException: ')
            ? message.substring('WhisperException: '.length)
            : 'Could not analyze this video. Please try again.',
      );
    }
  }

  Future<void> cancel() async {
    if (!state.isAnalyzing || state.isCancelling) return;
    state = ClipAnalysisState(
      isAnalyzing: true,
      isCancelling: true,
      stage: 'Cancelling analysis…',
      progress: state.progress,
      sourceUri: state.sourceUri,
    );
    try {
      await ref.read(clipAnalysisServiceProvider).cancel();
    } catch (_) {
      // The analyze request settles after its active stage observes cancellation.
    }
  }
}
