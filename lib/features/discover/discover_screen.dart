import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/device_layout.dart';
import '../../app/theme.dart';
import '../../core/models/seerr_models.dart';
import '../../core/providers/seerr_providers.dart';
import '../../core/providers/session_provider.dart';
import '../../widgets/media_poster_card.dart';
import '../../widgets/media_row.dart';
import 'requests_screen.dart';
import 'seerr_detail_screen.dart';

class DiscoverScreen extends ConsumerWidget {
  const DiscoverScreen({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(sessionProvider).asData?.value;
    final seerrApi = ref.watch(seerrApiProvider);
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
                  if (onOpenSettings != null)
                    FilledButton.icon(
                      onPressed: onOpenSettings,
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
            label: const Text('My Requests'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: discoverAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline, size: 44, color: NatColors.danger),
                const SizedBox(height: 12),
                Text('Could not load trending titles:\n$err', textAlign: TextAlign.center),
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
            onRefresh: () async => ref.invalidate(seerrDiscoverProvider),
            child: ListView(
              padding: const EdgeInsets.only(top: 8, bottom: 48),
              children: [
                _buildRow(context, 'Trending Now', data.trending, posterW, pad),
                const SizedBox(height: 22),
                _buildRow(context, 'Popular Movies', data.movies, posterW, pad),
                const SizedBox(height: 22),
                _buildRow(context, 'Popular TV Shows', data.tv, posterW, pad),
                const SizedBox(height: 22),
                _buildRow(context, 'Coming Soon', data.upcoming, posterW, pad),
              ],
            ),
          );
        },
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
          width: posterW,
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
      },
    );
  }
}

Color seerrStatusColor(SeerrMediaStatus status) {
  switch (status) {
    case SeerrMediaStatus.available:
      return NatColors.success;
    case SeerrMediaStatus.partiallyAvailable:
      return NatColors.accent;
    case SeerrMediaStatus.processing:
      return NatColors.seerrPurple;
    case SeerrMediaStatus.pending:
      return NatColors.warning;
    case SeerrMediaStatus.unknown:
      return NatColors.surfaceElevated;
  }
}
