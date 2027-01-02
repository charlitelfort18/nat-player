import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/device_layout.dart';
import '../../app/theme.dart';
import '../../core/models/jellyfin_models.dart';
import '../../core/models/seerr_models.dart';
import '../../core/providers/jellyfin_providers.dart';
import '../../core/providers/seerr_providers.dart';
import '../../core/providers/session_provider.dart';
import '../../core/services/arr_api.dart';
import '../../core/services/download_service.dart';
import '../../core/services/jellyfin_realtime.dart';
import '../../widgets/focusable_card.dart';
import '../../widgets/media_poster_card.dart';
import '../../widgets/media_row.dart';
import '../../widgets/quality_badges.dart';
import '../discover/discover_screen.dart';
import '../discover/seerr_detail_screen.dart';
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
  final _scrollCtrl = ScrollController();
  String? _selectedSeasonId;
  String? _activeTab; // 'episodes', 'more', 'cast'
  bool? _favoriteOverride;
  String? _selectedAudioLang;
  String? _selectedSubtitleLang;
  bool _deletingSpace = false;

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
    final arrApi = ref.watch(arrApiProvider);
    final detailAsync = ref.watch(itemDetailsProvider(widget.itemId));
    final similarAsync = ref.watch(similarItemsProvider(widget.itemId));
    final downloads = ref.watch(downloadsProvider);

    final isTv = DeviceLayout.isTv(context, forceTvMode: config?.forceTvMode);
    final pad = DeviceLayout.horizontalPadding(
      context,
      forceTvMode: config?.forceTvMode,
    );
    final posterW = DeviceLayout.posterWidth(
      context,
      forceTvMode: config?.forceTvMode,
    );

    if (api == null) return const SizedBox.shrink();

    final item = detailAsync.asData?.value ?? widget.initialItem;
    if (item == null) {
      return const Scaffold(
        backgroundColor: NatColors.background,
        body: Center(child: CircularProgressIndicator()),
      );
    }

    // Resolve default Play/Resume episode for Series (skip missing/virtual episodes & Specials)
    JellyfinItem? seriesPlayTarget;
    if (item.isSeries) {
      final seasons = ref.watch(seriesSeasonsProvider(item.id)).asData?.value;
      if (seasons != null && seasons.isNotEmpty) {
        final preferredSeason = seasons.firstWhere(
          (s) => s.id == _selectedSeasonId,
          orElse: () => seasons.firstWhere(
            (s) => s.isAvailable && (s.indexNumber ?? 1) > 0,
            orElse: () => seasons.firstWhere(
              (s) => (s.indexNumber ?? 1) > 0,
              orElse: () => seasons.first,
            ),
          ),
        );
        final eps = ref
            .watch(
              seasonEpisodesProvider((
                seriesId: item.id,
                seasonId: preferredSeason.id,
              )),
            )
            .asData
            ?.value;
        final playable = eps?.where((e) => e.isAvailable).toList() ?? const [];
        if (playable.isNotEmpty) {
          seriesPlayTarget = playable.firstWhere(
            (e) => e.resumePosition.inSeconds > 10,
            orElse: () => playable.firstWhere(
              (e) => !e.isPlayed,
              orElse: () => playable.first,
            ),
          );
        }
      }
    }

    final isFav = _favoriteOverride ?? item.isFavorite;
    final backdropUrl = api.backdropImageUrl(
      item.parentBackdropItemId ?? item.id,
      tag: item.backdropImageTag,
    );
    final audioStreams = item.mediaSources.isNotEmpty
        ? item.mediaSources.first.audioStreams
        : const <JellyfinMediaStream>[];
    final subStreams = item.mediaSources.isNotEmpty
        ? item.mediaSources.first.subtitleStreams
        : const <JellyfinMediaStream>[];

    final isDownloaded = downloads.isDownloaded(item.id);
    final dlProgress = downloads.progressFor(item.id);
    final showOfflineDownload = !isTv && !item.isSeries && (Platform.isIOS || !isTv);
    final showAdminDelete = (config?.adminMode ?? false) &&
        arrApi != null &&
        item.tmdbId != null &&
        (item.isMovie || item.isSeries);

    final playTarget = item.isSeries ? seriesPlayTarget : item;
    final isResume = (playTarget?.resumePosition.inSeconds ?? 0) > 10;
    final playLabel = item.isSeries
        ? (playTarget != null
            ? '${isResume ? 'Resume' : 'Play'} ${playTarget.episodeCode ?? ''}'.trim()
            : 'Play')
        : (isResume
            ? 'Resume'
            : (isDownloaded ? 'Play (Downloaded)' : 'Play'));

    return Scaffold(
      backgroundColor: NatColors.background,
      extendBodyBehindAppBar: !isTv,
      // On Fire TV, physical remote Back handles navigation — omit focusable back arrow.
      appBar: isTv ? null : AppBar(backgroundColor: Colors.transparent),
      body: CustomScrollView(
        controller: _scrollCtrl,
        slivers: [
          SliverToBoxAdapter(
            child: SizedBox(
              height: DeviceLayout.heroHeight(
                context,
                forceTvMode: config?.forceTvMode,
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CachedNetworkImage(
                    imageUrl: backdropUrl,
                    fit: BoxFit.cover,
                    fadeInDuration: const Duration(milliseconds: 280),
                    placeholder: (_, _) =>
                        Container(color: NatColors.background),
                    errorWidget: (_, _, _) =>
                        Container(color: NatColors.background),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0x660A0A0A),
                          Color(0x99141414),
                          NatColors.background,
                        ],
                        stops: [0.0, 0.55, 1.0],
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
                          Color(0x88141414),
                          Color(0x00141414),
                        ],
                        stops: [0.0, 0.45, 0.80],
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
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.5,
                            color: NatColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 12,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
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
                                      fontWeight: FontWeight.w800,
                                      color: NatColors.success,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            if (item.displaySubtitle.isNotEmpty)
                              Text(
                                item.displaySubtitle,
                                style: const TextStyle(
                                  color: NatColors.textSecondary,
                                  fontSize: 13,
                                ),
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

          // Primary Actions + Audio/Subtitle Pre-Selector + Overview
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: pad, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Focus(
                    skipTraversal: true,
                    onFocusChange: (hasFocus) {
                      if (hasFocus) _scrollToTop();
                    },
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        FilledButton.icon(
                          autofocus: isTv,
                          onPressed: playTarget == null
                              ? null
                              : () {
                                  final offline =
                                      downloads.findById(playTarget.id);
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => PlayerScreen(
                                        item: playTarget,
                                        offlineDownload: offline,
                                        preferredAudioLang: _selectedAudioLang,
                                        preferredSubtitleLang:
                                            _selectedSubtitleLang,
                                      ),
                                    ),
                                  );
                                },
                          icon: const Icon(Icons.play_arrow_rounded, size: 22),
                          label: Text(playLabel),
                        ),
                        OutlinedButton.icon(
                          onPressed: () async {
                            final next = !isFav;
                            setState(() => _favoriteOverride = next);
                            await api.setFavorite(item.id, next);
                            ref.invalidate(homeFeedProvider);
                          },
                          icon: Icon(
                            isFav ? Icons.check_rounded : Icons.add_rounded,
                          ),
                          label: Text(isFav ? 'In My List' : 'My List'),
                        ),
                      if (showOfflineDownload)
                        OutlinedButton.icon(
                          onPressed: dlProgress != null
                              ? null
                              : () async {
                                  if (isDownloaded) {
                                    await ref
                                        .read(downloadsProvider.notifier)
                                        .deleteDownload(item.id);
                                  } else {
                                    try {
                                      await ref
                                          .read(downloadsProvider.notifier)
                                          .downloadItem(item);
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              'Downloaded "${item.name}" for offline viewing!',
                                            ),
                                          ),
                                        );
                                      }
                                    } catch (e) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                            content: Text('Download failed: $e'),
                                          ),
                                        );
                                      }
                                    }
                                  }
                                },
                          icon: Icon(
                            isDownloaded
                                ? Icons.download_done_rounded
                                : Icons.download_rounded,
                            color: isDownloaded ? NatColors.success : null,
                          ),
                          label: Text(
                            dlProgress != null
                                ? '${(dlProgress * 100).round()}%'
                                : (isDownloaded ? 'Downloaded' : 'Download'),
                          ),
                        ),
                      if (showAdminDelete)
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: NatColors.danger,
                            side: const BorderSide(color: NatColors.danger),
                          ),
                          onPressed: _deletingSpace
                              ? null
                              : () => _confirmDeleteSpace(
                                    context,
                                    arrApi,
                                    item,
                                  ),
                          icon: const Icon(Icons.delete_outline_rounded, size: 18),
                          label: Text(
                            _deletingSpace ? 'Removing...' : 'Free Up Space',
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Pre-Play Audio & Subtitle Track Selector (e.g., Korean audio + English subs)
                  if (!item.isSeries &&
                      (audioStreams.isNotEmpty || subStreams.isNotEmpty)) ...[
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        if (audioStreams.isNotEmpty)
                          _TrackChip(
                            icon: Icons.audiotrack_rounded,
                            label:
                                'Audio: ${_selectedAudioLang?.toUpperCase() ?? audioStreams.first.label}',
                            onTap: () => _pickPrePlayTrack(
                              context,
                              title: 'Select Audio Track',
                              streams: audioStreams,
                              onSelected: (lang) =>
                                  setState(() => _selectedAudioLang = lang),
                            ),
                          ),
                        if (subStreams.isNotEmpty)
                          _TrackChip(
                            icon: Icons.subtitles_outlined,
                            label:
                                'Subtitles: ${_selectedSubtitleLang == 'off' ? 'Off' : (_selectedSubtitleLang?.toUpperCase() ?? 'Auto')}',
                            onTap: () => _pickPrePlayTrack(
                              context,
                              title: 'Select Subtitles',
                              streams: subStreams,
                              includeOff: true,
                              onSelected: (lang) =>
                                  setState(() => _selectedSubtitleLang = lang),
                            ),
                          ),
                      ],
                    ),
                  ],

                  if (item.genres.isNotEmpty) ...[
                    const SizedBox(height: 14),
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
                    const SizedBox(height: 14),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 820),
                      child: Text(
                        item.overview!,
                        style: const TextStyle(
                          color: Color(0xFFD9DCE5),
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

          // Netflix TV Tabbed Sections: Episodes | More Like This | Cast & Crew
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(pad, 20, pad, 4),
              child: Builder(
                builder: (context) {
                  final effectiveTab =
                      _activeTab ?? (item.isSeries ? 'episodes' : 'more');
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Divider(color: NatColors.border, height: 1),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          if (item.isSeries)
                            _SeasonPill(
                              label: 'Episodes',
                              selected: effectiveTab == 'episodes',
                              onSelect: () =>
                                  setState(() => _activeTab = 'episodes'),
                            ),
                          _SeasonPill(
                            label: 'More Like This',
                            selected: effectiveTab == 'more',
                            onSelect: () => setState(() => _activeTab = 'more'),
                          ),
                          if (item.people.isNotEmpty)
                            _SeasonPill(
                              label: 'Cast & Crew',
                              selected: effectiveTab == 'cast',
                              onSelect: () =>
                                  setState(() => _activeTab = 'cast'),
                            ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ),

          // Tab 1: Seasons & Episodes (only mounted when Episodes tab is active)
          if (item.isSeries && (_activeTab ?? 'episodes') == 'episodes')
            _SeriesEpisodesSliver(
              seriesId: item.id,
              selectedSeasonId: _selectedSeasonId,
              horizontalPadding: pad,
              showDownload: !isTv,
              onSelectSeason: (id) => setState(() => _selectedSeasonId = id),
            ),

          // Tab 2: Cast & Crew (only mounted when Cast & Crew tab is active)
          if (item.people.isNotEmpty &&
              (_activeTab ?? (item.isSeries ? 'episodes' : 'more')) == 'cast')
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 18),
                child: SizedBox(
                  height: 156,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(
                      horizontal: pad,
                      vertical: 4,
                    ),
                    itemCount: item.people.take(20).length,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (context, index) {
                      final person = item.people[index];
                      return FocusableCard(
                        borderRadius: 12,
                        onTap: () =>
                            _showPersonFilmography(context, ref, person),
                        child: Container(
                          width: 92,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 6,
                          ),
                          child: Column(
                            children: [
                              CircleAvatar(
                                radius: 36,
                                backgroundColor: NatColors.surfaceElevated,
                                backgroundImage: person.primaryImageTag != null
                                    ? CachedNetworkImageProvider(
                                        api.primaryImageUrl(
                                          person.id,
                                          maxWidth: 200,
                                          tag: person.primaryImageTag,
                                        ),
                                      )
                                    : null,
                                child: person.primaryImageTag == null
                                    ? Text(
                                        person.name[0].toUpperCase(),
                                        style: const TextStyle(
                                          fontSize: 22,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      )
                                    : null,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                person.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (person.role != null &&
                                  person.role!.isNotEmpty)
                                Text(
                                  person.role!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 10,
                                    color: NatColors.textSecondary,
                                  ),
                                )
                              else
                                Text(
                                  person.type,
                                  maxLines: 1,
                                  style: const TextStyle(
                                    fontSize: 10,
                                    color: NatColors.textSecondary,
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

          // Tab 3: More Like This (Powered by Seerr/TMDB recommendations when available, Jellyfin fallback)
          if ((_activeTab ?? (item.isSeries ? 'episodes' : 'more')) == 'more')
            if (ref.watch(seerrApiProvider) != null && item.tmdbId != null)
              ref
                  .watch(
                    seerrRecommendationsProvider((
                      mediaType: item.isSeries ? 'tv' : 'movie',
                      tmdbId: item.tmdbId!,
                    )),
                  )
                  .when(
                    loading: () => const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                    ),
                    error: (_, _) =>
                        const SliverToBoxAdapter(child: SizedBox.shrink()),
                    data: (recs) {
                      if (recs.isEmpty) {
                        return SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: pad,
                              vertical: 20,
                            ),
                            child: const Text(
                              'No recommendations found yet.',
                              style: TextStyle(color: NatColors.textSecondary),
                            ),
                          ),
                        );
                      }
                      return SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 18),
                          child: MediaRow(
                            title: 'Recommended For You',
                            horizontalPadding: pad,
                            height: (posterW * 1.5) + 58,
                            itemCount: recs.length,
                            itemBuilder: (context, index) {
                              final rec = recs[index];
                              final badge =
                                  rec.status == SeerrMediaStatus.unknown
                                      ? 'Get It'
                                      : (rec.status ==
                                              SeerrMediaStatus.available
                                          ? 'Ready'
                                          : rec.status.label);
                              return MediaPosterCard(
                                width: posterW,
                                title: rec.title,
                                subtitle: [
                                  if (rec.year != null) rec.year!,
                                  rec.isTv ? 'TV' : 'Movie',
                                ].join(' · '),
                                imageUrl: rec.posterUrl,
                                statusBadge: badge,
                                statusColor:
                                    rec.status == SeerrMediaStatus.unknown
                                        ? NatColors.netflixRed
                                        : seerrStatusColor(rec.status),
                                onTap: () {
                                  if (rec.status.isPlayable &&
                                      (rec.jellyfinMediaId?.isNotEmpty ??
                                          false)) {
                                    Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => MediaDetailScreen(
                                          itemId: rec.jellyfinMediaId!,
                                        ),
                                      ),
                                    );
                                  } else {
                                    Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => SeerrDetailScreen(
                                          tmdbId: rec.tmdbId,
                                          mediaType: rec.mediaType,
                                          initialItem: rec,
                                        ),
                                      ),
                                    );
                                  }
                                },
                              );
                            },
                          ),
                        ),
                      );
                    },
                  )
            else
              similarAsync.when(
                loading: () => const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ),
                error: (_, _) =>
                    const SliverToBoxAdapter(child: SizedBox.shrink()),
                data: (similar) {
                  if (similar.isEmpty) {
                    return SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: pad,
                          vertical: 20,
                        ),
                        child: const Text(
                          'No similar titles found yet.',
                          style: TextStyle(color: NatColors.textSecondary),
                        ),
                      ),
                    );
                  }
                  return SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 18),
                      child: MediaRow(
                        title: 'Similar In Your Library',
                        horizontalPadding: pad,
                        height: (posterW * 1.5) + 58,
                        itemCount: similar.length,
                        itemBuilder: (context, index) {
                          final sim = similar[index];
                          return MediaPosterCard(
                            width: posterW,
                            title: sim.name,
                            subtitle: sim.displaySubtitle,
                            imageUrl: api.primaryImageUrl(
                              sim.id,
                              tag: sim.primaryImageTag,
                            ),
                            qualityBadges: sim.qualityBadges,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => MediaDetailScreen(
                                  itemId: sim.id,
                                  initialItem: sim,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  );
                },
              ),

          const SliverToBoxAdapter(child: SizedBox(height: 56)),
        ],
      ),
    );
  }

  Future<void> _pickPrePlayTrack(
    BuildContext context, {
    required String title,
    required List<JellyfinMediaStream> streams,
    required ValueChanged<String?> onSelected,
    bool includeOff = false,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: NatColors.surface,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (includeOff)
              ListTile(
                leading: const Icon(Icons.subtitles_off_outlined),
                title: const Text('Off'),
                onTap: () {
                  onSelected('off');
                  Navigator.pop(ctx);
                },
              ),
            ...streams.map(
              (s) => ListTile(
                leading: Icon(
                  includeOff
                      ? Icons.subtitles_outlined
                      : Icons.audiotrack_rounded,
                ),
                title: Text(s.label),
                subtitle: s.language != null ? Text(s.language!.toUpperCase()) : null,
                onTap: () {
                  onSelected(s.language ?? s.title ?? s.label);
                  Navigator.pop(ctx);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showPersonFilmography(
    BuildContext context,
    WidgetRef ref,
    JellyfinPerson person,
  ) async {
    final api = ref.read(jellyfinApiProvider);
    if (api == null) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: NatColors.surface,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.55,
        maxChildSize: 0.85,
        builder: (_, controller) => Consumer(
          builder: (context, ref, _) {
            final itemsAsync = ref.watch(personItemsProvider(person.id));
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    '${person.name} — In Your Library',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Expanded(
                  child: itemsAsync.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (e, _) => Center(child: Text('Error: $e')),
                    data: (items) {
                      if (items.isEmpty) {
                        return const Center(
                          child: Text(
                            'No other titles in your library yet.',
                            style: TextStyle(color: NatColors.textSecondary),
                          ),
                        );
                      }
                      return ListView.separated(
                        controller: controller,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final it = items[index];
                          return ListTile(
                            leading: ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: CachedNetworkImage(
                                imageUrl: api.primaryImageUrl(
                                  it.id,
                                  maxWidth: 160,
                                  tag: it.primaryImageTag,
                                ),
                                width: 42,
                                height: 62,
                                fit: BoxFit.cover,
                              ),
                            ),
                            title: Text(it.name),
                            subtitle: Text(it.displaySubtitle),
                            onTap: () {
                              Navigator.pop(ctx);
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => MediaDetailScreen(
                                    itemId: it.id,
                                    initialItem: it,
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
      ),
    );
  }

  Future<void> _confirmDeleteSpace(
    BuildContext context,
    ArrApi arrApi,
    JellyfinItem item,
  ) async {
    final jfApi = ref.read(jellyfinApiProvider);
    final seasons = item.isSeries
        ? (ref.read(seriesSeasonsProvider(item.id)).asData?.value ??
            const <JellyfinItem>[])
        : const <JellyfinItem>[];
    // List every real, available season (skip missing/virtual seasons & Specials)
    final deletableSeasons = seasons
        .where((s) => s.isAvailable && (s.indexNumber ?? 1) > 0)
        .toList();

    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: NatColors.surface,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Text(
                'Free Up Space — ${item.name}',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const Divider(height: 1, color: NatColors.border),
            if (item.isSeries)
              ...deletableSeasons.asMap().entries.map((entry) {
                final idx = entry.key;
                final s = entry.value;
                final sNum = s.indexNumber ?? 1;
                return ListTile(
                  autofocus: idx == 0,
                  leading: const Icon(
                    Icons.auto_delete_outlined,
                    color: NatColors.warning,
                  ),
                  title: Text('Delete ${s.name} Only (Keep Monitored)'),
                  subtitle: const Text(
                    'Deletes this season\'s files & unmonitors it; show stays monitored for future seasons.',
                  ),
                  onTap: () => Navigator.pop(ctx, 'season:$sNum:${s.name}'),
                );
              }),
            if (item.isSeries)
              ListTile(
                autofocus: deletableSeasons.isEmpty,
                leading: const Icon(
                  Icons.cleaning_services_rounded,
                  color: NatColors.warning,
                ),
                title: const Text(
                  'Delete All Downloaded Episodes (Keep Monitored)',
                ),
                subtitle: const Text(
                  'Frees up space now, but Sonarr will still auto-download upcoming new seasons.',
                ),
                onTap: () => Navigator.pop(ctx, 'all_keep'),
              ),
            ListTile(
              autofocus: !item.isSeries,
              leading: const Icon(
                Icons.delete_forever_rounded,
                color: NatColors.danger,
              ),
              title: Text(
                item.isSeries
                    ? 'Delete Whole Show & Unmonitor'
                    : 'Delete Movie & Unmonitor',
                style: const TextStyle(color: NatColors.danger),
              ),
              subtitle: Text(
                'Removes files from disk and deletes from ${item.isSeries ? 'Sonarr' : 'Radarr'}.',
              ),
              onTap: () => Navigator.pop(ctx, 'delete_all'),
            ),
          ],
        ),
      ),
    );

    if (choice == null) return;
    setState(() => _deletingSpace = true);
    try {
      var message = '';
      var shouldPop = false;

      if (choice.startsWith('season:')) {
        final parts = choice.split(':');
        final seasonNum = int.tryParse(parts[1]) ?? 1;
        final seasonName = parts.length > 2 ? parts.sublist(2).join(':') : 'Season $seasonNum';
        final count = await arrApi.deleteSeasonKeepShowMonitored(
          tmdbId: item.tmdbId,
          title: item.name,
          seasonNumber: seasonNum,
        );
        message = count >= 0
            ? 'Deleted $count file(s) from $seasonName. Show stays monitored for future seasons!'
            : 'Could not find "${item.name}" in Sonarr.';
      } else if (choice == 'all_keep') {
        final count = await arrApi.deleteAllEpisodesKeepShowMonitored(
          tmdbId: item.tmdbId,
          title: item.name,
        );
        message = count >= 0
            ? 'Deleted $count episode file(s). "${item.name}" stays monitored for future seasons!'
            : 'Could not find "${item.name}" in Sonarr.';
        shouldPop = count > 0;
      } else if (choice == 'delete_all') {
        final ok = item.isSeries
            ? await arrApi.deleteAndUnmonitorSeriesByTmdb(
                item.tmdbId ?? 0,
                title: item.name,
              )
            : await arrApi.deleteAndUnmonitorMovieByTmdb(
                item.tmdbId ?? 0,
                title: item.name,
              );
        message = ok
            ? 'Removed "${item.name}" and freed up space!'
            : 'Could not find "${item.name}" in ${item.isSeries ? 'Sonarr' : 'Radarr'}.';
        shouldPop = ok;
      }

      // Immediately trigger Jellyfin library scan & staged UI refreshes (+3s, +8s, +16s)
      await jfApi?.triggerLibraryRefresh();
      ref.read(jellyfinRealtimeProvider).schedulePostMutationRefresh();
      ref.invalidate(seriesSeasonsProvider(item.id));

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
        if (shouldPop) {
          Navigator.of(context).pop();
        }
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Delete failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _deletingSpace = false);
    }
  }
}

class _TrackChip extends StatefulWidget {
  const _TrackChip({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  State<_TrackChip> createState() => _TrackChipState();
}

class _TrackChipState extends State<_TrackChip> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select ||
                event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
          widget.onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _focused ? 1.05 : 1.0,
          duration: const Duration(milliseconds: 120),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: _focused
                  ? Colors.white.withValues(alpha: 0.2)
                  : NatColors.surfaceElevated,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: _focused ? Colors.white : NatColors.border,
                width: _focused ? 2.5 : 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  widget.icon,
                  size: 16,
                  color: _focused ? Colors.white : NatColors.textSecondary,
                ),
                const SizedBox(width: 6),
                Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: _focused ? Colors.white : NatColors.textPrimary,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.arrow_drop_down_rounded,
                  size: 18,
                  color: _focused ? Colors.white : NatColors.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SeriesEpisodesSliver extends ConsumerStatefulWidget {
  const _SeriesEpisodesSliver({
    required this.seriesId,
    required this.selectedSeasonId,
    required this.horizontalPadding,
    required this.showDownload,
    required this.onSelectSeason,
  });

  final String seriesId;
  final String? selectedSeasonId;
  final double horizontalPadding;
  final bool showDownload;
  final ValueChanged<String> onSelectSeason;

  @override
  ConsumerState<_SeriesEpisodesSliver> createState() =>
      _SeriesEpisodesSliverState();
}

class _SeriesEpisodesSliverState extends ConsumerState<_SeriesEpisodesSliver> {
  final FocusNode _firstEpisodeFocus = FocusNode(debugLabel: 'FirstEpisode');

  @override
  void dispose() {
    _firstEpisodeFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final api = ref.watch(jellyfinApiProvider);
    final seasonsAsync = ref.watch(seriesSeasonsProvider(widget.seriesId));
    final downloads = ref.watch(downloadsProvider);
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
          padding: EdgeInsets.all(widget.horizontalPadding),
          child: Text('Error loading seasons: $err'),
        ),
      ),
      data: (seasons) {
        if (seasons.isEmpty) {
          return const SliverToBoxAdapter(child: SizedBox.shrink());
        }
        final defaultSeason = seasons.firstWhere(
          (s) => s.isAvailable && (s.indexNumber ?? 1) > 0,
          orElse: () => seasons.firstWhere(
            (s) => (s.indexNumber ?? 1) > 0,
            orElse: () => seasons.first,
          ),
        );
        final activeSeasonId = widget.selectedSeasonId ?? defaultSeason.id;
        final episodesAsync = ref.watch(
          seasonEpisodesProvider((
            seriesId: widget.seriesId,
            seasonId: activeSeasonId,
          )),
        );

        return SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              widget.horizontalPadding,
              18,
              widget.horizontalPadding,
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 48,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    itemCount: seasons.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (context, index) {
                      final season = seasons[index];
                      return _SeasonPill(
                        label: season.name,
                        selected: season.id == activeSeasonId,
                        available: season.isAvailable,
                        onSelect: () => widget.onSelectSeason(season.id),
                        onDown: () {
                          if (_firstEpisodeFocus.canRequestFocus) {
                            _firstEpisodeFocus.requestFocus();
                            return true;
                          }
                          return false;
                        },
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
                        final isMissing = ep.isMissing;
                        final isDl = downloads.isDownloaded(ep.id);
                        final dlPct = downloads.progressFor(ep.id);
                        return FocusableCard(
                          focusNode: index == 0 ? _firstEpisodeFocus : null,
                          onTap: () {
                            if (isMissing) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    '${ep.episodeCode ?? ep.name} is not downloaded on your server.',
                                  ),
                                ),
                              );
                              return;
                            }
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => PlayerScreen(
                                  item: ep,
                                  offlineDownload: downloads.findById(ep.id),
                                ),
                              ),
                            );
                          },
                          child: Opacity(
                            opacity: isMissing ? 0.5 : 1.0,
                            child: Container(
                              color: NatColors.surface,
                              padding: const EdgeInsets.all(10),
                              child: Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: SizedBox(
                                      width: 136,
                                      height: 78,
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
                                          if (ep.progressFraction > 0.01 &&
                                              !isMissing)
                                            Positioned(
                                              left: 0,
                                              right: 0,
                                              bottom: 0,
                                              child: LinearProgressIndicator(
                                                value: ep.progressFraction,
                                                minHeight: 3,
                                                color: NatColors.netflixRed,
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
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                '${ep.episodeCode ?? ''} · ${ep.name}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 14,
                                                ),
                                              ),
                                            ),
                                            if (isMissing)
                                              Container(
                                                margin: const EdgeInsets.only(
                                                  left: 8,
                                                ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 7,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: NatColors.surfaceElevated,
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                  border: Border.all(
                                                    color: NatColors.border,
                                                  ),
                                                ),
                                                child: const Text(
                                                  'Missing',
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w700,
                                                    color:
                                                        NatColors.textSecondary,
                                                  ),
                                                ),
                                              ),
                                          ],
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
                                  if (widget.showDownload && !isMissing)
                                    IconButton(
                                      tooltip: isDl ? 'Downloaded' : 'Download',
                                      icon: dlPct != null
                                          ? SizedBox(
                                              width: 20,
                                              height: 20,
                                              child: CircularProgressIndicator(
                                                value: dlPct,
                                                strokeWidth: 2,
                                              ),
                                            )
                                          : Icon(
                                              isDl
                                                  ? Icons.download_done_rounded
                                                  : Icons.download_outlined,
                                              color: isDl
                                                  ? NatColors.success
                                                  : NatColors.textSecondary,
                                            ),
                                      onPressed: dlPct != null
                                          ? null
                                          : () {
                                              if (!isDl) {
                                                ref
                                                    .read(downloadsProvider
                                                        .notifier)
                                                    .downloadItem(ep);
                                              }
                                            },
                                    ),
                                  if (!isMissing)
                                    const Icon(
                                      Icons.play_circle_outline_rounded,
                                      color: Colors.white,
                                      size: 28,
                                    )
                                  else
                                    const Icon(
                                      Icons.cloud_off_rounded,
                                      color: NatColors.textSecondary,
                                      size: 22,
                                    ),
                                ],
                              ),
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

class _SeasonPill extends StatefulWidget {
  const _SeasonPill({
    required this.label,
    required this.selected,
    required this.onSelect,
    this.available,
    this.onDown,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelect;
  final bool? available;
  final bool Function()? onDown;

  @override
  State<_SeasonPill> createState() => _SeasonPillState();
}

class _SeasonPillState extends State<_SeasonPill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final isUnavailable = widget.available == false;
    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final key = event.logicalKey;
        if (key == LogicalKeyboardKey.select ||
            key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.gameButtonA) {
          widget.onSelect();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowDown && widget.onDown != null) {
          if (widget.onDown!()) return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onSelect,
        child: AnimatedScale(
          scale: _focused ? 1.05 : 1.0,
          duration: const Duration(milliseconds: 120),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: _focused
                  ? Colors.white.withValues(alpha: 0.16)
                  : NatColors.surfaceElevated,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: _focused ? Colors.white : NatColors.border,
                width: _focused ? 2.5 : 1,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.available != null)
                      Container(
                        width: 7,
                        height: 7,
                        margin: const EdgeInsets.only(right: 6),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: widget.available!
                              ? NatColors.success
                              : NatColors.textSecondary.withValues(alpha: 0.4),
                        ),
                      ),
                    Text(
                      widget.label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight:
                            widget.selected ? FontWeight.w800 : FontWeight.w600,
                        color: widget.selected || _focused
                            ? Colors.white
                            : (isUnavailable
                                ? NatColors.textSecondary.withValues(alpha: 0.55)
                                : NatColors.textSecondary),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  height: 2.5,
                  width: widget.selected ? 28 : 0,
                  decoration: BoxDecoration(
                    color: NatColors.netflixRed,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

