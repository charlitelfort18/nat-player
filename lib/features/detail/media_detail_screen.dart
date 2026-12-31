import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/device_layout.dart';
import '../../app/theme.dart';
import '../../core/models/jellyfin_models.dart';
import '../../core/providers/jellyfin_providers.dart';
import '../../core/providers/session_provider.dart';
import '../../widgets/focusable_card.dart';
import '../../widgets/quality_badges.dart';
import '../player/player_screen.dart';

class MediaDetailScreen extends ConsumerStatefulWidget {
  const MediaDetailScreen({
    super.key,
    required this.itemId,
    this.initialItem,
  });

  final String itemId;
  final JellyfinItem? initialItem;

  @override
  ConsumerState<MediaDetailScreen> createState() => _MediaDetailScreenState();
}

class _MediaDetailScreenState extends ConsumerState<MediaDetailScreen> {
  String? _selectedSeasonId;
  bool? _favoriteOverride;

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(sessionProvider).asData?.value;
    final api = ref.watch(jellyfinApiProvider);
    final detailAsync = ref.watch(itemDetailsProvider(widget.itemId));
    final isTv = DeviceLayout.isTv(context, forceTvMode: config?.forceTvMode);
    final pad = DeviceLayout.horizontalPadding(
      context,
      forceTvMode: config?.forceTvMode,
    );

    if (api == null) return const SizedBox.shrink();

    final item = detailAsync.asData?.value ?? widget.initialItem;
    if (item == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final isFav = _favoriteOverride ?? item.isFavorite;
    final backdropUrl = api.backdropImageUrl(
      item.parentBackdropItemId ?? item.id,
      tag: item.backdropImageTag,
    );

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(backgroundColor: Colors.transparent),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: SizedBox(
              height: isTv ? 420 : 340,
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
                          Color(0x550A0C12),
                          Color(0xAA0A0C12),
                          NatColors.background,
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: pad,
                    right: pad,
                    bottom: 16,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (item.qualityBadges.isNotEmpty) ...[
                          QualityBadges(badges: item.qualityBadges),
                          const SizedBox(height: 10),
                        ],
                        Text(
                          item.name,
                          style: TextStyle(
                            fontSize: isTv ? 34 : 26,
                            fontWeight: FontWeight.w800,
                            color: NatColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 12,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (item.displaySubtitle.isNotEmpty)
                              Text(
                                item.displaySubtitle,
                                style: const TextStyle(
                                  color: NatColors.textSecondary,
                                  fontSize: 13,
                                ),
                              ),
                            if (item.communityRating != null)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.star_rounded,
                                    size: 16,
                                    color: NatColors.warning,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    item.communityRating!.toStringAsFixed(1),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Actions + Overview
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: pad, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    children: [
                      if (!item.isSeries)
                        FilledButton.icon(
                          autofocus: isTv,
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => PlayerScreen(item: item),
                            ),
                          ),
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: Text(
                            item.resumePosition.inSeconds > 10
                                ? 'Resume'
                                : 'Play',
                          ),
                        ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final next = !isFav;
                          setState(() => _favoriteOverride = next);
                          await api.setFavorite(item.id, next);
                          ref.invalidate(homeFeedProvider);
                        },
                        icon: Icon(
                          isFav
                              ? Icons.bookmark_rounded
                              : Icons.bookmark_border_rounded,
                          color: isFav ? NatColors.accentGlow : null,
                        ),
                        label: Text(isFav ? 'In Watchlist' : 'Add to Watchlist'),
                      ),
                    ],
                  ),
                  if (item.genres.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: item.genres
                          .map(
                            (g) => Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: NatColors.surfaceElevated,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                g,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: NatColors.textSecondary,
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ],
                  if (item.overview != null && item.overview!.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 780),
                      child: Text(
                        item.overview!,
                        style: const TextStyle(
                          color: Color(0xFFD5DCEB),
                          fontSize: 14,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          // Seasons & Episodes if Series
          if (item.isSeries)
            _SeriesEpisodesSliver(
              seriesId: item.id,
              selectedSeasonId: _selectedSeasonId,
              horizontalPadding: pad,
              onSelectSeason: (id) => setState(() => _selectedSeasonId = id),
            ),

          const SliverToBoxAdapter(child: SizedBox(height: 48)),
        ],
      ),
    );
  }
}

class _SeriesEpisodesSliver extends ConsumerWidget {
  const _SeriesEpisodesSliver({
    required this.seriesId,
    required this.selectedSeasonId,
    required this.horizontalPadding,
    required this.onSelectSeason,
  });

  final String seriesId;
  final String? selectedSeasonId;
  final double horizontalPadding;
  final ValueChanged<String> onSelectSeason;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.watch(jellyfinApiProvider);
    final seasonsAsync = ref.watch(seriesSeasonsProvider(seriesId));
    if (api == null) return const SliverToBoxAdapter(child: SizedBox.shrink());

    return seasonsAsync.when(
      loading: () => const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        ),
      ),
      error: (err, _) => SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.all(horizontalPadding),
          child: Text('Error loading seasons: $err'),
        ),
      ),
      data: (seasons) {
        if (seasons.isEmpty) {
          return const SliverToBoxAdapter(child: SizedBox.shrink());
        }
        final activeSeasonId = selectedSeasonId ?? seasons.first.id;
        final episodesAsync = ref.watch(
          seasonEpisodesProvider((
            seriesId: seriesId,
            seasonId: activeSeasonId,
          )),
        );

        return SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              horizontalPadding,
              18,
              horizontalPadding,
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 40,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: seasons.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      final season = seasons[index];
                      return ChoiceChip(
                        label: Text(season.name),
                        selected: season.id == activeSeasonId,
                        onSelected: (_) => onSelectSeason(season.id),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 16),
                episodesAsync.when(
                  loading: () => const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: CircularProgressIndicator(),
                    ),
                  ),
                  error: (err, _) => Text('Error loading episodes: $err'),
                  data: (episodes) {
                    return ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: episodes.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final ep = episodes[index];
                        return FocusableCard(
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => PlayerScreen(item: ep),
                            ),
                          ),
                          child: Container(
                            color: NatColors.surface,
                            padding: const EdgeInsets.all(10),
                            child: Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: SizedBox(
                                    width: 140,
                                    height: 80,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        CachedNetworkImage(
                                          imageUrl: api.primaryImageUrl(
                                            ep.id,
                                            maxWidth: 400,
                                          ),
                                          fit: BoxFit.cover,
                                          errorWidget: (_, _, _) => Container(
                                            color: NatColors.surfaceElevated,
                                            child: const Icon(Icons.tv_rounded),
                                          ),
                                        ),
                                        if (ep.progressFraction > 0.01)
                                          Positioned(
                                            left: 0,
                                            right: 0,
                                            bottom: 0,
                                            child: LinearProgressIndicator(
                                              value: ep.progressFraction,
                                              minHeight: 3,
                                              color: NatColors.accent,
                                              backgroundColor: Colors.black54,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${ep.episodeCode ?? ''} · ${ep.name}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14,
                                        ),
                                      ),
                                      if (ep.overview != null &&
                                          ep.overview!.isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          ep.overview!,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: NatColors.textSecondary,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                const Icon(
                                  Icons.play_circle_outline_rounded,
                                  color: NatColors.accentGlow,
                                  size: 28,
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
