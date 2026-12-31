import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/device_layout.dart';
import '../../app/theme.dart';
import '../../core/models/jellyfin_models.dart';
import '../../core/providers/jellyfin_providers.dart';
import '../../core/providers/session_provider.dart';
import '../../widgets/focusable_card.dart';
import '../../widgets/media_poster_card.dart';
import '../../widgets/media_row.dart';
import '../../widgets/quality_badges.dart';
import '../detail/media_detail_screen.dart';
import '../library/library_screen.dart';
import '../player/player_screen.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(sessionProvider).asData?.value;
    final api = ref.watch(jellyfinApiProvider);
    final feedAsync = ref.watch(homeFeedProvider);
    final isTv = DeviceLayout.isTv(context, forceTvMode: config?.forceTvMode);
    final pad = DeviceLayout.horizontalPadding(
      context,
      forceTvMode: config?.forceTvMode,
    );

    if (api == null) return const SizedBox.shrink();

    return feedAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_rounded, size: 48, color: NatColors.danger),
              const SizedBox(height: 12),
              Text('Could not reach Jellyfin\n$err', textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => ref.invalidate(homeFeedProvider),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
      data: (feed) {
        final hero = feed.heroItem;
        return RefreshIndicator(
          onRefresh: () async => ref.invalidate(homeFeedProvider),
          child: CustomScrollView(
            slivers: [
              if (hero != null)
                SliverToBoxAdapter(
                  child: _HeroSpotlight(
                    item: hero,
                    backdropUrl: api.backdropImageUrl(
                      hero.parentBackdropItemId ?? hero.id,
                      tag: hero.backdropImageTag,
                    ),
                    isTv: isTv,
                    horizontalPadding: pad,
                    onPlay: () => _openPlay(context, hero),
                    onDetails: () => _openDetail(context, hero),
                  ),
                ),

              // Quick library pills
              if (feed.libraries.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(pad, 20, pad, 8),
                    child: SizedBox(
                      height: 44,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: feed.libraries.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 10),
                        itemBuilder: (context, index) {
                          final lib = feed.libraries[index];
                          return FocusableCard(
                            borderRadius: 22,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => LibraryScreen(initialLibrary: lib),
                              ),
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 18),
                              color: NatColors.surfaceElevated,
                              alignment: Alignment.center,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    lib.collectionType == 'tvshows'
                                        ? Icons.tv_rounded
                                        : Icons.movie_creation_outlined,
                                    size: 16,
                                    color: NatColors.accentGlow,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    lib.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),

              // Continue Watching (with long-press / context-menu remove)
              if (feed.resumeItems.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 18),
                    child: MediaRow(
                      title: 'Continue Watching',
                      horizontalPadding: pad,
                      height: isTv ? 220 : 195,
                      itemCount: feed.resumeItems.length,
                      itemBuilder: (context, index) {
                        final item = feed.resumeItems[index];
                        final imgId = item.parentBackdropItemId ?? item.id;
                        return MediaPosterCard(
                          title: item.isEpisode
                              ? (item.seriesName ?? item.name)
                              : item.name,
                          subtitle: item.isEpisode
                              ? '${item.episodeCode ?? ''} · ${item.name}'
                              : item.displaySubtitle,
                          imageUrl: api.backdropImageUrl(imgId, maxWidth: 640),
                          width: isTv ? 260 : 225,
                          aspectRatio: 16 / 9,
                          progress: item.progressFraction,
                          qualityBadges: item.qualityBadges,
                          onTap: () => _openPlay(context, item),
                          onLongPress: () => _confirmRemoveResume(context, ref, item),
                        );
                      },
                    ),
                  ),
                ),

              // Next Up
              if (feed.nextUp.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 22),
                    child: MediaRow(
                      title: 'Next Up',
                      horizontalPadding: pad,
                      height: isTv ? 220 : 195,
                      itemCount: feed.nextUp.length,
                      itemBuilder: (context, index) {
                        final item = feed.nextUp[index];
                        return MediaPosterCard(
                          title: item.seriesName ?? item.name,
                          subtitle: '${item.episodeCode ?? ''} · ${item.name}',
                          imageUrl: api.primaryImageUrl(item.id, maxWidth: 500),
                          width: isTv ? 250 : 215,
                          aspectRatio: 16 / 9,
                          qualityBadges: item.qualityBadges,
                          onTap: () => _openPlay(context, item),
                        );
                      },
                    ),
                  ),
                ),

              // Recently Added
              if (feed.latestItems.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 22),
                    child: MediaRow(
                      title: 'Recently Added',
                      horizontalPadding: pad,
                      height: isTv ? 295 : 265,
                      itemCount: feed.latestItems.length,
                      itemBuilder: (context, index) {
                        final item = feed.latestItems[index];
                        return MediaPosterCard(
                          title: item.name,
                          subtitle: item.displaySubtitle,
                          imageUrl: api.primaryImageUrl(
                            item.id,
                            tag: item.primaryImageTag,
                          ),
                          width: isTv ? 158 : 138,
                          rating: item.communityRating,
                          qualityBadges: item.qualityBadges,
                          onTap: () => _openDetail(context, item),
                        );
                      },
                    ),
                  ),
                ),

              // My Watchlist (Favorites)
              if (feed.favorites.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 22),
                    child: MediaRow(
                      title: 'My Watchlist',
                      horizontalPadding: pad,
                      height: isTv ? 295 : 265,
                      itemCount: feed.favorites.length,
                      itemBuilder: (context, index) {
                        final item = feed.favorites[index];
                        return MediaPosterCard(
                          title: item.name,
                          subtitle: item.displaySubtitle,
                          imageUrl: api.primaryImageUrl(
                            item.id,
                            tag: item.primaryImageTag,
                          ),
                          width: isTv ? 158 : 138,
                          rating: item.communityRating,
                          qualityBadges: item.qualityBadges,
                          onTap: () => _openDetail(context, item),
                        );
                      },
                    ),
                  ),
                ),

              const SliverToBoxAdapter(child: SizedBox(height: 48)),
            ],
          ),
        );
      },
    );
  }

  void _openDetail(BuildContext context, JellyfinItem item) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MediaDetailScreen(itemId: item.id, initialItem: item),
      ),
    );
  }

  void _openPlay(BuildContext context, JellyfinItem item) {
    if (item.isSeries) {
      _openDetail(context, item);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerScreen(item: item),
      ),
    );
  }

  Future<void> _confirmRemoveResume(
    BuildContext context,
    WidgetRef ref,
    JellyfinItem item,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove from Continue Watching?'),
        content: Text('Reset watch progress for "${item.name}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      final api = ref.read(jellyfinApiProvider);
      await api?.removeFromContinueWatching(item.id);
      ref.invalidate(homeFeedProvider);
    }
  }
}

