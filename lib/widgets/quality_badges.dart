import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';

/// Displays compact 4K / HDR / DV / Atmos / 5.1 quality badges (inspired by Jellyfin Enhanced).
class QualityBadges extends StatelessWidget {
  const QualityBadges({
    super.key,
    required this.badges,
    this.compact = false,
  });

  final List<String> badges;
  final bool compact;

  Color _badgeColor(String badge) {
    switch (badge) {
      case '4K':
        return const Color(0xFF38BDF8);
      case 'DV':
        return const Color(0xFFC084FC);
      case 'HDR':
      case 'HDR10+':
        return const Color(0xFFFBBF24);
      case 'ATMOS':
        return const Color(0xFF2DD4BF);
      default:
        return NatColors.textSecondary;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (badges.isEmpty) return const SizedBox.shrink();
    final visible = compact ? badges.take(2).toList() : badges;
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: visible.map((badge) {
        final color = _badgeColor(badge);
        return Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 5 : 7,
            vertical: compact ? 2 : 3,
          ),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: color.withValues(alpha: 0.75), width: 1),
          ),
          child: Text(
            badge,
            style: TextStyle(
              color: color,
              fontSize: compact ? 9 : 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
            ),
          ),
        );
      }).toList(),
    );
  }
}
