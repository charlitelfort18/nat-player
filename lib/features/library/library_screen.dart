import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/device_layout.dart';
import '../../app/theme.dart';
import '../../core/models/jellyfin_models.dart';
import '../../core/providers/jellyfin_providers.dart';
import '../../core/providers/session_provider.dart';
import '../../widgets/media_poster_card.dart';
import '../detail/media_detail_screen.dart';

final _libraryGenreProvider = FutureProvider.family<
    List<JellyfinItem>,
    ({String genre, String? includeTypes})>((ref, args) async {
  final api = ref.watch(jellyfinApiProvider);
  if (api == null) return const [];
  return api.getLibraryItemsByGenre(
    genre: args.genre,
    includeTypes: args.includeTypes,
    limit: 100,
  );
});

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key, this.initialLibrary});

  final JellyfinLibraryView? initialLibrary;

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  static const _genres = [
    'Action',
    'Comedy',
    'Drama',
    'Science Fiction',
    'Thriller',
    'Crime',
    'Animation',
    'Horror',
    'Romance',
    'Documentary',
  ];

  String? _selectedLibraryId;
  String? _selectedGenre;
  String _sortBy = 'DateCreated';
  String _sortOrder = 'Descending';

  @override
  void initState() {
    super.initState();
    _selectedLibraryId = widget.initialLibrary?.id;
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(sessionProvider).asData?.value;
    final api = ref.watch(jellyfinApiProvider);
    final librariesAsync = ref.watch(librariesProvider);
    final pad = DeviceLayout.horizontalPadding(
      context,
      forceTvMode: config?.forceTvMode,
    );

    if (api == null) return const SizedBox.shrink();

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.initialLibrary?.name ?? 'Library'),
        actions: [
          IconButton(
            tooltip: 'Refresh Library',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              ref.invalidate(librariesProvider);
              ref.invalidate(libraryItemsProvider);
              ref.invalidate(_libraryGenreProvider);
            },
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.sort_rounded),
            tooltip: 'Sort',
            onSelected: (val) {
              setState(() {
                switch (val) {
                  case 'recent':
                    _sortBy = 'DateCreated';
                    _sortOrder = 'Descending';
                  case 'az':
                    _sortBy = 'SortName';
                    _sortOrder = 'Ascending';
                  case 'rating':
                    _sortBy = 'CommunityRating';
                    _sortOrder = 'Descending';
                  case 'year':
                    _sortBy = 'ProductionYear';
                    _sortOrder = 'Descending';
                }
              });
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'recent', child: Text('Recently Added')),
              PopupMenuItem(value: 'az', child: Text('Title (A–Z)')),
              PopupMenuItem(value: 'rating', child: Text('Highest Rated')),
              PopupMenuItem(value: 'year', child: Text('Release Year')),
            ],
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: librariesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text('Error loading libraries: $err')),
        data: (libraries) {
          if (libraries.isEmpty) {
            return const Center(child: Text('No libraries found.'));
          }
          final activeId = _selectedLibraryId ?? libraries.first.id;
          final itemsAsync = _selectedGenre != null
              ? ref.watch(
                  _libraryGenreProvider((
                    genre: _selectedGenre!,
                    includeTypes: null,
                  )),
                )
              : ref.watch(
                  libraryItemsProvider((
                    parentId: activeId,
                    sortBy: _sortBy,
                    sortOrder: _sortOrder,
                  )),
                );

          return Column(
            children: [
              if (widget.initialLibrary == null)
                SizedBox(
                  height: 44,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(horizontal: pad, vertical: 4),
                    itemCount: libraries.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      final lib = libraries[index];
                      final selected =
                          _selectedGenre == null && lib.id == activeId;
                      return ChoiceChip(
                        label: Text(lib.name),
                        selected: selected,
                        onSelected: (_) => setState(() {
                          _selectedGenre = null;
                          _selectedLibraryId = lib.id;
                        }),
                      );
                    },
                  ),
                ),

              // Full-Catalog Genre Strip (your entire Jellyfin library)
              SizedBox(
                height: 42,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.symmetric(horizontal: pad, vertical: 4),
                  children: [
                    ChoiceChip(
                      label: const Text('All Genres'),
                      selected: _selectedGenre == null,
                      onSelected: (_) => setState(() => _selectedGenre = null),
                    ),
                    const SizedBox(width: 8),
                    ..._genres.map(
                      (g) => Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(g),
                          selected: _selectedGenre == g,
                          onSelected: (_) => setState(() => _selectedGenre = g),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              Expanded(
                child: itemsAsync.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (err, _) => Center(child: Text('Error: $err')),
                  data: (items) {
                    if (items.isEmpty) {
                      return Center(
                        child: Text(
                          _selectedGenre != null
                              ? 'No $_selectedGenre titles in your library yet.'
                              : 'This library is empty.',
                          style: const TextStyle(color: NatColors.textSecondary),
                        ),
                      );
                    }
                    final crossAxisCount = DeviceLayout.gridColumns(
                      context,
                      forceTvMode: config?.forceTvMode,
                    );
                    return RefreshIndicator(
                      color: NatColors.netflixRed,
                      onRefresh: () async {
                        ref.invalidate(libraryItemsProvider);
                        ref.invalidate(_libraryGenreProvider);
                      },
                      child: GridView.builder(
                        padding: EdgeInsets.all(pad),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: crossAxisCount,
                          childAspectRatio: 0.54,
                          crossAxisSpacing: 14,
                          mainAxisSpacing: 16,
                        ),
                        itemCount: items.length,
                        itemBuilder: (context, index) {
                          final item = items[index];
                          return LayoutBuilder(
                            builder: (context, constraints) {
                              return MediaPosterCard(
                                width: constraints.maxWidth,
                                title: item.name,
                                subtitle: item.productionYear?.toString(),
                                imageUrl: api.primaryImageUrl(
                                  item.id,
                                  tag: item.primaryImageTag,
                                ),
                                rating: item.communityRating,
                                qualityBadges: item.qualityBadges,
                                progress: item.progressFraction,
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => MediaDetailScreen(
                                      itemId: item.id,
                                      initialItem: item,
                                    ),
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
