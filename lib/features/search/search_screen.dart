import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/device_layout.dart';
import '../../app/theme.dart';
import '../../core/models/seerr_models.dart';
import '../../core/providers/jellyfin_providers.dart';
import '../../core/providers/seerr_providers.dart';
import '../../core/providers/session_provider.dart';
import '../../widgets/media_poster_card.dart';
import '../../widgets/media_row.dart';
import '../detail/media_detail_screen.dart';
import '../discover/discover_screen.dart';
import '../discover/seerr_detail_screen.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();
  Timer? _debounce;
  String _query = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 380), () {
      if (mounted) setState(() => _query = value.trim());
    });
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(sessionProvider).asData?.value;
    final jfApi = ref.watch(jellyfinApiProvider);
    final seerrApi = ref.watch(seerrApiProvider);
    final isTv = DeviceLayout.isTv(context, forceTvMode: config?.forceTvMode);
    final pad = DeviceLayout.horizontalPadding(
      context,
      forceTvMode: config?.forceTvMode,
    );

    final jfResults = ref.watch(jellyfinSearchProvider(_query));
    final seerrResults = ref.watch(seerrSearchProvider(_query));

    return Scaffold(
      appBar: AppBar(title: const Text('Search')),
      body: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(pad, 8, pad, 16),
            child: TextField(
              controller: _controller,
              onChanged: _onChanged,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: seerrApi != null
                    ? 'Search Jellyfin library & Seerr to request...'
                    : 'Search your Jellyfin library...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _query.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          _controller.clear();
                          setState(() => _query = '');
                        },
                      )
                    : null,
              ),
            ),
          ),
          Expanded(
            child: _query.isEmpty
                ? const Center(
                    child: Text(
                      'Type a movie or TV show title to search.',
                      style: TextStyle(color: NatColors.textSecondary),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.only(bottom: 48),
                    children: [
                      // Section 1: In Your Jellyfin Library
                      jfResults.when(
                        loading: () => const Padding(
                          padding: EdgeInsets.all(20),
                          child: Center(child: CircularProgressIndicator()),
                        ),
                        error: (e, _) => Padding(
                          padding: EdgeInsets.symmetric(horizontal: pad),
                          child: Text('Jellyfin search error: $e'),
                        ),
                        data: (items) {
                          if (items.isEmpty) {
                            return Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: pad,
                                vertical: 8,
                              ),
                              child: const Text(
                                'No matches in your Jellyfin library.',
                                style: TextStyle(color: NatColors.textSecondary),
                              ),
                            );
                          }
                          return MediaRow(
                            title: 'In Your Library (${items.length})',
                            horizontalPadding: pad,
                            height: isTv ? 295 : 265,
                            itemCount: items.length,
                            itemBuilder: (context, index) {
                              final item = items[index];
                              return MediaPosterCard(
                                title: item.name,
                                subtitle: item.displaySubtitle,
                                imageUrl: jfApi?.primaryImageUrl(
                                  item.id,
                                  tag: item.primaryImageTag,
                                ),
                                width: isTv ? 158 : 138,
                                rating: item.communityRating,
                                qualityBadges: item.qualityBadges,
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

                      // Section 2: Seerr Discover & Request
                      if (seerrApi != null) ...[
                        const SizedBox(height: 24),
                        seerrResults.when(
                          loading: () => const Padding(
                            padding: EdgeInsets.all(20),
                            child: Center(child: CircularProgressIndicator()),
                          ),
                          error: (e, _) => Padding(
                            padding: EdgeInsets.symmetric(horizontal: pad),
                            child: Text('Seerr search error: $e'),
                          ),
                          data: (items) {
                            if (items.isEmpty) return const SizedBox.shrink();
                            return MediaRow(
                              title: 'Discover & Request via Seerr',
                              horizontalPadding: pad,
                              height: isTv ? 295 : 265,
                              itemCount: items.length,
                              itemBuilder: (context, index) {
                                final item = items[index];
                                return MediaPosterCard(
                                  title: item.title,
                                  subtitle: [
                                    if (item.year != null) item.year!,
                                    item.isTv ? 'TV' : 'Movie',
                                  ].join(' · '),
                                  imageUrl: item.posterUrl,
                                  width: isTv ? 158 : 138,
                                  rating: item.voteAverage,
                                  statusBadge:
                                      item.status == SeerrMediaStatus.unknown
                                          ? 'Request'
                                          : item.status.label,
                                  statusColor:
                                      item.status == SeerrMediaStatus.unknown
                                          ? NatColors.seerrPurple
                                          : seerrStatusColor(item.status),
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => SeerrDetailScreen(
                                        tmdbId: item.tmdbId,
                                        mediaType: item.mediaType,
                                        initialItem: item,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            );
                          },
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
