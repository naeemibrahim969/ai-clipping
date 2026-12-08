import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'video_source.dart';

class ClipRecord {
  const ClipRecord({
    required this.path,
    required this.folderName,
    required this.fileName,
    required this.sizeBytes,
    required this.durationMs,
    required this.createdAtMs,
    required this.source,
    this.startMs = 0,
    this.endMs = 0,
    this.hook = '',
    this.caption = '',
    this.aspectRatio = '16:9',
    this.reframeX = 0,
  });
  final String path, folderName, fileName;
  final int sizeBytes, durationMs, createdAtMs;
  final VideoSource? source;
  final int startMs, endMs;
  final String hook, caption, aspectRatio;
  final double reframeX;
  String get title {
    if (hook.isNotEmpty) return hook;
    final clean = fileName.replaceFirst(
      RegExp(r'\.mp4$', caseSensitive: false),
      '',
    );
    if (!clean.startsWith('clip_')) return clean;
    final date = DateTime.fromMillisecondsSinceEpoch(createdAtMs);
    return 'Clip ${date.day}/${date.month} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }

  factory ClipRecord.fromMap(Map<Object?, Object?> m) => ClipRecord(
    path: m['path'] as String? ?? '',
    folderName: m['folderName'] as String? ?? 'Clips',
    fileName: m['fileName'] as String? ?? 'clip.mp4',
    sizeBytes: (m['sizeBytes'] as num?)?.toInt() ?? 0,
    durationMs: (m['durationMs'] as num?)?.toInt() ?? 0,
    createdAtMs: (m['createdAtMs'] as num?)?.toInt() ?? 0,
    source: m['source'] is Map
        ? VideoSource.fromMap(Map<Object?, Object?>.from(m['source'] as Map))
        : null,
    startMs: (m['startMs'] as num?)?.toInt() ?? 0,
    endMs: (m['endMs'] as num?)?.toInt() ?? 0,
    hook: m['hook'] as String? ?? '',
    caption: m['caption'] as String? ?? '',
    aspectRatio: m['aspectRatio'] as String? ?? '16:9',
    reframeX: (m['reframeX'] as num?)?.toDouble() ?? 0,
  );
}

abstract interface class ClipLibraryService {
  Future<List<ClipRecord>> list();
  Future<int> storageBytes();
  Future<void> rename(ClipRecord clip, String name);
  Future<void> delete(ClipRecord clip);
  Future<void> clear();
  Future<String> export(ClipRecord clip);
  Future<void> cleanTemporaryFiles();
}

class AndroidClipLibraryService implements ClipLibraryService {
  static const _channel = MethodChannel('clipcraft/video_import');
  @override
  Future<List<ClipRecord>> list() async =>
      (await _channel.invokeListMethod<Object?>('listClips') ?? [])
          .whereType<Map>()
          .map((e) => ClipRecord.fromMap(Map<Object?, Object?>.from(e)))
          .toList();
  @override
  Future<int> storageBytes() async =>
      await _channel.invokeMethod<int>('getClipStorageBytes') ?? 0;
  @override
  Future<void> rename(ClipRecord c, String name) =>
      _channel.invokeMethod<void>('renameClip', {'path': c.path, 'name': name});
  @override
  Future<void> delete(ClipRecord c) =>
      _channel.invokeMethod<void>('deleteClip', {'path': c.path});
  @override
  Future<void> clear() => _channel.invokeMethod<void>('clearClips');
  @override
  Future<String> export(ClipRecord c) async =>
      await _channel.invokeMethod<String>('exportToGallery', {
        'path': c.path,
      }) ??
      '';
  @override
  Future<void> cleanTemporaryFiles() =>
      _channel.invokeMethod<void>('cleanTemporaryFiles');
}

final clipLibraryServiceProvider = Provider<ClipLibraryService>(
  (ref) => AndroidClipLibraryService(),
);
final clipLibraryProvider =
    AsyncNotifierProvider<ClipLibraryController, List<ClipRecord>>(
      ClipLibraryController.new,
    );

class ClipLibraryController extends AsyncNotifier<List<ClipRecord>> {
  @override
  Future<List<ClipRecord>> build() =>
      ref.read(clipLibraryServiceProvider).list();
  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(clipLibraryServiceProvider).list(),
    );
  }

  Future<void> rename(ClipRecord clip, String name) async {
    await ref.read(clipLibraryServiceProvider).rename(clip, name);
    await refresh();
  }

  Future<void> delete(ClipRecord clip) async {
    await ref.read(clipLibraryServiceProvider).delete(clip);
    await refresh();
  }

  Future<void> clear() async {
    await ref.read(clipLibraryServiceProvider).clear();
    await refresh();
  }
}
