import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/server_config.dart';
import '../providers/session_provider.dart';

class ArrQueueItem {
  const ArrQueueItem({
    required this.id,
    required this.queueIds,
    required this.title,
    required this.source,
    required this.status,
    required this.sizeBytes,
    required this.sizeLeftBytes,
    this.timeLeft,
  });

  final int id;
  final List<int> queueIds;
  final String title;
  final String source; // 'Sonarr' or 'Radarr'
  final String status;
  final double sizeBytes;
  final double sizeLeftBytes;
  final String? timeLeft;

  double get progressFraction {
    if (sizeBytes <= 0) return 0;
    return ((sizeBytes - sizeLeftBytes) / sizeBytes).clamp(0.0, 1.0);
  }

  int get progressPercent => (progressFraction * 100).round();

  String get friendlyStatus {
    final pct = progressPercent;
    if (timeLeft != null && timeLeft!.isNotEmpty && timeLeft != '00:00:00') {
      return 'Getting it · $pct% · $timeLeft left';
    }
    if (pct >= 100) return 'Finishing up...';
    return 'Getting it · $pct%';
  }
}

class ArrDiskSpace {
  const ArrDiskSpace({
    required this.path,
    required this.freeBytes,
    required this.totalBytes,
  });

  final String path;
  final int freeBytes;
  final int totalBytes;

  int get usedBytes => (totalBytes - freeBytes).clamp(0, totalBytes);

  double get usedFraction =>
      totalBytes > 0 ? (usedBytes / totalBytes).clamp(0.0, 1.0) : 0.0;

  double get freeGb => freeBytes / (1024 * 1024 * 1024);
  double get totalGb => totalBytes / (1024 * 1024 * 1024);
  double get usedGb => usedBytes / (1024 * 1024 * 1024);

  String get summary =>
      '${usedGb.toStringAsFixed(0)} GB used / ${totalGb.toStringAsFixed(0)} GB (${freeGb.toStringAsFixed(0)} GB free)';
}

