import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/device_layout.dart';
import '../../app/theme.dart';
import '../../core/models/seerr_models.dart';
import '../../core/providers/jellyfin_providers.dart';
import '../../core/providers/seerr_providers.dart';
import '../../core/providers/session_provider.dart';
import '../../widgets/focusable_card.dart';
import '../detail/media_detail_screen.dart';
import 'discover_screen.dart';

class SeerrDetailScreen extends ConsumerStatefulWidget {
  const SeerrDetailScreen({
    super.key,
    required this.tmdbId,
    required this.mediaType,
    this.initialItem,
  });

  final int tmdbId;
  final String mediaType;
  final SeerrMediaItem? initialItem;

  @override
  ConsumerState<SeerrDetailScreen> createState() => _SeerrDetailScreenState();
}

class _SeerrDetailScreenState extends ConsumerState<SeerrDetailScreen> {
  final Set<int> _selectedSeasons = {};
  int? _previewSeasonNumber;
  bool _requesting = false;
  bool _request4k = false;
  String? _liveJellyfinId;
  bool _checkedLiveLibrary = false;

  Future<void> _checkLiveJellyfin(SeerrMediaItem item) async {
    if (_checkedLiveLibrary) return;
    _checkedLiveLibrary = true;
    if (item.jellyfinMediaId != null && item.jellyfinMediaId!.isNotEmpty) {
      return;
    }
    final jfApi = ref.read(jellyfinApiProvider);
    if (jfApi == null) return;
    final found = await jfApi.findInLibrary(
      title: item.title,
      tmdbId: item.tmdbId,
      isTv: item.isTv,
    );
    if (found != null && mounted) {
      setState(() => _liveJellyfinId = found.id);
    }
  }

