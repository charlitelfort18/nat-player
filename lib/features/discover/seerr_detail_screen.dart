import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/device_layout.dart';
import '../../app/theme.dart';
import '../../core/models/seerr_models.dart';
import '../../core/providers/seerr_providers.dart';
import '../../core/providers/session_provider.dart';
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
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    _checkLiveJellyfin(item);
    final effectiveJellyfinId =
        (item.jellyfinMediaId?.isNotEmpty ?? false)
            ? item.jellyfinMediaId
            : _liveJellyfinId;
    final canPlayInJellyfin = effectiveJellyfinId != null;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(backgroundColor: Colors.transparent),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: SizedBox(
              height: isTv ? 400 : 330,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (item.backdropUrl != null)
                    CachedNetworkImage(
                      imageUrl: item.backdropUrl!,
                      fit: BoxFit.cover,
                      errorWidget: (_, _, _) => Container(color: NatColors.surface),
                    )
                  else
                    Container(color: NatColors.surface),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0x440A0C12),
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
                      if (detail != null &&
                          (item.status == SeerrMediaStatus.unknown ||
                              (item.isTv &&
                                  item.status != SeerrMediaStatus.available)))
                        FilledButton.icon(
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
                      item.status != SeerrMediaStatus.available) ...[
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
                      'Select Seasons to Request',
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
                        final alreadyHandled =
                            season.status != SeerrMediaStatus.unknown;
                        final selected =
                            _selectedSeasons.contains(season.seasonNumber);
                        return FilterChip(
                          label: Text(
                            '${season.name} (${season.episodeCount} ep)'
                            '${alreadyHandled ? ' · ${season.status.label}' : ''}',
                          ),
                          selected: selected,
                          onSelected: alreadyHandled
                              ? null
                              : (isSel) {
                                  setState(() {
                                    if (isSel) {
                                      _selectedSeasons.add(season.seasonNumber);
                                    } else {
                                      _selectedSeasons
                                          .remove(season.seasonNumber);
                                    }
                                  });
                                },
                        );
                      }).toList(),
                    ),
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
