import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/device_layout.dart';
import '../../app/theme.dart';
import '../../core/models/jellyfin_models.dart';
import '../../core/providers/jellyfin_providers.dart';
import '../../core/providers/session_provider.dart';
import '../../widgets/media_poster_card.dart';
import '../detail/media_detail_screen.dart';

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key, this.initialLibrary});

  final JellyfinLibraryView? initialLibrary;

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  String? _selectedLibraryId;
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
        title: Text(widget.initialLibrary?.name ?? 'Libraries'),
        actions: [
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
            return const Center(child: Text('No Jellyfin libraries found.'));
          }
          final activeId = _selectedLibraryId ?? libraries.first.id;
          final itemsAsync = ref.watch(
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
                  height: 48,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(horizontal: pad, vertical: 6),
                    itemCount: libraries.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      final lib = libraries[index];
                      final selected = lib.id == activeId;
                      return ChoiceChip(
                        label: Text(lib.name),
                        selected: selected,
                        onSelected: (_) =>
                            setState(() => _selectedLibraryId = lib.id),
                      );
                    },
                  ),
                ),
              Expanded(
                child: itemsAsync.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (err, _) => Center(child: Text('Error: $err')),
                  data: (items) {
                    if (items.isEmpty) {
                      return const Center(
                        child: Text(
                          'This library is empty.',
                          style: TextStyle(color: NatColors.textSecondary),
                        ),
                      );
                    }
                    final crossAxisCount = DeviceLayout.gridColumns(
                      context,
                      forceTvMode: config?.forceTvMode,
                    );
                    return GridView.builder(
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
