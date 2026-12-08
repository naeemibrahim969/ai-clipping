import 'package:clipcraft/src/screens/create_screen.dart';
import 'package:clipcraft/src/video/clip_analysis_controller.dart';
import 'package:clipcraft/src/video/clip_analysis_service.dart';
import 'package:clipcraft/src/video/clip_edit_controller.dart';
import 'package:clipcraft/src/video/clip_render_controller.dart';
import 'package:clipcraft/src/video/clip_render_service.dart';
import 'package:clipcraft/src/video/clip_format.dart';
import 'package:clipcraft/src/video/video_import_service.dart';
import 'package:clipcraft/src/video/video_selection_controller.dart';
import 'package:clipcraft/src/video/video_source.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeVideoImportService implements VideoImportService {
  FakeVideoImportService(this.selection);

  final VideoSelection? selection;
  int pickCount = 0;

  @override
  Future<VideoSelection?> pickVideo() async {
    pickCount++;
    return selection;
  }
}

class FakeClipRenderService implements ClipRenderService {
  FakeClipRenderService(this.source);

  final VideoSource source;

  @override
  Future<int> availableBytes() async => 1024 * StorageEstimate.bytesPerMiB;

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
    onProgress(.5);
    return RenderedClip(
      path: '/private/app/clips/Creator interview/clip_1.mp4',
      sourceUri: this.source.uri,
      folderName: 'Creator interview',
      fileName: 'clip_1.mp4',
      sizeBytes: 10 * StorageEstimate.bytesPerMiB,
      durationMs: endMs - startMs,
      actualStartMs: startMs,
    );
  }

  @override
  Future<void> cancel() async {}
}

class FakeClipAnalysisService implements ClipAnalysisService {
  @override
  Future<int> availableBytes() async => 1024 * StorageEstimate.bytesPerMiB;

  @override
  Future<ClipAnalysisResult> analyze({
    required VideoSource source,
    required void Function(String stage) onStage,
    required void Function(double progress) onProgress,
  }) async {
    onStage('Transcribing on this phone…');
    onProgress(.8);
    return const ClipAnalysisResult(
      language: 'en',
      transcript: [
        TranscriptSegment(
          startMs: 0,
          endMs: 30000,
          text:
              'How do you turn one idea into a useful video? Start with a clear promise and share the steps.',
        ),
      ],
      suggestions: [
        ClipSuggestion(
          startMs: 0,
          endMs: 30000,
          hook: 'How do you turn one idea into a useful video?',
          excerpt:
              'How do you turn one idea into a useful video? Start with a clear promise and share the steps.',
          reason: 'Opens with a question',
          score: 2,
        ),
      ],
    );
  }

  @override
  Future<void> cancel() async {}
}

VideoSelection _selection({
  int durationMs = 5 * 60 * 1000,
  int availableBytes = 1024 * StorageEstimate.bytesPerMiB,
}) {
  return VideoSelection(
    source: VideoSource(
      uri: 'content://media/video/1',
      name: 'Creator interview.mp4',
      mimeType: 'video/mp4',
      sizeBytes: 100 * StorageEstimate.bytesPerMiB,
      durationMs: durationMs,
      width: 1920,
      height: 1080,
    ),
    availableBytes: availableBytes,
  );
}

Future<void> _openCreateScreen(
  WidgetTester tester,
  FakeVideoImportService service,
  {FakeClipRenderService? renderService,
  FakeClipAnalysisService? analysisService,}
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        videoImportServiceProvider.overrideWithValue(service),
        if (analysisService != null)
          clipAnalysisServiceProvider.overrideWithValue(analysisService),
        if (renderService != null)
          clipRenderServiceProvider.overrideWithValue(renderService),
      ],
      child: const MaterialApp(
        home: Scaffold(body: CreateScreen()),
      ),
    ),
  );
}

