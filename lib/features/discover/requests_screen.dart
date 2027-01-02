import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/device_layout.dart';
import '../../app/theme.dart';
import '../../core/models/seerr_models.dart';
import '../../core/providers/seerr_providers.dart';
import '../../core/providers/session_provider.dart';
import '../../core/services/arr_api.dart';
import '../../core/services/jellyfin_realtime.dart';
import '../../widgets/focusable_card.dart';
import '../detail/media_detail_screen.dart';
import 'discover_screen.dart';
import 'seerr_detail_screen.dart';

class RequestsScreen extends ConsumerStatefulWidget {
  const RequestsScreen({super.key});

  @override
  ConsumerState<RequestsScreen> createState() => _RequestsScreenState();
}

class _RequestsScreenState extends ConsumerState<RequestsScreen> {
  final Set<String> _cancellingKeys = {};

  Future<void> _confirmCancelDownload(ArrQueueItem item) async {
    final key = 'queue:${item.source}:${item.id}';
    if (_cancellingKeys.contains(key)) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NatColors.surfaceElevated,
        title: const Text('Cancel Download?'),
        content: Text(
          'Stop downloading "${item.title}" and remove it from ${item.source}?',
          style: const TextStyle(color: NatColors.textSecondary),
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: NatColors.netflixRed,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Cancel Download'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    setState(() => _cancellingKeys.add(key));
    try {
      final arr = ref.read(arrApiProvider);
      if (arr == null) {
        throw Exception('Sonarr/Radarr is not connected.');
      }
      await arr.cancelQueueItem(item);
      ref.invalidate(arrQueueProvider);
      ref.invalidate(seerrRequestsProvider);
      ref.read(jellyfinRealtimeProvider).refreshAll();
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text('Cancelled "${item.title}"')),
        );
      }
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            backgroundColor: NatColors.netflixRed,
            content: Text('Could not cancel download: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _cancellingKeys.remove(key));
    }
  }

  Future<void> _confirmCancelRequest(SeerrRequestRecord req) async {
    final key = 'req:${req.id}';
    if (_cancellingKeys.contains(key)) return;
    final title = req.title ?? 'Title #${req.tmdbId}';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NatColors.surfaceElevated,
        title: const Text('Cancel Request?'),
        content: Text(
          'Remove your request for "$title" from Seerr?',
          style: const TextStyle(color: NatColors.textSecondary),
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: NatColors.netflixRed,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Cancel Request'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    setState(() => _cancellingKeys.add(key));
    try {
      final seerr = ref.read(seerrApiProvider);
      if (seerr == null) {
        throw Exception('Seerr is not connected.');
      }
      await seerr.deleteRequest(req.id);
      ref.invalidate(seerrRequestsProvider);
      ref.invalidate(arrQueueProvider);
      ref.read(jellyfinRealtimeProvider).refreshAll();
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text('Cancelled request for "$title"')),
        );
      }
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            backgroundColor: NatColors.netflixRed,
            content: Text('Could not cancel request: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _cancellingKeys.remove(key));
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(sessionProvider).asData?.value;
    final isTv = DeviceLayout.isTv(context, forceTvMode: config?.forceTvMode);
    final requestsAsync = ref.watch(seerrRequestsProvider);
    final queueAsync = ref.watch(arrQueueProvider);

    return Scaffold(
      backgroundColor: NatColors.background,
      appBar: AppBar(
        backgroundColor: NatColors.background,
        automaticallyImplyLeading: !isTv,
        title: const Text('My Requests'),
        actions: [
          // On Fire TV, the left sidebar already has Refresh — avoid duplicate refresh icon stealing D-pad focus.
          if (!isTv)
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () {
                ref.invalidate(seerrRequestsProvider);
                ref.invalidate(arrQueueProvider);
              },
            ),
        ],
      ),
      body: RefreshIndicator(
        color: NatColors.netflixRed,
        onRefresh: () async {
          ref.invalidate(seerrRequestsProvider);
          ref.invalidate(arrQueueProvider);
        },
        child: ListView(
          padding: EdgeInsets.all(isTv ? 24 : 16),
          children: [
            // Live Sonarr / Radarr Downloads (deduplicated, focusable, & cancellable!)
            queueAsync.when(
              loading: () => const SizedBox.shrink(),
              error: (_, _) => const SizedBox.shrink(),
              data: (queue) {
                if (queue.isEmpty) return const SizedBox.shrink();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Downloading Now',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ...queue.asMap().entries.map((entry) {
                      final idx = entry.key;
                      final q = entry.value;
                      final cancelling =
                          _cancellingKeys.contains('queue:${q.source}:${q.id}');
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: FocusableCard(
                                autofocus: isTv && idx == 0,
                                borderRadius: 12,
                                onTap: () {
                                  if (!cancelling) _confirmCancelDownload(q);
                                },
                                child: Container(
                                  color: NatColors.surface,
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          const Icon(
                                            Icons.downloading_rounded,
                                            size: 18,
                                            color: NatColors.netflixRed,
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              q.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 14,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      LinearProgressIndicator(
                                        value: q.progressFraction,
                                        color: NatColors.netflixRed,
                                        backgroundColor: Colors.white12,
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        q.friendlyStatus,
                                        style: const TextStyle(
                                          color: NatColors.textSecondary,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            _CancelActionButton(
                              loading: cancelling,
                              tooltip: 'Cancel Download',
                              onPressed: () => _confirmCancelDownload(q),
                            ),
                          ],
                        ),
                      );
                    }),
                    const SizedBox(height: 14),
                  ],
                );
              },
            ),

            const Text(
              'Requested Titles',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),

            requestsAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (err, _) =>
                  Center(child: Text('Could not load requests: $err')),
              data: (requests) {
                if (requests.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(
                      child: Text(
                        'No requests yet. Tap "Get It" on any movie or show in New & Hot!',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: NatColors.textSecondary),
                      ),
                    ),
                  );
                }
                final fmt = DateFormat.yMMMd();
                final hasQueue = queueAsync.asData?.value.isNotEmpty ?? false;
                return Column(
                  children: requests.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final req = entry.value;
                    final canPlay = req.mediaStatus.isPlayable &&
                        (req.jellyfinMediaId?.isNotEmpty ?? false);
                    final friendlyBadge = canPlay
                        ? 'Ready to Watch'
                        : (req.mediaStatus == SeerrMediaStatus.processing
                            ? 'Getting It...'
                            : req.statusLabel);
                    final cancelling =
                        _cancellingKeys.contains('req:${req.id}');

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: FocusableCard(
                              autofocus: isTv && !hasQueue && idx == 0,
                              onTap: () {
                                if (canPlay) {
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => MediaDetailScreen(
                                        itemId: req.jellyfinMediaId!,
                                      ),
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
                                                color:
                                                    NatColors.surfaceElevated,
                                                child: const Icon(
                                                  Icons.movie_outlined,
                                                ),
                                              ),
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            req.title ?? 'Title #${req.tmdbId}',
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
                                              req.mediaType == 'tv'
                                                  ? 'TV Show'
                                                  : 'Movie',
                                              if (req.seasonNumbers.isNotEmpty)
                                                'Seasons ${req.seasonNumbers.join(", ")}',
                                              if (req.createdAt != null)
                                                fmt.format(
                                                  req.createdAt!.toLocal(),
                                                ),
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
                                              color: seerrStatusColor(
                                                req.mediaStatus,
                                              ).withValues(alpha: 0.2),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                              border: Border.all(
                                                color: seerrStatusColor(
                                                  req.mediaStatus,
                                                ),
                                              ),
                                            ),
                                            child: Text(
                                              friendlyBadge,
                                              style: TextStyle(
                                                color: seerrStatusColor(
                                                  req.mediaStatus,
                                                ),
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
                            ),
                          ),
                          const SizedBox(width: 10),
                          _CancelActionButton(
                            loading: cancelling,
                            tooltip: 'Cancel Request',
                            onPressed: () => _confirmCancelRequest(req),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _CancelActionButton extends StatelessWidget {
  const _CancelActionButton({
    required this.loading,
    required this.tooltip,
    required this.onPressed,
  });

  final bool loading;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: FocusableCard(
        borderRadius: 12,
        onTap: () {
          if (!loading) onPressed();
        },
        child: Container(
          width: 48,
          height: 48,
          color: NatColors.surfaceElevated,
          alignment: Alignment.center,
          child: loading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: NatColors.netflixRed,
                  ),
                )
              : const Icon(
                  Icons.close_rounded,
                  color: NatColors.netflixRed,
                  size: 22,
                ),
        ),
      ),
    );
  }
}
