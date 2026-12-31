import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/server_config.dart';
import '../providers/session_provider.dart';

class ArrQueueItem {
  const ArrQueueItem({
    required this.id,
    required this.title,
    required this.source,
    required this.status,
    required this.sizeBytes,
    required this.sizeLeftBytes,
    this.timeLeft,
  });

  final int id;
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
        queryParameters: {'pageSize': 25},
        options: Options(headers: {'X-Api-Key': apiKey}),
      );
      final records = resp.data?['records'] as List<dynamic>? ?? const [];
      return records.whereType<Map<String, dynamic>>().map((r) {
        return ArrQueueItem(
          id: (r['id'] as num?)?.toInt() ?? 0,
          title: r['title'] as String? ?? 'Downloading...',
          source: source,
          status: r['status'] as String? ?? 'downloading',
          sizeBytes: (r['size'] as num?)?.toDouble() ?? 0,
          sizeLeftBytes: (r['sizeleft'] as num?)?.toDouble() ?? 0,
          timeLeft: r['timeleft'] as String?,
        );
      }).toList();
    } catch (_) {
      return const [];
    }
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

  /// Admin-only: deletes movie files and removes/unmonitors from Radarr to free space.
  Future<bool> deleteAndUnmonitorMovieByTmdb(int tmdbId) async {
    if (!hasRadarr) return false;
    final resp = await _dio.get<List<dynamic>>(
      '$radarrUrl/api/v3/movie',
      queryParameters: {'tmdbId': tmdbId},
      options: Options(headers: {'X-Api-Key': radarrApiKey}),
    );
    final matches = (resp.data ?? const []).whereType<Map<String, dynamic>>();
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

  /// Admin-only: deletes series files and removes from Sonarr by title/tmdbId.
  Future<bool> deleteAndUnmonitorSeriesByTmdb(int tmdbId) async {
    if (!hasSonarr) return false;
    final resp = await _dio.get<List<dynamic>>(
      '$sonarrUrl/api/v3/series',
      options: Options(headers: {'X-Api-Key': sonarrApiKey}),
    );
    final list = (resp.data ?? const []).whereType<Map<String, dynamic>>();
    Map<String, dynamic>? match;
    for (final s in list) {
      if ((s['tmdbId'] as num?)?.toInt() == tmdbId) {
        match = s;
        break;
      }
    }
    final sonarrId = (match?['id'] as num?)?.toInt();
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
