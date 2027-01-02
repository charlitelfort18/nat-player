import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/device_layout.dart';
import '../../app/theme.dart';
import '../../core/models/seerr_models.dart';
import '../../core/providers/jellyfin_providers.dart';
import '../../core/providers/seerr_providers.dart';
import '../../core/providers/session_provider.dart';
import '../../core/services/tv_companion_server.dart';
import '../../widgets/media_poster_card.dart';
import '../../widgets/media_row.dart';
import '../../widgets/tv_text_field.dart';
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
  void initState() {
    super.initState();
    final pending = ref.read(tvRemoteCommandProvider)?.searchQuery;
    if (pending != null && pending.isNotEmpty) {
      _controller.text = pending;
      _query = pending;
    }
  }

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
    ref.listen<TvRemoteCommand?>(tvRemoteCommandProvider, (_, cmd) {
      final q = cmd?.searchQuery;
      if (q != null && mounted) {
        _controller.text = q;
        setState(() => _query = q);
      }
    });
    final config = ref.watch(sessionProvider).asData?.value;
    final jfApi = ref.watch(jellyfinApiProvider);
    final seerrApi = ref.watch(seerrApiProvider);
    final posterW = DeviceLayout.posterWidth(
      context,
      forceTvMode: config?.forceTvMode,
    );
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
            child: TvTextFormField(
              controller: _controller,
              forceTvMode: config?.forceTvMode,
              onChanged: _onChanged,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search movies & TV shows...',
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
                      'Type any movie or TV show title to watch or request.',
                      style: TextStyle(color: NatColors.textSecondary),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.only(bottom: 48),
                    children: [
                      jfResults.when(
                        loading: () => const Padding(
                          padding: EdgeInsets.all(20),
                          child: Center(child: CircularProgressIndicator()),
                        ),
                        error: (e, _) => Padding(
                          padding: EdgeInsets.symmetric(horizontal: pad),
                          child: Text('Search error: $e'),
                        ),
                        data: (items) {
                          if (items.isEmpty) {
                            return Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: pad,
                                vertical: 8,
                              ),
                              child: const Text(
                                'Not in your library yet—check Available to Get below.',
                                style: TextStyle(color: NatColors.textSecondary),
                              ),
                            );
                          }
                          return MediaRow(
                            title: 'Ready to Watch (${items.length})',
                            horizontalPadding: pad,
                            height: (posterW * 1.5) + 58,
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
                                width: posterW,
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

                      if (seerrApi != null) ...[
                        const SizedBox(height: 24),
                        seerrResults.when(
                          loading: () => const Padding(
                            padding: EdgeInsets.all(20),
                            child: Center(child: CircularProgressIndicator()),
                          ),
                          error: (e, _) => Padding(
                            padding: EdgeInsets.symmetric(horizontal: pad),
                            child: Text('Could not load more results: $e'),
                          ),
                          data: (items) {
                            if (items.isEmpty) return const SizedBox.shrink();
                            return MediaRow(
                              title: 'Available to Get',
                              horizontalPadding: pad,
                              height: (posterW * 1.5) + 58,
                              itemCount: items.length,
                              itemBuilder: (context, index) {
                                final item = items[index];
                                final badge =
                                    item.status == SeerrMediaStatus.unknown
                                        ? 'Get It'
                                        : (item.status ==
                                                SeerrMediaStatus.available
                                            ? 'Ready'
                                            : item.status.label);
                                return MediaPosterCard(
                                  title: item.title,
                                  subtitle: [
                                    if (item.year != null) item.year!,
                                    item.isTv ? 'TV' : 'Movie',
                                  ].join(' · '),
                                  imageUrl: item.posterUrl,
                                  width: posterW,
                                  rating: item.voteAverage,
                                  statusBadge: badge,
                                  statusColor:
                                      item.status == SeerrMediaStatus.unknown
                                          ? NatColors.netflixRed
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
