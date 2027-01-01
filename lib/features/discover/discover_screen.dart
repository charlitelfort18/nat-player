import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/device_layout.dart';
import '../../app/theme.dart';
import '../../core/models/seerr_models.dart';
import '../../core/providers/seerr_providers.dart';
import '../../core/providers/session_provider.dart';
import '../../core/services/arr_api.dart';
import '../../widgets/media_poster_card.dart';
import '../../widgets/media_row.dart';
import 'requests_screen.dart';
import 'seerr_detail_screen.dart';

class _GenreDef {
  const _GenreDef(
    this.label,
    this.movieId,
    this.tvId, {
    this.isTrending = false,
  });
  final String label;
  final int movieId;
  final int tvId;
  final bool isTrending;
}

class DiscoverScreen extends ConsumerStatefulWidget {
  const DiscoverScreen({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  ConsumerState<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends ConsumerState<DiscoverScreen> {
  static const _genres = <_GenreDef>[
    _GenreDef('Trending', -1, -1, isTrending: true),
    _GenreDef('Action', 28, 10759),
    _GenreDef('Comedy', 35, 35),
    _GenreDef('Drama', 18, 18),
    _GenreDef('Sci-Fi', 878, 10765),
    _GenreDef('Thriller', 53, 9648),
    _GenreDef('Crime', 80, 80),
    _GenreDef('Animation', 16, 16),
    _GenreDef('Horror', 27, 9648),
    _GenreDef('Romance', 10749, 10749),
    _GenreDef('Documentary', 99, 99),
  ];

  _GenreDef? _selectedGenre;
  String _genreMediaType = 'movie'; // 'movie' or 'tv'
  String _trendingMediaType = 'all'; // 'all', 'movie', or 'tv'

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(sessionProvider).asData?.value;
    final seerrApi = ref.watch(seerrApiProvider);
    final queueCount = ref.watch(arrQueueProvider).asData?.value.length ?? 0;
    final pad = DeviceLayout.horizontalPadding(
      context,
      forceTvMode: config?.forceTvMode,
    );
    final posterW = DeviceLayout.posterWidth(
      context,
      forceTvMode: config?.forceTvMode,
    );

    if (seerrApi == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('New & Hot')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.local_fire_department_rounded,
                    size: 56,
                    color: NatColors.netflixRed,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Browse & Request New Titles',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Connect your request server in Settings to browse trending movies & shows and request them with one tap.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: NatColors.textSecondary, height: 1.4),
                  ),
                  const SizedBox(height: 20),
                  if (widget.onOpenSettings != null)
                    FilledButton.icon(
                      onPressed: widget.onOpenSettings,
                      icon: const Icon(Icons.settings_outlined),
                      label: const Text('Open Settings'),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final discoverAsync = ref.watch(seerrDiscoverProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('New & Hot'),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const RequestsScreen()),
            ),
            icon: const Icon(Icons.inbox_rounded, size: 18),
            label: Text(
              queueCount > 0 ? 'My Requests ($queueCount)' : 'My Requests',
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          // Netflix-style Genre / Category Strip
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: pad, vertical: 4),
              children: [
                ChoiceChip(
                  label: const Text('All'),
                  selected: _selectedGenre == null,
                  onSelected: (_) => setState(() => _selectedGenre = null),
                ),
                const SizedBox(width: 8),
                ..._genres.map(
                  (g) => Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(g.label),
                      selected: _selectedGenre?.label == g.label,
                      onSelected: (_) => setState(() => _selectedGenre = g),
                    ),
                  ),
                ),
              ],
            ),
          ),

          if (_selectedGenre != null) ...[
            Padding(
              padding: EdgeInsets.fromLTRB(pad, 6, pad, 6),
              child: Row(
                children: [
                  if (_selectedGenre!.isTrending)
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'all', label: Text('All')),
                        ButtonSegment(value: 'movie', label: Text('Movies')),
                        ButtonSegment(value: 'tv', label: Text('TV Shows')),
                      ],
                      selected: {_trendingMediaType},
                      onSelectionChanged: (s) =>
                          setState(() => _trendingMediaType = s.first),
                    )
                  else
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'movie', label: Text('Movies')),
                        ButtonSegment(value: 'tv', label: Text('TV Shows')),
                      ],
                      selected: {_genreMediaType},
                      onSelectionChanged: (s) =>
                          setState(() => _genreMediaType = s.first),
                    ),
                ],
              ),
            ),
            Expanded(
              child: _GenreGrid(
                genreId: _genreMediaType == 'tv'
                    ? _selectedGenre!.tvId
                    : _selectedGenre!.movieId,
                mediaType: _selectedGenre!.isTrending
                    ? _trendingMediaType
                    : _genreMediaType,
                isTrending: _selectedGenre!.isTrending,
                pad: pad,
                forceTvMode: config?.forceTvMode,
              ),
            ),
          ] else
            Expanded(
              child: discoverAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (err, _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.error_outline,
                          size: 44,
                          color: NatColors.danger,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Could not load trending titles:\n$err',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: () => ref.invalidate(seerrDiscoverProvider),
                          child: const Text('Try Again'),
                        ),
                      ],
                    ),
                  ),
                ),
                data: (data) {
                  return RefreshIndicator(
                    color: NatColors.netflixRed,
                    onRefresh: () async =>
                        ref.invalidate(seerrDiscoverProvider),
                    child: ListView(
                      padding: const EdgeInsets.only(top: 10, bottom: 48),
                      children: [
                        _buildRow(
                          context,
                          'Trending Now',
                          data.trending,
                          posterW,
                          pad,
                        ),
                        const SizedBox(height: 22),
                        _buildRow(
                          context,
                          'Popular Movies',
                          data.movies,
                          posterW,
                          pad,
                        ),
                        const SizedBox(height: 22),
                        _buildRow(
                          context,
                          'Popular TV Shows',
                          data.tv,
                          posterW,
                          pad,
                        ),
                        const SizedBox(height: 22),
                        _buildRow(
                          context,
                          'Coming Soon',
                          data.upcoming,
                          posterW,
                          pad,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRow(
    BuildContext context,
    String title,
    List<SeerrMediaItem> items,
    double posterW,
    double pad,
  ) {
    return MediaRow(
      title: title,
      horizontalPadding: pad,
      height: (posterW * 1.5) + 58,
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return _buildSeerrCard(context, item, posterW);
      },
    );
  }
}

class _GenreGrid extends ConsumerStatefulWidget {
  const _GenreGrid({
    required this.genreId,
    required this.mediaType,
    required this.pad,
    this.isTrending = false,
    this.forceTvMode,
  });

  final int genreId;
  final String mediaType;
  final bool isTrending;
  final double pad;
  final bool? forceTvMode;

  @override
  ConsumerState<_GenreGrid> createState() => _GenreGridState();
}

class _GenreGridState extends ConsumerState<_GenreGrid> {
  final _scrollCtrl = ScrollController();
  final List<SeerrMediaItem> _items = [];
  int _page = 1;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _loadInitial();
  }

  @override
  void didUpdateWidget(covariant _GenreGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.genreId != widget.genreId ||
        oldWidget.mediaType != widget.mediaType ||
        oldWidget.isTrending != widget.isTrending) {
      _loadInitial();
    }
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollCtrl.position.pixels >=
            _scrollCtrl.position.maxScrollExtent - 320 &&
        !_loadingMore &&
        _hasMore) {
      _loadMore();
    }
  }

  Future<List<SeerrMediaItem>> _fetchPage(int page) async {
    final api = ref.read(seerrApiProvider);
    if (api == null) return const [];
    if (widget.isTrending) {
      switch (widget.mediaType) {
        case 'movie':
          return api.getDiscoverMovies(page: page);
        case 'tv':
          return api.getDiscoverTv(page: page);
        default:
          return api.getTrending(page: page);
      }
    }
    return api.getByGenre(
      mediaType: widget.mediaType,
      genreId: widget.genreId,
      page: page,
    );
  }

  Future<void> _loadInitial() async {
    setState(() {
      _loading = true;
      _error = null;
      _page = 1;
      _hasMore = true;
      _items.clear();
    });
    if (ref.read(seerrApiProvider) == null) return;
    try {
      final batch = await _fetchPage(1);
      if (!mounted) return;
      setState(() {
        _items.addAll(batch);
        _loading = false;
        _hasMore = batch.length >= 15;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '$e';
        });
      }
    }
  }

  Future<void> _loadMore() async {
    if (ref.read(seerrApiProvider) == null) return;
    setState(() => _loadingMore = true);
    try {
      final nextPage = _page + 1;
      final batch = await _fetchPage(nextPage);
      if (!mounted) return;
      setState(() {
        _page = nextPage;
        _items.addAll(batch);
        _loadingMore = false;
        _hasMore = batch.length >= 15;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cols = DeviceLayout.gridColumns(
      context,
      forceTvMode: widget.forceTvMode,
    );

    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return Center(child: Text('Error loading genre: $_error'));
    if (_items.isEmpty) {
      return const Center(
        child: Text(
          'No titles found for this genre.',
          style: TextStyle(color: NatColors.textSecondary),
        ),
      );
    }

    return GridView.builder(
      controller: _scrollCtrl,
      padding: EdgeInsets.all(widget.pad),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: cols,
        childAspectRatio: 0.54,
        crossAxisSpacing: 14,
        mainAxisSpacing: 16,
      ),
      itemCount: _items.length + (_loadingMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= _items.length) {
          return const Center(child: CircularProgressIndicator());
        }
        final item = _items[index];
        return LayoutBuilder(
          builder: (ctx, c) => _buildSeerrCard(ctx, item, c.maxWidth),
        );
      },
    );
  }
}

Widget _buildSeerrCard(BuildContext context, SeerrMediaItem item, double width) {
  final friendlyStatus = item.status == SeerrMediaStatus.unknown
      ? 'Get It'
      : (item.status == SeerrMediaStatus.available
          ? 'Ready'
          : (item.status == SeerrMediaStatus.processing
              ? 'Getting It'
              : item.status.label));
  return MediaPosterCard(
    title: item.title,
    subtitle: [
      if (item.year != null) item.year!,
      item.isTv ? 'TV' : 'Movie',
    ].join(' · '),
    imageUrl: item.posterUrl,
    width: width,
    rating: item.voteAverage,
    statusBadge: friendlyStatus,
    statusColor: item.status == SeerrMediaStatus.unknown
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
}

Color seerrStatusColor(SeerrMediaStatus status) {
  switch (status) {
    case SeerrMediaStatus.available:
      return NatColors.success;
    case SeerrMediaStatus.partiallyAvailable:
      return const Color(0xFF38BDF8);
    case SeerrMediaStatus.processing:
      return NatColors.seerrPurple;
    case SeerrMediaStatus.pending:
      return NatColors.warning;
    case SeerrMediaStatus.unknown:
      return NatColors.surfaceElevated;
  }
}