void main() {
  testWidgets('shows ready source details after the picker returns a video',
      (tester) async {
    final service = FakeVideoImportService(_selection());
    await _openCreateScreen(tester, service);

    await tester.tap(find.byKey(const ValueKey('pick-video')));
    await tester.pumpAndSettle();

    expect(service.pickCount, 1);
    expect(find.byKey(const ValueKey('selected-video')), findsOneWidget);
    expect(find.text('Creator interview.mp4'), findsOneWidget);
    expect(find.text('Storage check passed'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('trim-range')),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const ValueKey('trim-range')), findsOneWidget);
  });

  testWidgets('warns when the selected video exceeds 30 minutes',
      (tester) async {
    final service = FakeVideoImportService(
      _selection(durationMs: 31 * 60 * 1000),
    );
    await _openCreateScreen(tester, service);

    await tester.tap(find.byKey(const ValueKey('pick-video')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('duration-warning')), findsOneWidget);
    expect(find.text('Storage check passed'), findsNothing);
  });

  testWidgets('warns when free storage is below the estimate', (tester) async {
    final service = FakeVideoImportService(
      _selection(availableBytes: 32 * StorageEstimate.bytesPerMiB),
    );
    await _openCreateScreen(tester, service);

    await tester.tap(find.byKey(const ValueKey('pick-video')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('storage-warning')), findsOneWidget);
    expect(find.text('Free up some phone storage'), findsOneWidget);
  });

  testWidgets('renders a selected range and shows the saved clip',
      (tester) async {
    final selection = _selection();
    final importService = FakeVideoImportService(selection);
    final renderService = FakeClipRenderService(selection.source);
    await _openCreateScreen(
      tester,
      importService,
      renderService: renderService,
    );

    await tester.tap(find.byKey(const ValueKey('pick-video')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('trim-range')),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const ValueKey('trim-range')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('render-clip-button')),
      250,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('render-clip-button')));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('rendered-clip')),
      250,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ).first,
    );
    expect(find.byKey(const ValueKey('rendered-clip')), findsOneWidget);
    expect(find.text('Clip saved on this phone'), findsOneWidget);
  });

  testWidgets('shows local clip suggestions and applies a selected moment',
      (tester) async {
    await _openCreateScreen(
      tester,
      FakeVideoImportService(_selection()),
      analysisService: FakeClipAnalysisService(),
    );
    await tester.tap(find.byKey(const ValueKey('pick-video')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('analyze-video-button')),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const ValueKey('analyze-video-button')));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('clip-suggestions')),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const ValueKey('suggestion-1')), findsOneWidget);
    expect(find.text('On-device · en'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Use this moment').first,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Use this moment').first);
    await tester.pumpAndSettle();

    expect(find.text('Start 0:00'), findsOneWidget);
    expect(find.text('End 0:30'), findsOneWidget);
  });

  testWidgets('shows review preview, format presets, and editable text',
      (tester) async {
    await _openCreateScreen(tester, FakeVideoImportService(_selection()));
    await tester.tap(find.byKey(const ValueKey('pick-video')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('clip-format-selector')),
      250,
      scrollable: find.byType(Scrollable).first,
    );

    expect(find.byKey(const ValueKey('clip-preview')), findsOneWidget);
    expect(find.text('9:16'), findsOneWidget);
    expect(find.text('1:1'), findsOneWidget);
    expect(find.text('16:9'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('clip-caption-field')),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const ValueKey('clip-hook-field')), findsOneWidget);
    expect(find.byKey(const ValueKey('clip-caption-field')), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(CreateScreen)),
    );
    await tester.enterText(
      find.byKey(const ValueKey('clip-hook-field')),
      'A better opening',
    );
    await tester.enterText(
      find.byKey(const ValueKey('clip-caption-field')),
      'A reviewed caption',
    );
    expect(container.read(clipEditProvider).hook, 'A better opening');
    expect(container.read(clipEditProvider).caption, 'A reviewed caption');
    expect(container.read(clipEditProvider).aspectRatio, ClipAspectRatio.vertical);
  });
}
