import 'dart:io';

import 'package:dio/dio.dart';

import '../models/jellyfin_models.dart';
import '../models/server_config.dart';
import 'device_capabilities.dart';

class JellyfinAuthResult {
  const JellyfinAuthResult({
    required this.accessToken,
    required this.userId,
    required this.username,
    required this.serverName,
  });

  final String accessToken;
  final String userId;
  final String username;
  final String serverName;
}

class JellyfinApi {
  JellyfinApi({
    required String baseUrl,
    required this._deviceId,
    this._accessToken,
    this._userId,
    Dio? dio,
  })  : _baseUrl = _normalizeUrl(baseUrl),
        _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 20),
              ),
            );

  factory JellyfinApi.fromConfig(ServerConfig config) {
    return JellyfinApi(
      baseUrl: config.normalizedJellyfinUrl,
      deviceId: config.deviceId,
      accessToken: config.jellyfinAccessToken,
      userId: config.jellyfinUserId,
    );
  }

  final String _baseUrl;
  final String _deviceId;
  final String? _accessToken;
  final String? _userId;
  final Dio _dio;

  static const _clientName = 'NAT Player';
  static const _clientVersion = '1.0.0';

  static String _normalizeUrl(String url) {
    final trimmed = url.trim();
    return trimmed.endsWith('/') ? trimmed.substring(0, trimmed.length - 1) : trimmed;
  }

  String get _deviceName {
    if (Platform.isIOS) return 'iOS';
    if (Platform.isAndroid) return 'Fire TV / Android';
    return Platform.operatingSystem;
  }

  Map<String, String> get _headers {
    final authParts = [
      'Client="$_clientName"',
      'Device="$_deviceName"',
      'DeviceId="$_deviceId"',
      'Version="$_clientVersion"',
      if (_accessToken != null && _accessToken.isNotEmpty)
        'Token="$_accessToken"',
    ];
    return {
      'Authorization': 'MediaBrowser ${authParts.join(', ')}',
      'Accept': 'application/json',
    };
  }

  String get baseUrl => _baseUrl;

  Future<String> getServerName() async {
    try {
      final resp = await _dio.get<Map<String, dynamic>>(
        '$_baseUrl/System/Info/Public',
        options: Options(headers: _headers),
      );
      return resp.data?['ServerName'] as String? ?? 'Jellyfin';
    } catch (_) {
      return 'Jellyfin';
    }
  }

  Future<JellyfinAuthResult> authenticateByName({
    required String username,
    required String password,
  }) async {
    final resp = await _dio.post<Map<String, dynamic>>(
      '$_baseUrl/Users/AuthenticateByName',
      data: {'Username': username, 'Pw': password},
      options: Options(headers: _headers),
    );
    final data = resp.data ?? const <String, dynamic>{};
    final user = data['User'] as Map<String, dynamic>? ?? const {};
    final token = data['AccessToken'] as String? ?? '';
    final uid = user['Id'] as String? ?? '';
    if (token.isEmpty || uid.isEmpty) {
      throw Exception('Invalid authentication response from Jellyfin server.');
    }
    final serverName = await getServerName();
    return JellyfinAuthResult(
      accessToken: token,
      userId: uid,
      username: user['Name'] as String? ?? username,
      serverName: serverName,
    );
  }

  Future<QuickConnectState> initiateQuickConnect() async {
    final resp = await _dio.post<Map<String, dynamic>>(
      '$_baseUrl/QuickConnect/Initiate',
      options: Options(headers: _headers),
    );
    return QuickConnectState.fromJson(resp.data ?? const {});
  }

  Future<QuickConnectState> checkQuickConnect(String secret) async {
    final resp = await _dio.get<Map<String, dynamic>>(
      '$_baseUrl/QuickConnect/Connect',
      queryParameters: {'secret': secret},
      options: Options(headers: _headers),
    );
    return QuickConnectState.fromJson(resp.data ?? const {});
  }

  Future<JellyfinAuthResult> authenticateWithQuickConnect(String secret) async {
    final resp = await _dio.post<Map<String, dynamic>>(
      '$_baseUrl/Users/AuthenticateWithQuickConnect',
      data: {'Secret': secret},
      options: Options(headers: _headers),
    );
    final data = resp.data ?? const <String, dynamic>{};
    final user = data['User'] as Map<String, dynamic>? ?? const {};
    final serverName = await getServerName();
    return JellyfinAuthResult(
      accessToken: data['AccessToken'] as String? ?? '',
      userId: user['Id'] as String? ?? '',
      username: user['Name'] as String? ?? 'User',
      serverName: serverName,
    );
  }

  Future<List<JellyfinLibraryView>> getLibraries() async {
    final resp = await _dio.get<Map<String, dynamic>>(
      '$_baseUrl/Users/$_userId/Views',
      options: Options(headers: _headers),
    );
    final items = resp.data?['Items'] as List<dynamic>? ?? const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(JellyfinLibraryView.fromJson)
        .toList();
  }

  Future<List<JellyfinItem>> getResumeItems({int limit = 20}) async {
    final resp = await _dio.get<Map<String, dynamic>>(
      '$_baseUrl/Users/$_userId/Items/Resume',
      queryParameters: {
        'Limit': limit,
        'Recursive': true,
        'Fields': 'PrimaryImageAspectRatio,Overview,MediaSources,ProviderIds,Genres',
        'ImageTypeLimit': 1,
        'EnableImageTypes': 'Primary,Backdrop,Thumb',
        'MediaTypes': 'Video',
      },
      options: Options(headers: _headers),
    );
    return _parseItems(resp.data);
  }

  Future<List<JellyfinItem>> getNextUp({int limit = 20}) async {
    final resp = await _dio.get<Map<String, dynamic>>(
      '$_baseUrl/Shows/NextUp',
      queryParameters: {
        'UserId': _userId,
        'Limit': limit,
        'Fields': 'PrimaryImageAspectRatio,Overview,MediaSources,ProviderIds',
        'ImageTypeLimit': 1,
        'EnableImageTypes': 'Primary,Backdrop,Thumb',
      },
      options: Options(headers: _headers),
    );
    return _parseItems(resp.data);
  }

  Future<List<JellyfinItem>> getLatestItems({
    String? parentId,
    int limit = 20,
  }) async {
    final resp = await _dio.get<List<dynamic>>(
      '$_baseUrl/Users/$_userId/Items/Latest',
      queryParameters: {
        'ParentId': ?parentId,
        'Limit': limit,
        'Fields': 'PrimaryImageAspectRatio,Overview,MediaSources,ProviderIds,Genres',
        'EnableImageTypes': 'Primary,Backdrop,Logo',
      },
      options: Options(headers: _headers),
    );
    final list = resp.data ?? const [];
    return list
        .whereType<Map<String, dynamic>>()
        .map(JellyfinItem.fromJson)
        .toList();
  }

  Future<List<JellyfinItem>> getFavorites({int limit = 30}) async {
    final resp = await _dio.get<Map<String, dynamic>>(
      '$_baseUrl/Users/$_userId/Items',
      queryParameters: {
        'Recursive': true,
        'Filters': 'IsFavorite',
        'IncludeItemTypes': 'Movie,Series',
        'Limit': limit,
        'Fields': 'Overview,MediaSources,ProviderIds,Genres',
      },
      options: Options(headers: _headers),
    );
    return _parseItems(resp.data);
  }

  Future<List<JellyfinItem>> getLibraryItems({
    required String parentId,
    int startIndex = 0,
    int limit = 60,
    String sortBy = 'SortName',
    String sortOrder = 'Ascending',
  }) async {
    final resp = await _dio.get<Map<String, dynamic>>(
      '$_baseUrl/Users/$_userId/Items',
      queryParameters: {
        'ParentId': parentId,
        'Recursive': true,
        'IncludeItemTypes': 'Movie,Series',
        'StartIndex': startIndex,
        'Limit': limit,
        'SortBy': sortBy,
        'SortOrder': sortOrder,
        'Fields': 'Overview,MediaSources,ProviderIds,Genres',
      },
      options: Options(headers: _headers),
    );
    return _parseItems(resp.data);
  }

  Future<JellyfinItem> getItemDetails(String itemId) async {
    final resp = await _dio.get<Map<String, dynamic>>(
      '$_baseUrl/Users/$_userId/Items/$itemId',
      queryParameters: {
        'Fields': 'Overview,MediaSources,ProviderIds,Genres,Path,People',
      },
      options: Options(headers: _headers),
    );
    return JellyfinItem.fromJson(resp.data ?? const {});
  }

  Future<List<JellyfinItem>> getSeasons(String seriesId) async {
    final resp = await _dio.get<Map<String, dynamic>>(
      '$_baseUrl/Shows/$seriesId/Seasons',
      queryParameters: {
        'UserId': _userId,
        'Fields': 'Overview',
      },
      options: Options(headers: _headers),
    );
    return _parseItems(resp.data);
  }

  Future<List<JellyfinItem>> getEpisodes({
    required String seriesId,
    required String seasonId,
  }) async {
    final resp = await _dio.get<Map<String, dynamic>>(
      '$_baseUrl/Shows/$seriesId/Episodes',
      queryParameters: {
        'UserId': _userId,
        'SeasonId': seasonId,
        'Fields': 'Overview,MediaSources,ProviderIds',
      },
      options: Options(headers: _headers),
    );
    return _parseItems(resp.data);
  }

  Future<List<JellyfinItem>> search(String query, {int limit = 25}) async {
    if (query.trim().isEmpty) return const [];
    final resp = await _dio.get<Map<String, dynamic>>(
      '$_baseUrl/Users/$_userId/Items',
      queryParameters: {
        'SearchTerm': query.trim(),
        'Recursive': true,
        'IncludeItemTypes': 'Movie,Series,Episode',
        'Limit': limit,
        'Fields': 'Overview,MediaSources,ProviderIds,Genres',
      },
      options: Options(headers: _headers),
    );
    return _parseItems(resp.data);
  }

  Future<void> setFavorite(String itemId, bool isFavorite) async {
    final url = '$_baseUrl/Users/$_userId/FavoriteItems/$itemId';
    if (isFavorite) {
      await _dio.post<void>(url, options: Options(headers: _headers));
    } else {
      await _dio.delete<void>(url, options: Options(headers: _headers));
    }
  }

  /// Removes an item from Continue Watching by resetting its playback position.
  Future<void> removeFromContinueWatching(String itemId) async {
    await _dio.post<void>(
      '$_baseUrl/Users/$_userId/Items/$itemId/UserData',
      data: {'PlaybackPositionTicks': 0, 'Played': false},
      options: Options(headers: _headers),
    );
  }

  Future<JellyfinPlaybackInfo> getPlaybackInfo(String itemId) async {
    final Map<String, dynamic> deviceProfile;
    if (Platform.isAndroid) {
      final caps = await DeviceCapabilitiesService.getAndroidCapabilities();
      deviceProfile = caps.toJellyfinDeviceProfile();
    } else {
      deviceProfile = {
        'Name': 'NAT Player (libmpv)',
        'MaxStreamingBitrate': 120000000,
        'DirectPlayProfiles': [
          {'Type': 'Video'},
          {'Type': 'Audio'},
        ],
        'TranscodingProfiles': [
          {
            'Container': 'ts',
            'Type': 'Video',
            'VideoCodec': 'h264',
            'AudioCodec': 'aac,mp3',
            'Protocol': 'hls',
            'Context': 'Streaming',
          },
        ],
        'SubtitleProfiles': [
          {'Format': 'srt', 'Method': 'External'},
          {'Format': 'ass', 'Method': 'External'},
          {'Format': 'ssa', 'Method': 'External'},
          {'Format': 'vtt', 'Method': 'External'},
          {'Format': 'subrip', 'Method': 'External'},
          {'Format': 'pgssub', 'Method': 'Embed'},
          {'Format': 'dvdsub', 'Method': 'Embed'},
        ],
      };
    }

    final resp = await _dio.post<Map<String, dynamic>>(
      '$_baseUrl/Items/$itemId/PlaybackInfo',
      queryParameters: {'UserId': _userId},
      data: {'DeviceProfile': deviceProfile},
      options: Options(headers: _headers),
    );
    return JellyfinPlaybackInfo.fromJson(resp.data ?? const {});
  }

  /// Builds a direct-play stream URL (libmpv handles MKV/HEVC/AC3/DTS/ASS natively),
  /// falling back to Jellyfin's HLS transcoding URL if direct play isn't preferred or available.
  String buildStreamUrl({
    required String itemId,
    required JellyfinMediaSource source,
    bool preferDirectPlay = true,
  }) {
    if (preferDirectPlay && source.supportsDirectPlay) {
      return '$_baseUrl/Videos/$itemId/stream'
          '?Static=true'
          '&mediaSourceId=${Uri.encodeComponent(source.id)}'
          '&api_key=${Uri.encodeComponent(_accessToken ?? '')}';
    }
    if (source.transcodingUrl != null && source.transcodingUrl!.isNotEmpty) {
      final path = source.transcodingUrl!;
      return path.startsWith('http') ? path : '$_baseUrl$path';
    }
    return '$_baseUrl/Videos/$itemId/stream'
        '?Static=true'
        '&mediaSourceId=${Uri.encodeComponent(source.id)}'
        '&api_key=${Uri.encodeComponent(_accessToken ?? '')}';
  }

  /// Fetches skippable intro/outro segments using Jellyfin 10.10+ MediaSegments API,
  /// with automatic fallback to the Intro Skipper plugin endpoint.
  Future<List<MediaSegment>> getMediaSegments(String itemId) async {
    // 1. Try native Jellyfin 10.10+ MediaSegments API
    try {
      final resp = await _dio.get<Map<String, dynamic>>(
        '$_baseUrl/MediaSegments/$itemId',
        options: Options(headers: _headers),
      );
      final items = resp.data?['Items'] as List<dynamic>? ?? const [];
      if (items.isNotEmpty) {
        return items.whereType<Map<String, dynamic>>().map((s) {
          final startTicks = (s['StartTicks'] as num?)?.toInt() ?? 0;
          final endTicks = (s['EndTicks'] as num?)?.toInt() ?? 0;
          return MediaSegment(
            type: s['Type'] as String? ?? 'Intro',
            start: Duration(microseconds: startTicks ~/ 10),
            end: Duration(microseconds: endTicks ~/ 10),
          );
        }).toList();
      }
    } catch (_) {
      // Fall through to Intro Skipper plugin endpoint
    }

    // 2. Fallback: Intro Skipper plugin (/Episode/{id}/IntroSkipperSegments)
    try {
      final resp = await _dio.get<Map<String, dynamic>>(
        '$_baseUrl/Episode/$itemId/IntroSkipperSegments',
        options: Options(headers: _headers),
      );
      final data = resp.data ?? const <String, dynamic>{};
      final segments = <MediaSegment>[];
      for (final entry in data.entries) {
        if (entry.value is Map<String, dynamic>) {
          final map = entry.value as Map<String, dynamic>;
          final startSec = (map['IntroStart'] ?? map['Start']) as num?;
          final endSec = (map['IntroEnd'] ?? map['End']) as num?;
          if (startSec != null && endSec != null && endSec > startSec) {
            segments.add(
              MediaSegment(
                type: entry.key,
                start: Duration(milliseconds: (startSec * 1000).round()),
                end: Duration(milliseconds: (endSec * 1000).round()),
              ),
            );
          }
        }
      }
      return segments;
    } catch (_) {
      return const [];
    }
  }

  Future<void> reportPlaybackStart({
    required String itemId,
    required String mediaSourceId,
    required String playSessionId,
    Duration position = Duration.zero,
  }) async {
    try {
      await _dio.post<void>(
        '$_baseUrl/Sessions/Playing',
        data: {
          'ItemId': itemId,
          'MediaSourceId': mediaSourceId,
          'PlaySessionId': playSessionId,
          'PositionTicks': position.inMicroseconds * 10,
          'IsPaused': false,
          'PlayMethod': 'DirectPlay',
        },
        options: Options(headers: _headers),
      );
    } catch (_) {}
  }

  Future<void> reportPlaybackProgress({
    required String itemId,
    required String mediaSourceId,
    required String playSessionId,
    required Duration position,
    required bool isPaused,
  }) async {
    try {
      await _dio.post<void>(
        '$_baseUrl/Sessions/Playing/Progress',
        data: {
          'ItemId': itemId,
          'MediaSourceId': mediaSourceId,
          'PlaySessionId': playSessionId,
          'PositionTicks': position.inMicroseconds * 10,
          'IsPaused': isPaused,
          'PlayMethod': 'DirectPlay',
        },
        options: Options(headers: _headers),
      );
    } catch (_) {}
  }

  Future<void> reportPlaybackStopped({
    required String itemId,
    required String mediaSourceId,
    required String playSessionId,
    required Duration position,
  }) async {
    try {
      await _dio.post<void>(
        '$_baseUrl/Sessions/Playing/Stopped',
        data: {
          'ItemId': itemId,
          'MediaSourceId': mediaSourceId,
          'PlaySessionId': playSessionId,
          'PositionTicks': position.inMicroseconds * 10,
        },
        options: Options(headers: _headers),
      );
    } catch (_) {}
  }

  Future<void> markPlayed(String itemId, bool played) async {
    final url = '$_baseUrl/Users/$_userId/PlayedItems/$itemId';
    if (played) {
      await _dio.post<void>(url, options: Options(headers: _headers));
    } else {
      await _dio.delete<void>(url, options: Options(headers: _headers));
    }
  }

  /// Triggers an immediate Jellyfin library scan (e.g. right after deleting files in Sonarr/Radarr).
  Future<void> triggerLibraryRefresh() async {
    try {
      await _dio.post<void>(
        '$_baseUrl/Library/Refresh',
        options: Options(headers: _headers),
      );
    } catch (_) {}
  }

  /// Looks up whether a title (by TMDB ID or title fallback) is already in Jellyfin,
  /// so NAT Player can show "Watch Now" immediately even before Seerr re-syncs.
  Future<JellyfinItem?> findInLibrary({
    required String title,
    int? tmdbId,
    bool isTv = false,
  }) async {
    try {
      final results = await search(title, limit: 10);
      final targetType = isTv ? 'Series' : 'Movie';
      if (tmdbId != null) {
        for (final item in results) {
          if (item.type == targetType && item.tmdbId == tmdbId) {
            return item;
          }
        }
      }
      final lower = title.trim().toLowerCase();
      for (final item in results) {
        if (item.type == targetType && item.name.trim().toLowerCase() == lower) {
          return item;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<List<JellyfinItem>> getLibraryItemsByGenre({
    required String genre,
    String? includeTypes,
    int limit = 60,
  }) async {
    final resp = await _dio.get<Map<String, dynamic>>(
      '$_baseUrl/Users/$_userId/Items',
      queryParameters: {
        'Recursive': true,
        'Genres': genre,
        'IncludeItemTypes': includeTypes ?? 'Movie,Series',
        'Limit': limit,
        'SortBy': 'CommunityRating,SortName',
        'SortOrder': 'Descending',
        'Fields': 'Overview,MediaSources,ProviderIds,Genres',
      },
      options: Options(headers: _headers),
    );
    return _parseItems(resp.data);
  }

  Future<List<JellyfinItem>> getSimilarItems(String itemId, {int limit = 16}) async {
    try {
      final resp = await _dio.get<Map<String, dynamic>>(
        '$_baseUrl/Items/$itemId/Similar',
        queryParameters: {
          'UserId': _userId,
          'Limit': limit,
          'Fields': 'Overview,MediaSources,ProviderIds,Genres',
        },
        options: Options(headers: _headers),
      );
      return _parseItems(resp.data);
    } catch (_) {
      return const [];
    }
  }

  Future<List<JellyfinItem>> getItemsByPerson(String personId, {int limit = 24}) async {
    final resp = await _dio.get<Map<String, dynamic>>(
      '$_baseUrl/Users/$_userId/Items',
      queryParameters: {
        'PersonIds': personId,
        'Recursive': true,
        'IncludeItemTypes': 'Movie,Series',
        'Limit': limit,
        'Fields': 'Overview,MediaSources,ProviderIds,Genres',
      },
      options: Options(headers: _headers),
    );
    return _parseItems(resp.data);
  }

  /// Finds the next episode after [current] in the same season (or first episode of next season).
  Future<JellyfinItem?> getNextEpisode(JellyfinItem current) async {
    if (!current.isEpisode || current.seriesId == null) return null;
    try {
      if (current.seasonId != null) {
        final eps = await getEpisodes(
          seriesId: current.seriesId!,
          seasonId: current.seasonId!,
        );
        final idx = eps.indexWhere((e) => e.id == current.id);
        if (idx >= 0 && idx + 1 < eps.length) {
          return eps[idx + 1];
        }
      }
      final seasons = await getSeasons(current.seriesId!);
      final sIdx = seasons.indexWhere((s) => s.id == current.seasonId);
      if (sIdx >= 0 && sIdx + 1 < seasons.length) {
        final nextEps = await getEpisodes(
          seriesId: current.seriesId!,
          seasonId: seasons[sIdx + 1].id,
        );
        if (nextEps.isNotEmpty) return nextEps.first;
      }
    } catch (_) {}
    return null;
  }

  /// Builds an HLS transcode fallback URL when Direct Play fails silently.
  String buildHlsFallbackUrl({
    required String itemId,
    required String mediaSourceId,
    required String playSessionId,
  }) {
    return '$_baseUrl/Videos/$itemId/master.m3u8'
        '?MediaSourceId=${Uri.encodeComponent(mediaSourceId)}'
        '&PlaySessionId=${Uri.encodeComponent(playSessionId)}'
        '&DeviceId=${Uri.encodeComponent(_deviceId)}'
        '&VideoCodec=h264&AudioCodec=aac'
        '&MaxStreamingBitrate=40000000'
        '&api_key=${Uri.encodeComponent(_accessToken ?? '')}';
  }

  /// Reads NAT Player's synced Seerr / Sonarr / Radarr preferences stored
  /// privately on the user's own Jellyfin server via DisplayPreferences.
  Future<Map<String, String>> getNatPlayerPrefs() async {
    if ((_userId ?? '').isEmpty) return const {};
    try {
      final resp = await _dio.get<Map<String, dynamic>>(
        '$_baseUrl/DisplayPreferences/natplayer',
        queryParameters: {'userId': _userId, 'client': 'natplayer'},
        options: Options(headers: _headers),
      );
      final raw = resp.data?['CustomPrefs'];
      if (raw is Map) {
        return raw.map((k, v) => MapEntry(k.toString(), (v ?? '').toString()));
      }
    } catch (_) {}
    return const {};
  }

  /// Saves NAT Player's Seerr / Sonarr / Radarr preferences privately onto
  /// the user's own Jellyfin server so iPhone, iPad, and Firestick stay synced.
  Future<void> saveNatPlayerPrefs(Map<String, String> prefs) async {
    if ((_userId ?? '').isEmpty) return;
    try {
      Map<String, dynamic> existing = {};
      try {
        final getResp = await _dio.get<Map<String, dynamic>>(
          '$_baseUrl/DisplayPreferences/natplayer',
          queryParameters: {'userId': _userId, 'client': 'natplayer'},
          options: Options(headers: _headers),
        );
        existing = Map<String, dynamic>.from(getResp.data ?? const {});
      } catch (_) {}

      final mergedCustom = <String, String>{
        if (existing['CustomPrefs'] is Map)
          ...(existing['CustomPrefs'] as Map).map(
            (k, v) => MapEntry(k.toString(), (v ?? '').toString()),
          ),
        ...prefs,
      };

      final body = <String, dynamic>{
        ...existing,
        'Id': existing['Id'] ?? 'natplayer',
        'Client': 'natplayer',
        'CustomPrefs': mergedCustom,
      };

      await _dio.post<void>(
        '$_baseUrl/DisplayPreferences/natplayer',
        queryParameters: {'userId': _userId, 'client': 'natplayer'},
        data: body,
        options: Options(headers: _headers),
      );
    } catch (_) {}
  }

  /// Direct URL for an external subtitle track (SRT / VTT) from Jellyfin.
  String externalSubtitleUrl({
    required String itemId,
    required String mediaSourceId,
    required int streamIndex,
    String format = 'vtt',
  }) {
    return '$_baseUrl/Videos/$itemId/$mediaSourceId/Subtitles/$streamIndex/0/Stream.$format'
        '?api_key=${Uri.encodeComponent(_accessToken ?? '')}';
  }

  String primaryImageUrl(String itemId, {int maxWidth = 400, String? tag}) {
    final q = <String, String>{
      'maxWidth': '$maxWidth',
      'quality': '90',
      if (tag != null && tag.isNotEmpty) 'tag': tag,
    };
    final query = q.entries.map((e) => '${e.key}=${e.value}').join('&');
    return '$_baseUrl/Items/$itemId/Images/Primary?$query';
  }

  String backdropImageUrl(String itemId, {int maxWidth = 1280, String? tag}) {
    final q = <String, String>{
      'maxWidth': '$maxWidth',
      'quality': '88',
      if (tag != null && tag.isNotEmpty) 'tag': tag,
    };
    final query = q.entries.map((e) => '${e.key}=${e.value}').join('&');
    return '$_baseUrl/Items/$itemId/Images/Backdrop/0?$query';
  }

  List<JellyfinItem> _parseItems(Map<String, dynamic>? data) {
    final list = data?['Items'] as List<dynamic>? ?? const [];
    return list
        .whereType<Map<String, dynamic>>()
        .map(JellyfinItem.fromJson)
        .toList();
  }
}
