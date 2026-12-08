import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../ads/ads_coordinator.dart';

import '../navigation/app_tab.dart';
import '../theme/app_theme.dart';
import '../video/clip_edit_controller.dart';
import '../video/clip_format.dart';
import '../video/clip_library_service.dart';
import '../video/video_selection_controller.dart';
import '../video/video_source.dart';

class ClipsScreen extends ConsumerWidget {
  const ClipsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clips = ref.watch(clipLibraryProvider);
    final theme = Theme.of(context);
    return SafeArea(
      child: RefreshIndicator(
        onRefresh: () => ref.read(clipLibraryProvider.notifier).refresh(),
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 0),
              sliver: SliverToBoxAdapter(
                child: Row(
                  children: [
                    Container(
                      width: 39,
                      height: 39,
                      decoration: BoxDecoration(
                        color: AppTheme.violet,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: const Icon(
                        Icons.auto_awesome_rounded,
                        color: Colors.white,
                        size: 21,
                      ),
                    ),
                    const SizedBox(width: 11),
                    Text(
                      'clipcraft',
                      style: theme.textTheme.titleLarge?.copyWith(fontSize: 20),
                    ),
                    const Spacer(),
                    const Chip(
                      avatar: Icon(
                        Icons.phone_android_rounded,
                        size: 15,
                        color: AppTheme.violet,
                      ),
                      label: Text('On this device'),
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(22, 30, 22, 12),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'YOUR STUDIO',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: AppTheme.muted,
                        letterSpacing: 1.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text('My Clips', style: theme.textTheme.headlineMedium),
                    const SizedBox(height: 5),
                    Text(
                      'Your videos stay on this device.',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
            ),
            clips.when(
              loading: () => const SliverFillRemaining(
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => SliverFillRemaining(
                child: Center(child: Text('Could not load clips. $e')),
              ),
              data: (items) {
                if (items.isEmpty) {
                  return SliverFillRemaining(
                    hasScrollBody: false,
                    child: _Empty(
                      onCreate: () => ref
                          .read(selectedTabProvider.notifier)
                          .select(AppTab.create),
                    ),
                  );
                }
                final groups = <String, List<ClipRecord>>{};
                for (final c in items) {
                  groups.putIfAbsent(c.folderName, () => []).add(c);
                }
                return SliverPadding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      for (final entry in groups.entries) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(5, 12, 5, 9),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  entry.key,
                                  style: theme.textTheme.titleMedium,
                                ),
                              ),
                              Text(
                                '${entry.value.length} ${entry.value.length == 1 ? 'clip' : 'clips'}',
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        for (final clip in entry.value)
                          _ClipCard(
                            clip: clip,
                            onPreview: () => _preview(context, clip),
                            onRename: () => _rename(context, ref, clip),
                            onDelete: () => _delete(context, ref, clip),
                            onExport: () async {
                              try {
                                await ref
                                    .read(clipLibraryServiceProvider)
                                    .export(clip);
                                await AdsCoordinator.instance
                                    .onExportCompleted();
                                if (context.mounted) {
                                  _message(
                                    context,
                                    'Saved to Movies/Clipcraft',
                                  );
                                }
                              } catch (e) {
                                if (context.mounted) {
                                  _message(
                                    context,
                                    'Could not export this clip: $e',
                                  );
                                }
                              }
                            },
                            onShare: () async {
                              final result = await SharePlus.instance.share(
                                ShareParams(
                                  files: [XFile(clip.path)],
                                  text: clip.title,
                                ),
                              );
                              if (result.status !=
                                  ShareResultStatus.dismissed) {
                                await AdsCoordinator.instance
                                    .onExportCompleted();
                              }
                            },
                            onRecreate: clip.source == null
                                ? null
                                : () async {
                                    await ref
                                        .read(videoSelectionProvider.notifier)
                                        .loadSource(
                                          clip.source!,
                                          startMs: clip.startMs,
                                          endMs: clip.endMs,
                                        );
                                    ref
                                        .read(clipEditProvider.notifier)
                                        .loadSuggestion(
                                          hook: clip.hook,
                                          caption: clip.caption,
                                        );
                                    final formats = ClipAspectRatio.values
                                        .where(
                                          (f) => f.label == clip.aspectRatio,
                                        );
                                    if (formats.isNotEmpty) {
                                      ref
                                          .read(clipEditProvider.notifier)
                                          .setAspectRatio(formats.first);
                                    }
                                    ref
                                        .read(clipEditProvider.notifier)
                                        .setReframeX(clip.reframeX);
                                    ref
                                        .read(selectedTabProvider.notifier)
                                        .select(AppTab.create);
                                  },
                          ),
                      ],
                    ]),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ClipCard extends StatelessWidget {
  const _ClipCard({
    required this.clip,
    required this.onPreview,
    required this.onRename,
    required this.onDelete,
    required this.onExport,
    required this.onShare,
    this.onRecreate,
  });
  final ClipRecord clip;
  final VoidCallback onPreview, onRename, onDelete, onExport, onShare;
  final VoidCallback? onRecreate;
  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.fromLTRB(0, 0, 0, 10),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Row(
            children: [
              InkWell(
                onTap: onPreview,
                borderRadius: BorderRadius.circular(13),
                child: _ClipThumbnail(path: clip.path),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      clip.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '${formatDuration(Duration(milliseconds: clip.durationMs))}  ·  ${formatBytes(clip.sizeBytes)}',
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 11,
                      ),
                    ),
                    Text(
                      clip.aspectRatio,
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 11,
                      ),
                    ),
                    if (clip.createdAtMs > 0)
                      Text(
                        _formatCreatedAt(clip.createdAtMs),
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 10,
                        ),
                      ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                onSelected: (v) {
                  switch (v) {
                    case 'rename':
                      onRename();
                    case 'delete':
                      onDelete();
                    case 'export':
                      onExport();
                    case 'share':
                      onShare();
                    case 'recreate':
                      onRecreate?.call();
                  }
                },
                itemBuilder: (context) => [
                  if (onRecreate != null)
                    const PopupMenuItem(
                      value: 'recreate',
                      child: Text('Recreate from source'),
                    ),
                  const PopupMenuItem(value: 'rename', child: Text('Rename')),
                  const PopupMenuItem(
                    value: 'export',
                    child: Text('Save to Gallery'),
                  ),
                  const PopupMenuItem(value: 'share', child: Text('Share')),
                  const PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ],
          ),
          if (clip.hook.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 9),
                child: Text(
                  clip.hook,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

String _formatCreatedAt(int milliseconds) {
  final date = DateTime.fromMillisecondsSinceEpoch(milliseconds);
  return '${date.day}/${date.month}/${date.year}';
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onCreate});
  final VoidCallback onCreate;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.video_collection_outlined,
            size: 52,
            color: AppTheme.violet,
          ),
          const SizedBox(height: 12),
          const Text(
            'Your clip library is ready',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          const Text(
            'Create your first clips and they’ll show up here.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.muted),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: onCreate,
            icon: const Icon(Icons.add),
            label: const Text('Create clips'),
          ),
        ],
      ),
    ),
  );
}

Future<void> _preview(BuildContext context, ClipRecord clip) async {
  final controller = VideoPlayerController.file(File(clip.path));
  try {
    await controller.initialize();
    if (!context.mounted) {
      await controller.dispose();
      return;
    }
    await controller.play();
    if (!context.mounted) {
      await controller.dispose();
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: AspectRatio(
          aspectRatio: controller.value.aspectRatio,
          child: Stack(
            alignment: Alignment.center,
            children: [
              VideoPlayer(controller),
              ValueListenableBuilder<VideoPlayerValue>(
                valueListenable: controller,
                builder: (context, value, _) => IconButton.filled(
                  onPressed: () =>
                      value.isPlaying ? controller.pause() : controller.play(),
                  icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  } catch (e) {
    if (context.mounted) _message(context, 'Could not preview this clip.');
  } finally {
    await controller.dispose();
  }
}

Future<void> _rename(
  BuildContext context,
  WidgetRef ref,
  ClipRecord clip,
) async {
  final c = TextEditingController(text: clip.title);
  final name = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Rename clip'),
      content: TextField(
        controller: c,
        decoration: const InputDecoration(labelText: 'Clip name'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, c.text.trim()),
          child: const Text('Save'),
        ),
      ],
    ),
  );
  if (name == null || name.isEmpty) return;
  try {
    await ref.read(clipLibraryProvider.notifier).rename(clip, name);
  } catch (e) {
    if (context.mounted) _message(context, 'Could not rename clip: $e');
  }
}

Future<void> _delete(
  BuildContext context,
  WidgetRef ref,
  ClipRecord clip,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Delete this clip?'),
      content: const Text(
        'This removes the saved clip from Clipcraft. Your original video stays untouched.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  await ref.read(clipLibraryProvider.notifier).delete(clip);
}

void _message(BuildContext context, String s) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

class _ClipThumbnail extends StatefulWidget {
  const _ClipThumbnail({required this.path});
  final String path;
  @override
  State<_ClipThumbnail> createState() => _ClipThumbnailState();
}

class _ClipThumbnailState extends State<_ClipThumbnail> {
  late final VideoPlayerController _controller = VideoPlayerController.file(
    File(widget.path),
  );
  @override
  void initState() {
    super.initState();
    _controller
        .initialize()
        .then((_) {
          if (mounted) setState(() {});
        })
        .catchError((_) {});
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(13),
    child: SizedBox(
      width: 74,
      height: 74,
      child: _controller.value.isInitialized
          ? Stack(
              fit: StackFit.expand,
              children: [
                FittedBox(
                  fit: BoxFit.cover,
                  clipBehavior: Clip.hardEdge,
                  child: SizedBox(
                    width: _controller.value.size.width,
                    height: _controller.value.size.height,
                    child: VideoPlayer(_controller),
                  ),
                ),
                const Center(
                  child: Icon(
                    Icons.play_circle_fill_rounded,
                    color: Colors.white,
                    size: 34,
                  ),
                ),
              ],
            )
          : const ColoredBox(
              color: Color(0xFFECE9FA),
              child: Icon(
                Icons.movie_outlined,
                color: AppTheme.violet,
                size: 30,
              ),
            ),
    ),
  );
}
