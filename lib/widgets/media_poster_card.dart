import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import 'focusable_card.dart';
import 'quality_badges.dart';

class MediaPosterCard extends StatelessWidget {
  const MediaPosterCard({
    super.key,
    required this.title,
    this.subtitle,
    this.imageUrl,
    this.width = 140,
    this.aspectRatio = 2 / 3,
    this.progress,
    this.rating,
    this.qualityBadges = const [],
    this.statusBadge,
    this.statusColor,
    required this.onTap,
    this.onLongPress,
  });

  final String title;
  final String? subtitle;
  final String? imageUrl;
  final double width;
  final double aspectRatio;
  final double? progress;
  final double? rating;
  final List<String> qualityBadges;
  final String? statusBadge;
  final Color? statusColor;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final imageHeight = width / aspectRatio;
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          FocusableCard(
            onTap: onTap,
            onLongPress: onLongPress,
            child: SizedBox(
              width: width,
              height: imageHeight,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (imageUrl != null && imageUrl!.isNotEmpty)
                    CachedNetworkImage(
                      imageUrl: imageUrl!,
                      fit: BoxFit.cover,
                      placeholder: (_, _) => Container(
                        color: NatColors.surfaceElevated,
                        child: const Center(
                          child: Icon(
                            Icons.movie_outlined,
                            color: NatColors.textSecondary,
                          ),
                        ),
                      ),
                      errorWidget: (_, _, _) => _placeholderPoster(title),
                    )
                  else
                    _placeholderPoster(title),

                  // Top-left quality badges
                  if (qualityBadges.isNotEmpty)
                    Positioned(
                      top: 6,
                      left: 6,
                      child: QualityBadges(badges: qualityBadges, compact: true),
                    ),

                  // Top-right rating or Seerr status pill
                  if (statusBadge != null)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: (statusColor ?? NatColors.seerrPurple)
                              .withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          statusBadge!,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    )
                  else if (rating != null && rating! > 0)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.star_rounded,
                              size: 11,
                              color: NatColors.warning,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              rating!.toStringAsFixed(1),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                  // Bottom playback progress bar
                  if (progress != null && progress! > 0.01)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Container(
                        height: 4,
                        color: Colors.black.withValues(alpha: 0.6),
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: progress!.clamp(0.0, 1.0),
                          child: Container(color: NatColors.accent),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: NatColors.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (subtitle != null && subtitle!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: NatColors.textSecondary,
                fontSize: 11,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _placeholderPoster(String title) {
    return Container(
      color: NatColors.surfaceElevated,
      padding: const EdgeInsets.all(10),
      alignment: Alignment.center,
      child: Text(
        title,
        textAlign: TextAlign.center,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: NatColors.textSecondary,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
