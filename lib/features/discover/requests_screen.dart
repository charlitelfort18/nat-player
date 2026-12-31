import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../core/providers/seerr_providers.dart';
import '../../widgets/focusable_card.dart';
import '../detail/media_detail_screen.dart';
import 'discover_screen.dart';
import 'seerr_detail_screen.dart';

class RequestsScreen extends ConsumerWidget {
  const RequestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requestsAsync = ref.watch(seerrRequestsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Requests'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(seerrRequestsProvider),
          ),
        ],
      ),
      body: requestsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text('Could not load requests: $err')),
        data: (requests) {
          if (requests.isEmpty) {
            return const Center(
              child: Text(
                'No Seerr requests yet.',
                style: TextStyle(color: NatColors.textSecondary),
              ),
            );
          }
          final fmt = DateFormat.yMMMd();
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(seerrRequestsProvider),
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: requests.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final req = requests[index];
                final canPlay = req.mediaStatus.isPlayable &&
                    (req.jellyfinMediaId?.isNotEmpty ?? false);
                return FocusableCard(
                  onTap: () {
                    if (canPlay) {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              MediaDetailScreen(itemId: req.jellyfinMediaId!),
                        ),
                      );
                    } else {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => SeerrDetailScreen(
                            tmdbId: req.tmdbId,
                            mediaType: req.mediaType,
                          ),
                        ),
                      );
                    }
                  },
                  child: Container(
                    color: NatColors.surface,
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: SizedBox(
                            width: 56,
                            height: 84,
                            child: req.posterUrl != null
                                ? CachedNetworkImage(
                                    imageUrl: req.posterUrl!,
                                    fit: BoxFit.cover,
                                  )
                                : Container(
                                    color: NatColors.surfaceElevated,
                                    child: const Icon(Icons.movie_outlined),
                                  ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                req.title ?? 'TMDB #${req.tmdbId}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                [
                                  req.mediaType.toUpperCase(),
                                  if (req.seasonNumbers.isNotEmpty)
                                    'Seasons ${req.seasonNumbers.join(", ")}',
                                  if (req.createdAt != null)
                                    fmt.format(req.createdAt!.toLocal()),
                                ].join(' · '),
                                style: const TextStyle(
                                  color: NatColors.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: seerrStatusColor(req.mediaStatus)
                                      .withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: seerrStatusColor(req.mediaStatus),
                                  ),
                                ),
                                child: Text(
                                  req.statusLabel,
                                  style: TextStyle(
                                    color: seerrStatusColor(req.mediaStatus),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          canPlay
                              ? Icons.play_circle_fill_rounded
                              : Icons.chevron_right_rounded,
                          color: canPlay
                              ? NatColors.success
                              : NatColors.textSecondary,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
