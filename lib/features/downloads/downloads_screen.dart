import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/models/jellyfin_models.dart';
import '../../core/services/download_service.dart';
import '../player/player_screen.dart';

class DownloadsScreen extends ConsumerWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloads = ref.watch(downloadsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Downloads')),
      body: downloads.items.isEmpty && downloads.activeProgress.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.download_for_offline_outlined,
                      size: 56,
                      color: NatColors.textSecondary,
                    ),
                    SizedBox(height: 14),
                    Text(
                      'No Downloads Yet',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'Tap Download on any movie or episode to watch offline on flights and trips.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: NatColors.textSecondary),
                    ),
                  ],
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (downloads.activeProgress.isNotEmpty) ...[
                  const Text(
                    'Downloading Now',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 10),
                  ...downloads.activeProgress.entries.map(
                    (entry) => Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Downloading video... ${(entry.value * 100).round()}%',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 8),
                            LinearProgressIndicator(
                              value: entry.value,
                              color: NatColors.netflixRed,
                              backgroundColor: Colors.white12,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                ...downloads.items.map(
                  (dl) => Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: ListTile(
                      contentPadding: const EdgeInsets.all(10),
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: SizedBox(
                          width: 52,
                          height: 76,
                          child: dl.posterUrl != null
                              ? CachedNetworkImage(
                                  imageUrl: dl.posterUrl!,
                                  fit: BoxFit.cover,
                                )
                              : Container(
                                  color: NatColors.surfaceElevated,
                                  child: const Icon(Icons.movie_outlined),
                                ),
                        ),
                      ),
                      title: Text(
                        dl.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${dl.subtitle.isNotEmpty ? '${dl.subtitle} · ' : ''}${dl.formattedSize}',
                        maxLines: 2,
                        style: const TextStyle(
                          color: NatColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(
                              Icons.play_circle_fill_rounded,
                              color: Colors.white,
                              size: 30,
                            ),
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => PlayerScreen(
                                    item: JellyfinItem(
                                      id: dl.itemId,
                                      name: dl.title,
                                      type: 'Movie',
                                    ),
                                    offlineDownload: dl,
                                  ),
                                ),
                              );
                            },
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              color: NatColors.danger,
                            ),
                            onPressed: () => ref
                                .read(downloadsProvider.notifier)
                                .deleteDownload(dl.itemId),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
