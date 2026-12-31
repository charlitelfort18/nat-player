import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/jellyfin_models.dart';
import '../providers/session_provider.dart';

class OfflineDownloadItem {
  const OfflineDownloadItem({
    required this.itemId,
    required this.title,
    required this.subtitle,
    required this.localVideoPath,
    this.localSubtitlePaths = const [],
    this.posterUrl,
    this.fileSizeBytes = 0,
    required this.downloadedAt,
  });

  final String itemId;
  final String title;
  final String subtitle;
  final String localVideoPath;
  final List<String> localSubtitlePaths;
  final String? posterUrl;
  final int fileSizeBytes;
  final DateTime downloadedAt;

  String get formattedSize {
    final mb = fileSizeBytes / (1024 * 1024);
    if (mb >= 1024) return '${(mb / 1024).toStringAsFixed(2)} GB';
    return '${mb.toStringAsFixed(0)} MB';
  }

  Map<String, dynamic> toJson() => {
        'itemId': itemId,
        'title': title,
        'subtitle': subtitle,
        'localVideoPath': localVideoPath,
        'localSubtitlePaths': localSubtitlePaths,
        'posterUrl': posterUrl,
        'fileSizeBytes': fileSizeBytes,
        'downloadedAt': downloadedAt.toIso8601String(),
      };

  factory OfflineDownloadItem.fromJson(Map<String, dynamic> json) {
    return OfflineDownloadItem(
      itemId: json['itemId'] as String? ?? '',
      title: json['title'] as String? ?? 'Downloaded Video',
      subtitle: json['subtitle'] as String? ?? '',
      localVideoPath: json['localVideoPath'] as String? ?? '',
      localSubtitlePaths: (json['localSubtitlePaths'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .toList(),
      posterUrl: json['posterUrl'] as String?,
      fileSizeBytes: (json['fileSizeBytes'] as num?)?.toInt() ?? 0,
      downloadedAt:
          DateTime.tryParse(json['downloadedAt'] as String? ?? '') ??
              DateTime.now(),
    );
  }
}

class DownloadsState {
  const DownloadsState({
    this.items = const [],
    this.activeProgress = const {},
  });

  final List<OfflineDownloadItem> items;
  final Map<String, double> activeProgress; // itemId -> 0..1

  bool isDownloaded(String itemId) => items.any((e) => e.itemId == itemId);
  bool isDownloading(String itemId) => activeProgress.containsKey(itemId);
  double? progressFor(String itemId) => activeProgress[itemId];

  OfflineDownloadItem? findById(String itemId) {
    for (final item in items) {
      if (item.itemId == itemId) return item;
    }
    return null;
  }
}

class DownloadsNotifier extends Notifier<DownloadsState> {
  static const _prefsKey = 'nat_player_offline_downloads_v1';
  final _dio = Dio();

  @override
  DownloadsState build() {
    _loadSaved();
    return const DownloadsState();
  }

  Future<void> _loadSaved() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final list = (jsonDecode(raw) as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(OfflineDownloadItem.fromJson)
          .where((item) => File(item.localVideoPath).existsSync())
          .toList();
      state = DownloadsState(
        items: list,
        activeProgress: state.activeProgress,
      );
    } catch (_) {}
  }

  Future<void> _persist(List<OfflineDownloadItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefsKey,
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> downloadItem(JellyfinItem item) async {
    final api = ref.read(jellyfinApiProvider);
    if (api == null) throw Exception('Not connected');
    if (state.isDownloading(item.id)) return;

    state = DownloadsState(
      items: state.items,
      activeProgress: {...state.activeProgress, item.id: 0.01},
    );

    try {
      final playbackInfo = await api.getPlaybackInfo(item.id);
      if (playbackInfo.mediaSources.isEmpty) {
        throw Exception('No downloadable media source found.');
      }
      final source = playbackInfo.mediaSources.first;
      final url = api.buildStreamUrl(
        itemId: item.id,
        source: source,
        preferDirectPlay: true,
      );

      final docsDir = await getApplicationDocumentsDirectory();
      final dlDir = Directory('${docsDir.path}/nat_downloads/${item.id}');
      if (!await dlDir.exists()) {
        await dlDir.create(recursive: true);
      }

      final ext = (source.container?.split(',').first ?? 'mkv').trim();
      final videoPath = '${dlDir.path}/video.$ext';

      await _dio.download(
        url,
        videoPath,
        onReceiveProgress: (received, total) {
          if (total > 0) {
            final pct = (received / total).clamp(0.01, 0.99);
            state = DownloadsState(
              items: state.items,
              activeProgress: {...state.activeProgress, item.id: pct},
            );
          }
        },
      );

      // Download external subtitles (best-effort) so offline Korean/foreign films keep subs
      final localSubs = <String>[];
      for (final sub in source.subtitleStreams.where((s) => s.isExternal).take(4)) {
        try {
          final subUrl = api.externalSubtitleUrl(
            itemId: item.id,
            mediaSourceId: source.id,
            streamIndex: sub.index,
            format: 'vtt',
          );
          final lang = (sub.language ?? 'sub').replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
          final subPath = '${dlDir.path}/${lang}_${sub.index}.vtt';
          await _dio.download(subUrl, subPath);
          localSubs.add(subPath);
        } catch (_) {}
      }

      final fileLen = await File(videoPath).length();
      final record = OfflineDownloadItem(
        itemId: item.id,
        title: item.isEpisode ? (item.seriesName ?? item.name) : item.name,
        subtitle: item.isEpisode
            ? '${item.episodeCode ?? ''} · ${item.name}'
            : item.displaySubtitle,
        localVideoPath: videoPath,
        localSubtitlePaths: localSubs,
        posterUrl: api.primaryImageUrl(item.id, tag: item.primaryImageTag),
        fileSizeBytes: fileLen,
        downloadedAt: DateTime.now(),
      );

      final updatedItems = [
        record,
        ...state.items.where((e) => e.itemId != item.id),
      ];
      final nextProgress = Map<String, double>.from(state.activeProgress)
        ..remove(item.id);
      state = DownloadsState(items: updatedItems, activeProgress: nextProgress);
      await _persist(updatedItems);
    } catch (e) {
      final nextProgress = Map<String, double>.from(state.activeProgress)
        ..remove(item.id);
      state = DownloadsState(items: state.items, activeProgress: nextProgress);
      rethrow;
    }
  }

  Future<void> deleteDownload(String itemId) async {
    final target = state.findById(itemId);
    if (target != null) {
      try {
        final parentDir = File(target.localVideoPath).parent;
        if (await parentDir.exists()) {
          await parentDir.delete(recursive: true);
        }
      } catch (_) {}
    }
    final updated = state.items.where((e) => e.itemId != itemId).toList();
    state = DownloadsState(items: updated, activeProgress: state.activeProgress);
    await _persist(updated);
  }
}

final downloadsProvider =
    NotifierProvider<DownloadsNotifier, DownloadsState>(DownloadsNotifier.new);
