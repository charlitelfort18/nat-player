import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/jellyfin_models.dart';
import 'session_provider.dart';

class HomeFeedData {
  const HomeFeedData({
    required this.libraries,
    required this.resumeItems,
    required this.nextUp,
    required this.latestItems,
    required this.favorites,
  });

  final List<JellyfinLibraryView> libraries;
  final List<JellyfinItem> resumeItems;
  final List<JellyfinItem> nextUp;
  final List<JellyfinItem> latestItems;
  final List<JellyfinItem> favorites;

  JellyfinItem? get heroItem {
    if (latestItems.isNotEmpty) return latestItems.first;
    if (resumeItems.isNotEmpty) return resumeItems.first;
    return null;
  }
}

final homeFeedProvider = FutureProvider<HomeFeedData>((ref) async {
  final api = ref.watch(jellyfinApiProvider);
  if (api == null) {
    return const HomeFeedData(
      libraries: [],
      resumeItems: [],
      nextUp: [],
      latestItems: [],
      favorites: [],
    );
  }

  final results = await Future.wait([
    api.getLibraries(),
    api.getResumeItems(),
    api.getNextUp(),
    api.getLatestItems(limit: 24),
    api.getFavorites(limit: 20),
  ]);

  return HomeFeedData(
    libraries: results[0] as List<JellyfinLibraryView>,
    resumeItems: results[1] as List<JellyfinItem>,
    nextUp: results[2] as List<JellyfinItem>,
    latestItems: results[3] as List<JellyfinItem>,
    favorites: results[4] as List<JellyfinItem>,
  );
});

final librariesProvider = FutureProvider<List<JellyfinLibraryView>>((ref) async {
  final api = ref.watch(jellyfinApiProvider);
  if (api == null) return const [];
  return api.getLibraries();
});

final libraryItemsProvider = FutureProvider.family<
    List<JellyfinItem>,
    ({String parentId, String sortBy, String sortOrder})>((ref, args) async {
  final api = ref.watch(jellyfinApiProvider);
  if (api == null) return const [];
  return api.getLibraryItems(
    parentId: args.parentId,
    sortBy: args.sortBy,
    sortOrder: args.sortOrder,
    limit: 80,
  );
});

final itemDetailsProvider =
    FutureProvider.family<JellyfinItem, String>((ref, itemId) async {
  final api = ref.watch(jellyfinApiProvider);
  if (api == null) throw Exception('Not connected to Jellyfin');
  return api.getItemDetails(itemId);
});

final seriesSeasonsProvider =
    FutureProvider.family<List<JellyfinItem>, String>((ref, seriesId) async {
  final api = ref.watch(jellyfinApiProvider);
  if (api == null) return const [];
  return api.getSeasons(seriesId);
});

final seasonEpisodesProvider = FutureProvider.family<
    List<JellyfinItem>,
    ({String seriesId, String seasonId})>((ref, args) async {
  final api = ref.watch(jellyfinApiProvider);
  if (api == null) return const [];
  return api.getEpisodes(seriesId: args.seriesId, seasonId: args.seasonId);
});

final jellyfinSearchProvider =
    FutureProvider.family<List<JellyfinItem>, String>((ref, query) async {
  final api = ref.watch(jellyfinApiProvider);
  if (api == null || query.trim().isEmpty) return const [];
  return api.search(query);
});

final similarItemsProvider =
    FutureProvider.family<List<JellyfinItem>, String>((ref, itemId) async {
  final api = ref.watch(jellyfinApiProvider);
  if (api == null) return const [];
  return api.getSimilarItems(itemId);
});

final personItemsProvider =
    FutureProvider.family<List<JellyfinItem>, String>((ref, personId) async {
  final api = ref.watch(jellyfinApiProvider);
  if (api == null) return const [];
  return api.getItemsByPerson(personId);
});