class _HeroSpotlight extends StatelessWidget {
  const _HeroSpotlight({
    required this.item,
    required this.backdropUrl,
    required this.isTv,
    required this.horizontalPadding,
    required this.onPlay,
    required this.onDetails,
  });

  final JellyfinItem item;
  final String backdropUrl;
  final bool isTv;
  final double horizontalPadding;
  final VoidCallback onPlay;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final height = isTv ? 400.0 : 340.0;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          CachedNetworkImage(
            imageUrl: backdropUrl,
            fit: BoxFit.cover,
            errorWidget: (_, _, _) => Container(color: NatColors.surface),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x440A0C12),
                  Color(0x990A0C12),
                  NatColors.background,
                ],
                stops: [0.0, 0.58, 1.0],
              ),
            ),
          ),
          Positioned(
            left: horizontalPadding,
            right: horizontalPadding,
            bottom: 20,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (item.qualityBadges.isNotEmpty) ...[
                    QualityBadges(badges: item.qualityBadges),
                    const SizedBox(height: 10),
                  ],
                  Text(
                    item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: isTv ? 34 : 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                      color: NatColors.textPrimary,
                    ),
                  ),
                  if (item.displaySubtitle.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      item.displaySubtitle,
                      style: const TextStyle(
                        color: NatColors.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                  if (item.overview != null && item.overview!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      item.overview!,
                      maxLines: isTv ? 3 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFFD0D7E6),
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: onPlay,
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: Text(item.isSeries ? 'View Series' : 'Play'),
                      ),
                      OutlinedButton.icon(
                        onPressed: onDetails,
                        icon: const Icon(Icons.info_outline_rounded, size: 18),
                        label: const Text('Details'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
