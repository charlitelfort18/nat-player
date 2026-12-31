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
    this.onMenuTap,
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
  final VoidCallback? onMenuTap;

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
            borderRadius: 8,
            onTap: onTap,
            onLongPress: onLongPress ?? onMenuTap,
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

                  if (qualityBadges.isNotEmpty)
                    Positioned(
                      top: 6,
                      left: 6,
                      child: QualityBadges(badges: qualityBadges, compact: true),
                    ),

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
                          color: (statusColor ?? NatColors.netflixRed)
                              .withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(4),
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
                          borderRadius: BorderRadius.circular(4),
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

                  // Netflix-style red progress bar
                  if (progress != null && progress! > 0.01)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Container(
                        height: 3.5,
                        color: Colors.white.withValues(alpha: 0.25),
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: progress!.clamp(0.0, 1.0),
                          child: Container(color: NatColors.netflixRed),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: NatColors.textPrimary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 1.5),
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
              ),
              if (onMenuTap != null)
                InkWell(
                  onTap: onMenuTap,
                  borderRadius: BorderRadius.circular(12),
                  child: const Padding(
                    padding: EdgeInsets.all(2),
                    child: Icon(
                      Icons.more_vert_rounded,
                      size: 16,
                      color: NatColors.textSecondary,
                    ),
                  ),
                ),
            ],
          ),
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
