import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/device_layout.dart';
import '../../app/theme.dart';
import '../../core/models/jellyfin_models.dart';
import '../../core/models/seerr_models.dart';
import '../../core/providers/jellyfin_providers.dart';
import '../../core/providers/seerr_providers.dart';
import '../../core/providers/session_provider.dart';
import '../../widgets/focusable_card.dart';
import '../../widgets/media_poster_card.dart';
import '../../widgets/media_row.dart';
import '../../widgets/quality_badges.dart';
import '../detail/media_detail_screen.dart';
import '../discover/discover_screen.dart';
import '../discover/requests_screen.dart';
import '../discover/seerr_detail_screen.dart';
import '../library/library_screen.dart';
import '../player/player_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({
    super.key,
    this.onOpenDiscover,
    this.onOpenSearch,
    this.onOpenProfileSwitcher,
  });

  final VoidCallback? onOpenDiscover;
  final VoidCallback? onOpenSearch;
  final VoidCallback? onOpenProfileSwitcher;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final _scrollCtrl = ScrollController();
  String _filter = 'all'; // all, movies, tv, mylist

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollToTop() {
    if (_scrollCtrl.hasClients && _scrollCtrl.offset > 0) {
      _scrollCtrl.animateTo(
        0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(sessionProvider).asData?.value;
    final api = ref.watch(jellyfinApiProvider);
    final seerrApi = ref.watch(seerrApiProvider);
    final feedAsync = ref.watch(homeFeedProvider);
    final discoverAsync =
        seerrApi != null ? ref.watch(seerrDiscoverProvider) : null;

    final ff = DeviceLayout.formFactor(
      context,
      forceTvMode: config?.forceTvMode,
    );
    final isTv = ff == DeviceFormFactor.tv;
    final isIpadLandscape = ff == DeviceFormFactor.tabletLandscape;
    final pad = DeviceLayout.horizontalPadding(
      context,
      forceTvMode: config?.forceTvMode,
    );
    final posterW = DeviceLayout.posterWidth(
      context,
      forceTvMode: config?.forceTvMode,
    );
    final cwW = DeviceLayout.continueWatchingWidth(
      context,
      forceTvMode: config?.forceTvMode,
    );
    final heroH = DeviceLayout.heroHeight(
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
              Text(
                'Could not connect to your media server.\n$err',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => ref.invalidate(homeFeedProvider),
                child: const Text('Try Again'),
              ),
            ],
          ),
        ),
      ),
      data: (feed) {
        bool matchesFilter(JellyfinItem item) {
          if (_filter == 'movies') return item.isMovie;
          if (_filter == 'tv') return item.isSeries || item.isEpisode;
          if (_filter == 'mylist') return item.isFavorite;
          return true;
        }

        final latest = feed.latestItems.where(matchesFilter).toList();
        final resume = feed.resumeItems.where(matchesFilter).toList();
        final nextUp = _filter == 'movies' ? const <JellyfinItem>[] : feed.nextUp;
        final favorites = feed.favorites.where(matchesFilter).toList();
        final hero = latest.isNotEmpty
            ? latest.first
            : (resume.isNotEmpty ? resume.first : feed.heroItem);
        final trending =
            discoverAsync?.asData?.value.trending.take(10).toList() ?? const <SeerrMediaItem>[];

        return RefreshIndicator(
          color: NatColors.netflixRed,
          onRefresh: () async {
            ref.invalidate(homeFeedProvider);
            if (seerrApi != null) ref.invalidate(seerrDiscoverProvider);
          },
          child: CustomScrollView(
            controller: _scrollCtrl,
            slivers: [
              if (hero != null)
                SliverToBoxAdapter(
                  child: _NetflixHeroBillboard(
                    item: hero,
                    backdropUrl: api.backdropImageUrl(
                      hero.parentBackdropItemId ?? hero.id,
                      tag: hero.backdropImageTag,
                    ),
                    height: heroH,
                    horizontalPadding: pad,
                    showFloatingHeader: !isTv && !isIpadLandscape,
                    username: config?.jellyfinUsername ?? 'U',
                    activeFilter: _filter,
                    hasSeerr: seerrApi != null,
                    onFilterChanged: (f) => setState(() => _filter = f),
                    onOpenDiscover: widget.onOpenDiscover,
                    onOpenSearch: widget.onOpenSearch,
                    onOpenProfileSwitcher: widget.onOpenProfileSwitcher,
                    onHeroFocused: _scrollToTop,
                    onPlay: () => _openPlay(context, hero),
                    onToggleMyList: () async {
                      await api.setFavorite(hero.id, !hero.isFavorite);
                      ref.invalidate(homeFeedProvider);
                    },
                    onDetails: () => _openDetail(context, hero),
                  ),
                ),

              // Continue Watching with Netflix-red bar & ⋮ quick actions menu
              if (resume.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 18),
                    child: MediaRow(
                      title: 'Continue Watching',
                      horizontalPadding: pad,
                      height: (cwW / (16 / 9)) + 58,
                      itemCount: resume.length,
                      itemBuilder: (context, index) {
                        final item = resume[index];
                        final imgId = item.parentBackdropItemId ?? item.id;
                        return MediaPosterCard(
                          title: item.isEpisode
                              ? (item.seriesName ?? item.name)
                              : item.name,
                          subtitle: item.isEpisode
                              ? '${item.episodeCode ?? ''} · ${item.name}'
                              : item.displaySubtitle,
                          imageUrl: api.backdropImageUrl(imgId, maxWidth: 640),
                          width: cwW,
                          aspectRatio: 16 / 9,
                          progress: item.progressFraction,
                          qualityBadges: item.qualityBadges,
                          onTap: () => _openPlay(context, item),
                          onMenuTap: () =>
                              _showContinueWatchingMenu(context, ref, item),
                        );
                      },
                    ),
                  ),
                ),

              // Top 10 Trending right on Home (powered by Seerr, zero jargon)
              if (trending.isNotEmpty && _filter == 'all')
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 22),
                    child: MediaRow(
                      title: 'Top 10 Trending',
                      horizontalPadding: pad,
                      height: (posterW * 1.5) + 58,
                      trailing: widget.onOpenDiscover != null
                          ? TextButton(
                              onPressed: widget.onOpenDiscover,
                              child: const Text('See All ›'),
                            )
                          : null,
                      itemCount: trending.length,
                      itemBuilder: (context, index) {
                        final item = trending[index];
                        return _Top10Card(
                          rank: index + 1,
                          item: item,
                          posterWidth: posterW,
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
                    ),
                  ),
                ),

              // Next Up
              if (nextUp.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 22),
                    child: MediaRow(
                      title: 'Next Up',
                      horizontalPadding: pad,
                      height: (cwW / (16 / 9)) + 58,
                      itemCount: nextUp.length,
                      itemBuilder: (context, index) {
                        final item = nextUp[index];
                        return MediaPosterCard(
                          title: item.seriesName ?? item.name,
                          subtitle: '${item.episodeCode ?? ''} · ${item.name}',
                          imageUrl: api.primaryImageUrl(item.id, maxWidth: 500),
                          width: cwW,
                          aspectRatio: 16 / 9,
                          qualityBadges: item.qualityBadges,
                          onTap: () => _openPlay(context, item),
                        );
                      },
                    ),
                  ),
                ),

              // Recently Added
              if (latest.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 22),
                    child: MediaRow(
                      title: 'Recently Added',
                      horizontalPadding: pad,
                      height: (posterW * 1.5) + 58,
                      itemCount: latest.length,
                      itemBuilder: (context, index) {
                        final item = latest[index];
                        return MediaPosterCard(
                          title: item.name,
                          subtitle: item.displaySubtitle,
                          imageUrl: api.primaryImageUrl(
                            item.id,
                            tag: item.primaryImageTag,
                          ),
                          width: posterW,
                          rating: item.communityRating,
                          qualityBadges: item.qualityBadges,
                          onTap: () => _openDetail(context, item),
                        );
                      },
                    ),
                  ),
                ),

              // My List
              if (favorites.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 22),
                    child: MediaRow(
                      title: 'My List',
                      horizontalPadding: pad,
                      height: (posterW * 1.5) + 58,
                      itemCount: favorites.length,
                      itemBuilder: (context, index) {
                        final item = favorites[index];
                        return MediaPosterCard(
                          title: item.name,
                          subtitle: item.displaySubtitle,
                          imageUrl: api.primaryImageUrl(
                            item.id,
                            tag: item.primaryImageTag,
                          ),
                          width: posterW,
                          rating: item.communityRating,
                          qualityBadges: item.qualityBadges,
                          onTap: () => _openDetail(context, item),
                        );
                      },
                    ),
                  ),
                ),

              // Library Shortcuts
              if (feed.libraries.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(pad, 24, pad, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Browse by Library',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: feed.libraries.map((lib) {
                            return FocusableCard(
                              borderRadius: 10,
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      LibraryScreen(initialLibrary: lib),
                                ),
                              ),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 12,
                                ),
                                color: NatColors.surfaceElevated,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      lib.collectionType == 'tvshows'
                                          ? Icons.tv_rounded
                                          : Icons.movie_creation_outlined,
                                      size: 16,
                                      color: NatColors.netflixRed,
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
                          }).toList(),
                        ),
                      ],
                    ),
                  ),
                ),

              const SliverToBoxAdapter(child: SizedBox(height: 52)),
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

  Future<void> _showContinueWatchingMenu(
    BuildContext context,
    WidgetRef ref,
    JellyfinItem item,
  ) async {
    final api = ref.read(jellyfinApiProvider);
    if (api == null) return;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: NatColors.surface,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                item.isEpisode ? (item.seriesName ?? item.name) : item.name,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(item.displaySubtitle),
            ),
            const Divider(height: 1, color: NatColors.border),
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: Text(item.isEpisode ? 'Go to Series' : 'View Details'),
              onTap: () {
                Navigator.pop(ctx);
                _openDetail(
                  context,
                  item.isEpisode && item.seriesId != null
                      ? JellyfinItem(
                          id: item.seriesId!,
                          name: item.seriesName ?? item.name,
                          type: 'Series',
                        )
                      : item,
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.check_circle_outline_rounded),
              title: const Text('Mark as Watched'),
              onTap: () async {
                Navigator.pop(ctx);
                await api.markPlayed(item.id, true);
                ref.invalidate(homeFeedProvider);
              },
            ),
            ListTile(
              leading: const Icon(
                Icons.remove_circle_outline_rounded,
                color: NatColors.danger,
              ),
              title: const Text(
                'Remove from Continue Watching',
                style: TextStyle(color: NatColors.danger),
              ),
              onTap: () async {
                Navigator.pop(ctx);
                await api.removeFromContinueWatching(item.id);
                ref.invalidate(homeFeedProvider);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _NetflixHeroBillboard extends StatelessWidget {
  const _NetflixHeroBillboard({
    required this.item,
    required this.backdropUrl,
    required this.height,
    required this.horizontalPadding,
    required this.showFloatingHeader,
    required this.username,
    required this.activeFilter,
    required this.hasSeerr,
    required this.onFilterChanged,
    required this.onPlay,
    required this.onToggleMyList,
    required this.onDetails,
    this.onOpenDiscover,
    this.onOpenSearch,
    this.onOpenProfileSwitcher,
    this.onHeroFocused,
  });

  final JellyfinItem item;
  final String backdropUrl;
  final double height;
  final double horizontalPadding;
  final bool showFloatingHeader;
  final String username;
  final String activeFilter;
  final bool hasSeerr;
  final ValueChanged<String> onFilterChanged;
  final VoidCallback onPlay;
  final VoidCallback onToggleMyList;
  final VoidCallback onDetails;
  final VoidCallback? onOpenDiscover;
  final VoidCallback? onOpenSearch;
  final VoidCallback? onOpenProfileSwitcher;
  final VoidCallback? onHeroFocused;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          CachedNetworkImage(
            imageUrl: backdropUrl,
            fit: BoxFit.cover,
            fadeInDuration: const Duration(milliseconds: 280),
            placeholder: (_, _) => Container(color: NatColors.background),
            errorWidget: (_, _, _) => Container(color: NatColors.background),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x660A0A0A),
                  Color(0x1A141414),
                  Color(0xBF141414),
                  NatColors.background,
                ],
                stops: [0.0, 0.30, 0.72, 1.0],
              ),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  Color(0xE60A0A0A),
                  Color(0x99141414),
                  Color(0x00141414),
                ],
                stops: [0.0, 0.42, 0.78],
              ),
            ),
          ),

          // Netflix-style top bar & category filter pills (iPhone & iPad Portrait)
          if (showFloatingHeader)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        horizontalPadding,
                        8,
                        horizontalPadding,
                        8,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: NatColors.netflixRed,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            alignment: Alignment.center,
                            child: const Text(
                              'N',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 17,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          const Text(
                            'NAT Player',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                            ),
                          ),
                          const Spacer(),
                          if (onOpenSearch != null)
                            IconButton(
                              icon: const Icon(Icons.search_rounded),
                              onPressed: onOpenSearch,
                            ),
                          if (onOpenProfileSwitcher != null)
                            InkWell(
                              onTap: onOpenProfileSwitcher,
                              borderRadius: BorderRadius.circular(16),
                              child: CircleAvatar(
                                radius: 14,
                                backgroundColor: NatColors.netflixRed,
                                child: Text(
                                  username.isEmpty
                                      ? 'U'
                                      : username[0].toUpperCase(),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: 34,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: EdgeInsets.symmetric(
                          horizontal: horizontalPadding,
                        ),
                        children: [
                          _FilterPill(
                            label: 'All',
                            selected: activeFilter == 'all',
                            onTap: () => onFilterChanged('all'),
                          ),
                          const SizedBox(width: 8),
                          _FilterPill(
                            label: 'TV Shows',
                            selected: activeFilter == 'tv',
                            onTap: () => onFilterChanged('tv'),
                          ),
                          const SizedBox(width: 8),
                          _FilterPill(
                            label: 'Movies',
                            selected: activeFilter == 'movies',
                            onTap: () => onFilterChanged('movies'),
                          ),
                          const SizedBox(width: 8),
                          _FilterPill(
                            label: 'My List',
                            selected: activeFilter == 'mylist',
                            onTap: () => onFilterChanged('mylist'),
                          ),
                          if (hasSeerr) ...[
                            const SizedBox(width: 8),
                            _FilterPill(
                              label: 'Requests',
                              selected: false,
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const RequestsScreen(),
                                ),
                              ),
                            ),
                          ],
                          if (hasSeerr && onOpenDiscover != null) ...[
                            const SizedBox(width: 8),
                            _FilterPill(
                              label: 'Get More',
                              selected: false,
                              accent: true,
                              onTap: onOpenDiscover!,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // Hero Title & CTA Buttons
          Positioned(
            left: horizontalPadding,
            right: horizontalPadding,
            bottom: 18,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text(
                        'NAT',
                        style: TextStyle(
                          color: NatColors.netflixRed,
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                          letterSpacing: 1.4,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        item.isSeries ? 'SERIES' : 'FILM',
                        style: const TextStyle(
                          color: NatColors.textSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.6,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.6,
                      height: 1.08,
                      color: NatColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (item.communityRating != null)
                        Text(
                          '★ ${item.communityRating!.toStringAsFixed(1)}',
                          style: const TextStyle(
                            color: NatColors.success,
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                      if (item.displaySubtitle.isNotEmpty)
                        Text(
                          item.displaySubtitle,
                          style: const TextStyle(
                            color: Color(0xFFD5D8E0),
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      if (item.qualityBadges.isNotEmpty)
                        QualityBadges(badges: item.qualityBadges, compact: true),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Focus(
                    skipTraversal: true,
                    onFocusChange: (hasFocus) {
                      if (hasFocus) onHeroFocused?.call();
                    },
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: onPlay,
                          icon: const Icon(Icons.play_arrow_rounded, size: 22),
                          label: Text(item.isSeries ? 'Episodes' : 'Play'),
                        ),
                        OutlinedButton.icon(
                          onPressed: onToggleMyList,
                          icon: Icon(
                            item.isFavorite
                                ? Icons.check_rounded
                                : Icons.add_rounded,
                            size: 18,
                          ),
                          label: const Text('My List'),
                        ),
                        OutlinedButton.icon(
                          onPressed: onDetails,
                          icon: const Icon(Icons.info_outline_rounded, size: 18),
                          label: const Text('Info'),
                        ),
                      ],
                    ),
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

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.accent = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? Colors.white
              : (accent
                  ? NatColors.netflixRed.withValues(alpha: 0.85)
                  : Colors.black.withValues(alpha: 0.45)),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected
                ? Colors.white
                : (accent
                    ? NatColors.netflixRed
                    : Colors.white.withValues(alpha: 0.3)),
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.black : Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _Top10Card extends StatelessWidget {
  const _Top10Card({
    required this.rank,
    required this.item,
    required this.posterWidth,
    required this.onTap,
  });

  final int rank;
  final SeerrMediaItem item;
  final double posterWidth;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final statusLabel = item.status == SeerrMediaStatus.unknown
        ? 'Get It'
        : (item.status == SeerrMediaStatus.available
            ? 'Ready'
            : (item.status == SeerrMediaStatus.processing
                ? 'Getting It'
                : item.status.label));

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 42),
          child: Text(
            '$rank',
            style: TextStyle(
              fontSize: 64,
              fontWeight: FontWeight.w900,
              height: 0.85,
              color: Colors.white.withValues(alpha: 0.28),
            ),
          ),
        ),
        MediaPosterCard(
          width: posterWidth,
          title: item.title,
          subtitle: [
            if (item.year != null) item.year!,
            item.isTv ? 'TV' : 'Movie',
          ].join(' · '),
          imageUrl: item.posterUrl,
          rating: item.voteAverage,
          statusBadge: statusLabel,
          statusColor: item.status == SeerrMediaStatus.unknown
              ? NatColors.netflixRed
              : seerrStatusColor(item.status),
          onTap: onTap,
        ),
      ],
    );
  }
}
