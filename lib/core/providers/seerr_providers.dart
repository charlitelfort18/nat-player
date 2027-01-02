import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/seerr_models.dart';
import 'session_provider.dart';

class SeerrDiscoverData {
  const SeerrDiscoverData({
    required this.trending,
    required this.movies,
    required this.tv,
    required this.upcoming,
  });

  final List<SeerrMediaItem> trending;
  final List<SeerrMediaItem> movies;
  final List<SeerrMediaItem> tv;
  final List<SeerrMediaItem> upcoming;
}

final seerrDiscoverProvider = FutureProvider<SeerrDiscoverData>((ref) async {
  final api = ref.watch(seerrApiProvider);
  if (api == null) {
    return const SeerrDiscoverData(
      trending: [],
      movies: [],
      tv: [],
      upcoming: [],
    );
  }

  final results = await Future.wait([
    api.getTrending(),
    api.getDiscoverMovies(),
    api.getDiscoverTv(),
    api.getUpcomingMovies(),
  ]);

  return SeerrDiscoverData(
    trending: results[0],
    movies: results[1],
    tv: results[2],
    upcoming: results[3],
  );
});

final seerrDetailProvider = FutureProvider.family<
    SeerrMediaDetail,
    ({int tmdbId, String mediaType})>((ref, args) async {
  final api = ref.watch(seerrApiProvider);
  if (api == null) throw Exception('Seerr is not configured');
  return args.mediaType == 'tv'
      ? api.getTvDetail(args.tmdbId)
      : api.getMovieDetail(args.tmdbId);
});

final seerrRequestsProvider =
    FutureProvider<List<SeerrRequestRecord>>((ref) async {
  final api = ref.watch(seerrApiProvider);
  if (api == null) return const [];
  return api.getRequests(take: 30);
});

final seerrSearchProvider =
    FutureProvider.family<List<SeerrMediaItem>, String>((ref, query) async {
  final api = ref.watch(seerrApiProvider);
  if (api == null || query.trim().isEmpty) return const [];
  return api.search(query);
});

final seerrGenreProvider = FutureProvider.family<
    List<SeerrMediaItem>,
    ({String mediaType, int genreId})>((ref, args) async {
  final api = ref.watch(seerrApiProvider);
  if (api == null) return const [];
  return api.getByGenre(mediaType: args.mediaType, genreId: args.genreId);
});

final seerrRecommendationsProvider = FutureProvider.family<
    List<SeerrMediaItem>,
    ({String mediaType, int tmdbId})>((ref, args) async {
  final api = ref.watch(seerrApiProvider);
  if (api == null) return const [];
  return api.getRecommendations(
    mediaType: args.mediaType,
    tmdbId: args.tmdbId,
  );
});

final seerrSeasonEpisodesProvider = FutureProvider.family<
    List<SeerrEpisode>,
    ({int tmdbId, int seasonNumber})>((ref, args) async {
  final api = ref.watch(seerrApiProvider);
  if (api == null) return const [];
  return api.getTvSeasonEpisodes(args.tmdbId, args.seasonNumber);
});