  Future<void> _submitRequest(SeerrMediaDetail detail) async {
    final seerrApi = ref.read(seerrApiProvider);
    if (seerrApi == null) return;

    setState(() => _requesting = true);
    try {
      await seerrApi.createRequest(
        mediaType: widget.mediaType,
        tmdbId: widget.tmdbId,
        seasons: widget.mediaType == 'tv'
            ? (_selectedSeasons.isEmpty
                ? detail.seasons
                    .where((s) => s.status == SeerrMediaStatus.unknown)
                    .map((s) => s.seasonNumber)
                    .toList()
                : (_selectedSeasons.toList()..sort()))
            : null,
        is4k: _request4k,
      );

      ref.invalidate(
        seerrDetailProvider((
          tmdbId: widget.tmdbId,
          mediaType: widget.mediaType,
        )),
      );
      ref.invalidate(seerrDiscoverProvider);
      ref.invalidate(seerrRequestsProvider);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Got it! "${detail.item.title}" is on the way—check My Requests for progress.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Request failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _requesting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(sessionProvider).asData?.value;
    final detailAsync = ref.watch(
      seerrDetailProvider((
        tmdbId: widget.tmdbId,
        mediaType: widget.mediaType,
      )),
    );
    final isTv = DeviceLayout.isTv(context, forceTvMode: config?.forceTvMode);
    final pad = DeviceLayout.horizontalPadding(
      context,
      forceTvMode: config?.forceTvMode,
    );

    final detail = detailAsync.asData?.value;
    final item = detail?.item ?? widget.initialItem;
    if (item == null) {
      return const Scaffold(
        backgroundColor: NatColors.background,
        body: Center(child: CircularProgressIndicator()),
      );
    }

    _checkLiveJellyfin(item);
    final effectiveJellyfinId =
        (item.jellyfinMediaId?.isNotEmpty ?? false)
            ? item.jellyfinMediaId
            : _liveJellyfinId;
    final canPlayInJellyfin = effectiveJellyfinId != null;

    // Cross-check live Jellyfin seasons so deleted seasons (e.g. removed from
    // Sonarr/Jellyfin) don't falsely display Seerr's stale "Available" badge.
    Set<int>? liveAvailableSeasons;
    if (canPlayInJellyfin && item.isTv) {
      final jfSeasons =
          ref.watch(seriesSeasonsProvider(effectiveJellyfinId)).asData?.value;
      if (jfSeasons != null) {
        liveAvailableSeasons = jfSeasons
            .where((s) => !s.isMissing && s.indexNumber != null)
            .map((s) => s.indexNumber!)
            .toSet();
      }
    }

    final activePreviewSeason = _previewSeasonNumber ??
        (detail != null && detail.seasons.isNotEmpty
            ? detail.seasons.first.seasonNumber
            : null);

    final showRequestButton = detail != null &&
        (item.status == SeerrMediaStatus.unknown ||
            _selectedSeasons.isNotEmpty ||
            (item.isTv && item.status != SeerrMediaStatus.available));

    return Scaffold(
      backgroundColor: NatColors.background,
      extendBodyBehindAppBar: !isTv,
      appBar: isTv ? null : AppBar(backgroundColor: Colors.transparent),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: SizedBox(
              height: isTv ? 380 : 330,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (item.backdropUrl != null)
                    CachedNetworkImage(
                      imageUrl: item.backdropUrl!,
                      fit: BoxFit.cover,
                      fadeInDuration: const Duration(milliseconds: 260),
                      placeholder: (_, _) =>
                          Container(color: NatColors.background),
                      errorWidget: (_, _, _) =>
                          Container(color: NatColors.background),
                    )
                  else
                    Container(color: NatColors.background),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0x550A0A0A),
                          Color(0xAA141414),
                          NatColors.background,
                        ],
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
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: seerrStatusColor(item.status)
                                .withValues(alpha: 0.9),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            item.status == SeerrMediaStatus.unknown
                                ? 'Not in Library'
                                : item.status.label,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          item.title,
                          style: TextStyle(
                            fontSize: isTv ? 34 : 26,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 12,
                          children: [
                            if (item.year != null)
                              Text(
                                item.year!,
                                style: const TextStyle(
                                  color: NatColors.textSecondary,
                                ),
                              ),
                            Text(
                              item.isTv ? 'TV Series' : 'Movie',
                              style: const TextStyle(
                                color: NatColors.textSecondary,
                              ),
                            ),
                            if (item.voteAverage != null &&
                                item.voteAverage! > 0)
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
                                    item.voteAverage!.toStringAsFixed(1),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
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

          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: pad, vertical: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    children: [
                      if (canPlayInJellyfin)
                        FilledButton.icon(
                          autofocus: isTv,
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => MediaDetailScreen(
                                itemId: effectiveJellyfinId,
                              ),
                            ),
                          ),
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: const Text('Watch Now'),
                        ),
                      if (showRequestButton)
                        FilledButton.icon(
                          autofocus: isTv && !canPlayInJellyfin,
                          style: FilledButton.styleFrom(
                            backgroundColor: NatColors.netflixRed,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: _requesting
                              ? null
                              : () => _submitRequest(detail),
                          icon: _requesting
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.add_circle_outline_rounded),
                          label: Text(
                            item.isTv
                                ? (_selectedSeasons.isEmpty
                                    ? 'Get This Show'
                                    : 'Get ${_selectedSeasons.length} Selected Season(s)')
                                : 'Get This Movie',
                          ),
                        ),
                    ],
                  ),
                  if ((config?.adminMode ?? false) &&
                      (item.status != SeerrMediaStatus.available ||
                          _selectedSeasons.isNotEmpty)) ...[
                    const SizedBox(height: 12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Request in 4K (Admin)'),
                      value: _request4k,
                      onChanged: (v) => setState(() => _request4k = v),
                    ),
                  ],
                  if (detail != null && detail.genres.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: detail.genres
                          .map(
                            (g) => Chip(
                              label: Text(g),
                              visualDensity: VisualDensity.compact,
                            ),
                          )
                          .toList(),
                    ),
                  ],
                  if (item.overview != null && item.overview!.isNotEmpty) ...[
                    const SizedBox(height: 14),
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
                  if (detail != null &&
                      item.isTv &&
                      detail.seasons.isNotEmpty) ...[
                    const SizedBox(height: 22),
                    const Text(
                      'Select Seasons to Request (Press Down to Preview Episodes)',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: detail.seasons.map((season) {
                        // Override Seerr's stale "Available" badge when live
                        // Jellyfin confirms that season has no files on disk.
                        final effectiveStatus = (liveAvailableSeasons != null &&
                                (season.status == SeerrMediaStatus.available ||
                                    season.status ==
                                        SeerrMediaStatus.partiallyAvailable))
                            ? (liveAvailableSeasons.contains(season.seasonNumber)
                                ? SeerrMediaStatus.available
                                : SeerrMediaStatus.unknown)
                            : season.status;
                        final alreadyHandled =
                            effectiveStatus != SeerrMediaStatus.unknown;
                        final selected =
                            _selectedSeasons.contains(season.seasonNumber);
                        return Focus(
                          skipTraversal: true,
                          onFocusChange: (focused) {
                            if (focused &&
                                _previewSeasonNumber != season.seasonNumber) {
                              setState(
                                () =>
                                    _previewSeasonNumber = season.seasonNumber,
                              );
                            }
                          },
                          child: FilterChip(
                            label: Text(
                              'Season ${season.seasonNumber} (${season.episodeCount} ep)'
                              '${alreadyHandled ? ' · ${effectiveStatus.label}' : ''}',
                            ),
                            selected: selected,
                            onSelected: (isSel) {
                              setState(() {
                                _previewSeasonNumber = season.seasonNumber;
                                if (isSel) {
                                  _selectedSeasons.add(season.seasonNumber);
                                } else {
                                  _selectedSeasons.remove(season.seasonNumber);
                                }
                              });
                            },
                          ),
                        );
                      }).toList(),
                    ),
                    if (activePreviewSeason != null) ...[
                      const SizedBox(height: 20),
                      _SeerrSeasonEpisodesPreview(
                        tmdbId: widget.tmdbId,
                        seasonNumber: activePreviewSeason,
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),

          const SliverToBoxAdapter(child: SizedBox(height: 48)),
        ],
      ),
    );
  }
}

