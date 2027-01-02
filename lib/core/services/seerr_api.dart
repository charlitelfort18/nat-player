import 'package:dio/dio.dart';

import '../models/seerr_models.dart';
import '../models/server_config.dart';

/// REST client for Seerr / Jellyseerr / Overseerr (/api/v1).
class SeerrApi {
  SeerrApi({
    required String baseUrl,
    this._apiKey = '',
    this._sessionCookie = '',
    Dio? dio,
  })  : _baseUrl = _normalizeUrl(baseUrl),
        _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 20),
              ),
            );

  factory SeerrApi.fromConfig(ServerConfig config) {
    return SeerrApi(
      baseUrl: config.normalizedSeerrUrl,
      apiKey: config.seerrApiKey,
      sessionCookie: config.seerrCookie,
    );
  }

  final String _baseUrl;
  final String _apiKey;
  final String _sessionCookie;
  final Dio _dio;

  static String _normalizeUrl(String url) {
    final trimmed = url.trim();
    return trimmed.endsWith('/') ? trimmed.substring(0, trimmed.length - 1) : trimmed;
  }

  Map<String, String> get _headers => {
        'Accept': 'application/json',
        if (_apiKey.isNotEmpty) 'X-Api-Key': _apiKey,
        if (_apiKey.isEmpty && _sessionCookie.isNotEmpty)
          'Cookie': _sessionCookie,
      };

  /// Signs into Seerr using the user's Jellyfin credentials and returns the session cookie.
  static Future<String> authenticateWithJellyfin({
    required String seerrUrl,
    required String username,
    required String password,
    String? jellyfinHostname,
  }) async {
    final base = _normalizeUrl(seerrUrl);
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 15),
      ),
    );
    final resp = await dio.post<dynamic>(
      '$base/api/v1/auth/jellyfin',
      data: {
        'username': username,
        'password': password,
        if (jellyfinHostname != null && jellyfinHostname.isNotEmpty)
          'hostname': jellyfinHostname,
      },
      options: Options(headers: {'Accept': 'application/json'}),
    );
    final setCookies = resp.headers.map['set-cookie'] ?? const [];
    final cookieHeader =
        setCookies.map((c) => c.split(';').first.trim()).join('; ');
    if (cookieHeader.isEmpty) {
      throw Exception('Seerr did not return a session cookie.');
    }
    return cookieHeader;
  }

  Future<bool> testConnection() async {
    try {
      final resp = await _dio.get<Map<String, dynamic>>(
        '$_baseUrl/api/v1/auth/me',
        options: Options(headers: _headers),
      );
      return resp.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<List<SeerrMediaItem>> getTrending({int page = 1}) =>
      _fetchPagedMedia('/api/v1/discover/trending', {'page': page});

  Future<List<SeerrMediaItem>> getDiscoverMovies({int page = 1}) =>
      _fetchPagedMedia('/api/v1/discover/movies', {'page': page});

  Future<List<SeerrMediaItem>> getDiscoverTv({int page = 1}) =>
      _fetchPagedMedia('/api/v1/discover/tv', {'page': page});

  Future<List<SeerrMediaItem>> getUpcomingMovies({int page = 1}) =>
      _fetchPagedMedia('/api/v1/discover/movies/upcoming', {'page': page});

  Future<List<SeerrMediaItem>> getByGenre({
    required String mediaType, // 'movie' or 'tv'
    required int genreId,
    int page = 1,
  }) {
    final segment = mediaType == 'tv' ? 'tv' : 'movies';
    return _fetchPagedMedia(
      '/api/v1/discover/$segment/genre/$genreId',
      {'page': page},
    );
  }

  /// Actual TMDB/Seerr recommendations for a movie or show (includes titles not yet in Jellyfin).
  Future<List<SeerrMediaItem>> getRecommendations({
    required String mediaType, // 'movie' or 'tv'
    required int tmdbId,
    int page = 1,
  }) async {
    final segment = mediaType == 'tv' ? 'tv' : 'movie';
    try {
      final recs = await _fetchPagedMedia(
        '/api/v1/$segment/$tmdbId/recommendations',
        {'page': page},
      );
      if (recs.isNotEmpty) return recs;
      return await _fetchPagedMedia(
        '/api/v1/$segment/$tmdbId/similar',
        {'page': page},
      );
    } catch (_) {
      return const [];
    }
  }

  Future<List<SeerrMediaItem>> search(String query, {int page = 1}) async {
    if (query.trim().isEmpty) return const [];
    return _fetchPagedMedia(
      '/api/v1/search',
      {'query': Uri.encodeComponent(query.trim()), 'page': page},
    );
  }

  Future<SeerrMediaDetail> getMovieDetail(int tmdbId) async {
    final resp = await _dio.get<Map<String, dynamic>>(
      '$_baseUrl/api/v1/movie/$tmdbId',
      options: Options(headers: _headers),
    );
    return SeerrMediaDetail.fromJson(resp.data ?? const {}, 'movie');
  }

  Future<SeerrMediaDetail> getTvDetail(int tmdbId) async {
    final resp = await _dio.get<Map<String, dynamic>>(
      '$_baseUrl/api/v1/tv/$tmdbId',
      options: Options(headers: _headers),
    );
    return SeerrMediaDetail.fromJson(resp.data ?? const {}, 'tv');
  }

  /// Fetches episode titles, summaries, and thumbnails for a TV season from Seerr/TMDB.
  Future<List<SeerrEpisode>> getTvSeasonEpisodes(
    int tmdbId,
    int seasonNumber,
  ) async {
    try {
      final resp = await _dio.get<Map<String, dynamic>>(
        '$_baseUrl/api/v1/tv/$tmdbId/season/$seasonNumber',
        options: Options(headers: _headers),
      );
      final raw = resp.data?['episodes'] as List<dynamic>? ?? const [];
      return raw
          .whereType<Map<String, dynamic>>()
          .map(SeerrEpisode.fromJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Submits a background request to Seerr (which connects to Radarr or Sonarr).
  Future<SeerrRequestRecord> createRequest({
    required String mediaType, // 'movie' or 'tv'
    required int tmdbId,
    List<int>? seasons,
    bool is4k = false,
  }) async {
    final body = <String, dynamic>{
      'mediaType': mediaType,
      'mediaId': tmdbId,
      'is4k': is4k,
      if (mediaType == 'tv')
        'seasons': (seasons == null || seasons.isEmpty) ? 'all' : seasons,
    };
    final resp = await _dio.post<Map<String, dynamic>>(
      '$_baseUrl/api/v1/request',
      data: body,
      options: Options(headers: _headers),
    );
    return SeerrRequestRecord.fromJson(resp.data ?? const {});
  }

  /// Cancels/deletes an existing Seerr request by its request ID.
  Future<void> deleteRequest(int requestId) async {
    await _dio.delete<void>(
      '$_baseUrl/api/v1/request/$requestId',
      options: Options(headers: _headers),
    );
  }

  Future<List<SeerrRequestRecord>> getRequests({
    int take = 25,
    String filter = 'all',
  }) async {
    final resp = await _dio.get<Map<String, dynamic>>(
      '$_baseUrl/api/v1/request',
      queryParameters: {
        'take': take,
        'skip': 0,
        'sort': 'added',
        'filter': filter,
      },
      options: Options(headers: _headers),
    );
    final raw = (resp.data?['results'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(SeerrRequestRecord.fromJson)
        .toList();

    // Hydrate titles & posters in parallel (best-effort)
    final hydrated = await Future.wait(
      raw.map((req) async {
        try {
          final detail = req.mediaType == 'tv'
              ? await getTvDetail(req.tmdbId)
              : await getMovieDetail(req.tmdbId);
          return req.copyWith(
            title: detail.item.title,
            posterPath: detail.item.posterPath,
          );
        } catch (_) {
          return req;
        }
      }),
    );
    return hydrated;
  }

  Future<List<SeerrMediaItem>> _fetchPagedMedia(
    String path,
    Map<String, dynamic> query,
  ) async {
    final resp = await _dio.get<Map<String, dynamic>>(
      '$_baseUrl$path',
      queryParameters: query,
      options: Options(headers: _headers),
    );
    final results = resp.data?['results'] as List<dynamic>? ?? const [];
    return results
        .whereType<Map<String, dynamic>>()
        .where((e) => e['mediaType'] != 'person')
        .map(SeerrMediaItem.fromJson)
        .toList();
  }
}