/// Optional Sonarr & Radarr v3 REST API client for live download progress,
/// 500GB Bytesized storage monitoring, and Admin-only space cleanup.
class ArrApi {
  ArrApi({
    required this.sonarrUrl,
    required this.sonarrApiKey,
    required this.radarrUrl,
    required this.radarrApiKey,
    Dio? dio,
  }) : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 15),
              ),
            );

  factory ArrApi.fromConfig(ServerConfig config) {
    return ArrApi(
      sonarrUrl: config.normalizedSonarrUrl,
      sonarrApiKey: config.sonarrApiKey,
      radarrUrl: config.normalizedRadarrUrl,
      radarrApiKey: config.radarrApiKey,
    );
  }

  final String sonarrUrl;
  final String sonarrApiKey;
  final String radarrUrl;
  final String radarrApiKey;
  final Dio _dio;

  bool get hasSonarr => sonarrUrl.isNotEmpty && sonarrApiKey.isNotEmpty;
  bool get hasRadarr => radarrUrl.isNotEmpty && radarrApiKey.isNotEmpty;

  Future<List<ArrQueueItem>> getCombinedQueue() async {
    final results = await Future.wait([
      if (hasSonarr) _fetchQueue(sonarrUrl, sonarrApiKey, 'Sonarr'),
      if (hasRadarr) _fetchQueue(radarrUrl, radarrApiKey, 'Radarr'),
    ]);
    return results.expand((e) => e).toList();
  }

  Future<List<ArrQueueItem>> _fetchQueue(
    String baseUrl,
    String apiKey,
    String source,
  ) async {
    try {
      final resp = await _dio.get<Map<String, dynamic>>(
        '$baseUrl/api/v3/queue',
        queryParameters: {
          'pageSize': 50,
          if (source == 'Sonarr') 'includeSeries': true,
          if (source == 'Sonarr') 'includeEpisode': true,
          if (source == 'Radarr') 'includeMovie': true,
        },
        options: Options(headers: {'X-Api-Key': apiKey}),
      );
      final records = resp.data?['records'] as List<dynamic>? ?? const [];

      // Group season-pack records sharing the same downloadId (or raw title)
      // so a 23-episode season pack renders as 1 clean card, not 23 duplicates.
      final grouped = <String, List<Map<String, dynamic>>>{};
      for (final r in records.whereType<Map<String, dynamic>>()) {
        final rawTitle = (r['title'] as String? ?? 'Downloading...').trim();
        final downloadId = (r['downloadId'] as String? ?? '').trim();
        final key = downloadId.isNotEmpty ? '$source:$downloadId' : '$source:$rawTitle';
        grouped.putIfAbsent(key, () => []).add(r);
      }

      return grouped.values.map((group) {
        final first = group.first;
        final cleanTitle = _cleanQueueTitle(first, group.length, source);
        final ids = group
            .map((r) => (r['id'] as num?)?.toInt() ?? 0)
            .where((id) => id > 0)
            .toList();
        return ArrQueueItem(
          id: (first['id'] as num?)?.toInt() ?? 0,
          queueIds: ids,
          title: cleanTitle,
          source: source,
          status: first['status'] as String? ?? 'downloading',
          sizeBytes: (first['size'] as num?)?.toDouble() ?? 0,
          sizeLeftBytes: (first['sizeleft'] as num?)?.toDouble() ?? 0,
          timeLeft: first['timeleft'] as String?,
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }

  /// Cancels an active Sonarr or Radarr download and removes it from the download client.
  Future<void> cancelQueueItem(ArrQueueItem item) async {
    final isSonarr = item.source == 'Sonarr';
    final url = isSonarr ? sonarrUrl : radarrUrl;
    final apiKey = isSonarr ? sonarrApiKey : radarrApiKey;
    if (url.isEmpty || apiKey.isEmpty) {
      throw Exception('${item.source} is not configured.');
    }
    final ids = item.queueIds.isNotEmpty ? item.queueIds : [item.id];
    if (ids.length > 1) {
      await _dio.delete<void>(
        '$url/api/v3/queue/bulk',
        queryParameters: {
          'removeFromClient': true,
          'blocklist': false,
        },
        data: {'ids': ids},
        options: Options(headers: {'X-Api-Key': apiKey}),
      );
    } else if (ids.isNotEmpty) {
      await _dio.delete<void>(
        '$url/api/v3/queue/${ids.first}',
        queryParameters: {
          'removeFromClient': true,
          'blocklist': false,
        },
        options: Options(headers: {'X-Api-Key': apiKey}),
      );
    }
  }

  String _cleanQueueTitle(
    Map<String, dynamic> record,
    int episodeCount,
    String source,
  ) {
    if (source == 'Sonarr') {
      final series = record['series'] as Map<String, dynamic>?;
      final ep = record['episode'] as Map<String, dynamic>?;
      final seriesTitle = (series?['title'] as String? ?? '').trim();
      final seasonNum = (ep?['seasonNumber'] as num?)?.toInt();
      final epNum = (ep?['episodeNumber'] as num?)?.toInt();

      if (seriesTitle.isNotEmpty) {
        if (episodeCount > 1 && seasonNum != null) {
          return '$seriesTitle · Season $seasonNum ($episodeCount episodes)';
        }
        if (seasonNum != null && epNum != null) {
          final code =
              'S${seasonNum.toString().padLeft(2, '0')}E${epNum.toString().padLeft(2, '0')}';
          return '$seriesTitle · $code';
        }
        return seriesTitle;
      }
    } else if (source == 'Radarr') {
      final movie = record['movie'] as Map<String, dynamic>?;
      final movieTitle = (movie?['title'] as String? ?? '').trim();
      final year = (movie?['year'] as num?)?.toInt();
      if (movieTitle.isNotEmpty) {
        return year != null ? '$movieTitle ($year)' : movieTitle;
      }
    }

    // Fallback: clean dots/underscores and strip release tags from raw filename
    final raw = (record['title'] as String? ?? 'Downloading...').trim();
    final cleaned = raw
        .replaceAll(RegExp(r'[._]+'), ' ')
        .replaceAll(
          RegExp(
            r'\b(1080p|2160p|720p|4K|WEB-?DL|WEBRip|BluRay|HDR|DV|x264|x265|HEVC|H\.?264|H\.?265|DDP?\d\.?\d|AAC|Atmos).*$',
            caseSensitive: false,
          ),
          '',
        )
        .trim();
    final base = cleaned.isNotEmpty ? cleaned : raw;
    return episodeCount > 1 ? '$base ($episodeCount episodes)' : base;
  }

  /// Fetches primary disk space (great for keeping track of a 500GB Bytesized box).
  Future<ArrDiskSpace?> getDiskSpace() async {
    final url = hasRadarr ? radarrUrl : (hasSonarr ? sonarrUrl : '');
    final key = hasRadarr ? radarrApiKey : (hasSonarr ? sonarrApiKey : '');
    if (url.isEmpty || key.isEmpty) return null;

    try {
      final resp = await _dio.get<List<dynamic>>(
        '$url/api/v3/diskspace',
        options: Options(headers: {'X-Api-Key': key}),
      );
      final disks = (resp.data ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(
            (d) => ArrDiskSpace(
              path: d['path'] as String? ?? '/',
              freeBytes: (d['freeSpace'] as num?)?.toInt() ?? 0,
              totalBytes: (d['totalSpace'] as num?)?.toInt() ?? 0,
            ),
          )
          .where((d) => d.totalBytes > 0)
          .toList();
      if (disks.isEmpty) return null;
      disks.sort((a, b) => b.totalBytes.compareTo(a.totalBytes));
      return disks.first;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> _findSonarrSeries({
    int? tmdbId,
    String? title,
  }) async {
    if (!hasSonarr) return null;
    final resp = await _dio.get<List<dynamic>>(
      '$sonarrUrl/api/v3/series',
      options: Options(headers: {'X-Api-Key': sonarrApiKey}),
    );
    final list = (resp.data ?? const []).whereType<Map<String, dynamic>>().toList();
    if (tmdbId != null) {
      for (final s in list) {
        if ((s['tmdbId'] as num?)?.toInt() == tmdbId) return s;
      }
    }
    if (title != null && title.trim().isNotEmpty) {
      final lower = title.trim().toLowerCase();
      for (final s in list) {
        if ((s['title'] as String? ?? '').trim().toLowerCase() == lower) {
          return s;
        }
      }
    }
    return null;
  }

  /// Admin-only: deletes movie files and removes/unmonitors from Radarr to free space.
  Future<bool> deleteAndUnmonitorMovieByTmdb(
    int tmdbId, {
    String? title,
  }) async {
    if (!hasRadarr) return false;
    final resp = await _dio.get<List<dynamic>>(
      '$radarrUrl/api/v3/movie',
      queryParameters: {'tmdbId': tmdbId},
      options: Options(headers: {'X-Api-Key': radarrApiKey}),
    );
    var matches =
        (resp.data ?? const []).whereType<Map<String, dynamic>>().toList();
    if (matches.isEmpty && title != null && title.trim().isNotEmpty) {
      final allResp = await _dio.get<List<dynamic>>(
        '$radarrUrl/api/v3/movie',
        options: Options(headers: {'X-Api-Key': radarrApiKey}),
      );
      final lower = title.trim().toLowerCase();
      matches = (allResp.data ?? const [])
          .whereType<Map<String, dynamic>>()
          .where((m) => (m['title'] as String? ?? '').trim().toLowerCase() == lower)
          .toList();
    }
    if (matches.isEmpty) return false;
    final radarrId = (matches.first['id'] as num?)?.toInt();
    if (radarrId == null) return false;

    await _dio.delete<void>(
      '$radarrUrl/api/v3/movie/$radarrId',
      queryParameters: {'deleteFiles': true, 'addImportExclusion': false},
      options: Options(headers: {'X-Api-Key': radarrApiKey}),
    );
    return true;
  }

  /// Admin-only: deletes a single season's episode files and unmonitors ONLY that season,
  /// while keeping the series monitored (`monitorNewItems: "all"`) so future seasons
  /// (e.g. Silo next year) still auto-download!
  Future<int> deleteSeasonKeepShowMonitored({
    int? tmdbId,
    String? title,
    required int seasonNumber,
  }) async {
    final series = await _findSonarrSeries(tmdbId: tmdbId, title: title);
    final sonarrId = (series?['id'] as num?)?.toInt();
    if (series == null || sonarrId == null) return -1;

    final filesResp = await _dio.get<List<dynamic>>(
      '$sonarrUrl/api/v3/episodefile',
      queryParameters: {'seriesId': sonarrId},
      options: Options(headers: {'X-Api-Key': sonarrApiKey}),
    );
    final files = (filesResp.data ?? const [])
        .whereType<Map<String, dynamic>>()
        .where((f) => (f['seasonNumber'] as num?)?.toInt() == seasonNumber)
        .toList();

    var deletedCount = 0;
    for (final file in files) {
      final fileId = (file['id'] as num?)?.toInt();
      if (fileId != null) {
        await _dio.delete<void>(
          '$sonarrUrl/api/v3/episodefile/$fileId',
          options: Options(headers: {'X-Api-Key': sonarrApiKey}),
        );
        deletedCount++;
      }
    }

    // Unmonitor only this watched season, keep series monitored for future seasons
    final updated = Map<String, dynamic>.from(series);
    updated['monitored'] = true;
    updated['monitorNewItems'] = 'all';
    final seasons = (updated['seasons'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map((s) {
      final copy = Map<String, dynamic>.from(s);
      if ((copy['seasonNumber'] as num?)?.toInt() == seasonNumber) {
        copy['monitored'] = false;
      }
      return copy;
    }).toList();
    updated['seasons'] = seasons;

    await _dio.put<void>(
      '$sonarrUrl/api/v3/series/$sonarrId',
      data: updated,
      options: Options(headers: {'X-Api-Key': sonarrApiKey}),
    );
    return deletedCount;
  }

  /// Admin-only: deletes ALL currently downloaded episodes of a series and unmonitors
  /// existing seasons, while keeping the series monitored for future seasons!
  Future<int> deleteAllEpisodesKeepShowMonitored({
    int? tmdbId,
    String? title,
  }) async {
    final series = await _findSonarrSeries(tmdbId: tmdbId, title: title);
    final sonarrId = (series?['id'] as num?)?.toInt();
    if (series == null || sonarrId == null) return -1;

    final filesResp = await _dio.get<List<dynamic>>(
      '$sonarrUrl/api/v3/episodefile',
      queryParameters: {'seriesId': sonarrId},
      options: Options(headers: {'X-Api-Key': sonarrApiKey}),
    );
    final files =
        (filesResp.data ?? const []).whereType<Map<String, dynamic>>().toList();

    var deletedCount = 0;
    for (final file in files) {
      final fileId = (file['id'] as num?)?.toInt();
      if (fileId != null) {
        await _dio.delete<void>(
          '$sonarrUrl/api/v3/episodefile/$fileId',
          options: Options(headers: {'X-Api-Key': sonarrApiKey}),
        );
        deletedCount++;
      }
    }

    final updated = Map<String, dynamic>.from(series);
    updated['monitored'] = true;
    updated['monitorNewItems'] = 'all';
    final seasons = (updated['seasons'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map((s) {
      final copy = Map<String, dynamic>.from(s);
      copy['monitored'] = false;
      return copy;
    }).toList();
    updated['seasons'] = seasons;

    await _dio.put<void>(
      '$sonarrUrl/api/v3/series/$sonarrId',
      data: updated,
      options: Options(headers: {'X-Api-Key': sonarrApiKey}),
    );
    return deletedCount;
  }

  /// Admin-only: deletes whole series files and removes from Sonarr completely.
  Future<bool> deleteAndUnmonitorSeriesByTmdb(
    int tmdbId, {
    String? title,
  }) async {
    final series = await _findSonarrSeries(tmdbId: tmdbId, title: title);
    final sonarrId = (series?['id'] as num?)?.toInt();
    if (sonarrId == null) return false;

    await _dio.delete<void>(
      '$sonarrUrl/api/v3/series/$sonarrId',
      queryParameters: {'deleteFiles': true},
      options: Options(headers: {'X-Api-Key': sonarrApiKey}),
    );
    return true;
  }
}

final arrApiProvider = Provider<ArrApi?>((ref) {
  final config = ref.watch(sessionProvider).asData?.value;
  if (config == null || !config.hasArrConfigured) return null;
  return ArrApi.fromConfig(config);
});

final arrQueueProvider = FutureProvider<List<ArrQueueItem>>((ref) async {
  final api = ref.watch(arrApiProvider);
  if (api == null) return const [];
  return api.getCombinedQueue();
});

final arrDiskSpaceProvider = FutureProvider<ArrDiskSpace?>((ref) async {
  final api = ref.watch(arrApiProvider);
  if (api == null) return null;
  return api.getDiskSpace();
});