class _SeerrSeasonEpisodesPreview extends ConsumerWidget {
  const _SeerrSeasonEpisodesPreview({
    required this.tmdbId,
    required this.seasonNumber,
  });

  final int tmdbId;
  final int seasonNumber;

  void _showEpisodeSummaryDialog(BuildContext context, SeerrEpisode ep) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NatColors.surfaceElevated,
        title: Text('${ep.code} · ${ep.name}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (ep.stillUrl != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: CachedNetworkImage(
                      imageUrl: ep.stillUrl!,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (ep.airDate != null && ep.airDate!.isNotEmpty) ...[
                Text(
                  'Aired ${ep.airDate!}',
                  style: const TextStyle(
                    color: NatColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Text(
                (ep.overview != null && ep.overview!.isNotEmpty)
                    ? ep.overview!
                    : 'No episode summary available yet.',
                style: const TextStyle(
                  color: Color(0xFFD5DCEB),
                  fontSize: 14,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final epsAsync = ref.watch(
      seerrSeasonEpisodesProvider((tmdbId: tmdbId, seasonNumber: seasonNumber)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Season $seasonNumber Episodes',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        epsAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (_, _) => const SizedBox.shrink(),
          data: (episodes) {
            if (episodes.isEmpty) {
              return const Text(
                'Episode details are not available yet.',
                style: TextStyle(color: NatColors.textSecondary, fontSize: 13),
              );
            }
            return ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: episodes.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final ep = episodes[index];
                // Wrapped in FocusableCard so Fire TV D-pad Down scrolls
                // cleanly from the Season chips directly into Episode 1..N!
                return FocusableCard(
                  borderRadius: 10,
                  onTap: () => _showEpisodeSummaryDialog(context, ep),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: NatColors.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: NatColors.border),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: SizedBox(
                            width: 148,
                            height: 84,
                            child: ep.stillUrl != null
                                ? CachedNetworkImage(
                                    imageUrl: ep.stillUrl!,
                                    fit: BoxFit.cover,
                                    placeholder: (_, _) => Container(
                                      color: NatColors.surfaceElevated,
                                    ),
                                    errorWidget: (_, _, _) => Container(
                                      color: NatColors.surfaceElevated,
                                      child: const Icon(Icons.tv_rounded),
                                    ),
                                  )
                                : Container(
                                    color: NatColors.surfaceElevated,
                                    child: const Icon(Icons.tv_rounded),
                                  ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${ep.code} · ${ep.name}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                ),
                              ),
                              if (ep.airDate != null && ep.airDate!.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    ep.airDate!,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: NatColors.textSecondary,
                                    ),
                                  ),
                                ),
                              if (ep.overview != null &&
                                  ep.overview!.isNotEmpty) ...[
                                const SizedBox(height: 5),
                                Text(
                                  ep.overview!,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: NatColors.textSecondary,
                                    fontSize: 12.5,
                                    height: 1.38,
                                  ),
                                ),
                              ],
                            ],
                          ),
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
    );
  }
}
