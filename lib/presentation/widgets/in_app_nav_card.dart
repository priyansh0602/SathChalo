// lib/presentation/widgets/in_app_nav_card.dart
import 'package:flutter/material.dart';
import '../../core/constants/app_theme.dart';
import '../../data/models/map_models.dart';

/// Shared Ola/Uber-style in-app turn-by-turn navigation header card
/// used by both Driver (`ActiveRideScreen`) and Rider (`RideResultsSheet`).
class InAppNavCard extends StatelessWidget {
  final bool isPickupLeg;
  final String phaseLabel;
  final double? distanceMeters;
  final String targetTitle;
  final String targetAddress;
  final RouteStep? nextStep;
  final bool isFollowingNav;
  final VoidCallback onToggleNavMode;
  final VoidCallback onRecenter;

  const InAppNavCard({
    super.key,
    required this.isPickupLeg,
    required this.phaseLabel,
    required this.distanceMeters,
    required this.targetTitle,
    required this.targetAddress,
    required this.nextStep,
    required this.isFollowingNav,
    required this.onToggleNavMode,
    required this.onRecenter,
  });

  static IconData maneuverIcon(String maneuver) {
    final m = maneuver.toUpperCase();
    if (m.contains('UTURN') || m.contains('U_TURN')) {
      return Icons.u_turn_right_rounded;
    }
    if (m.contains('SLIGHT_LEFT') || m.contains('KEEP_LEFT')) {
      return Icons.turn_slight_left_rounded;
    }
    if (m.contains('SLIGHT_RIGHT') || m.contains('KEEP_RIGHT')) {
      return Icons.turn_slight_right_rounded;
    }
    if (m.contains('SHARP_LEFT')) return Icons.turn_sharp_left_rounded;
    if (m.contains('SHARP_RIGHT')) return Icons.turn_sharp_right_rounded;
    if (m.contains('LEFT')) return Icons.turn_left_rounded;
    if (m.contains('RIGHT')) return Icons.turn_right_rounded;
    if (m.contains('ROUNDABOUT')) return Icons.roundabout_right_rounded;
    return Icons.navigation_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final distM = distanceMeters;
    final distLabel = distM == null
        ? 'Tracking live GPS...'
        : distM < 1000
            ? '${distM.round()} m'
            : '${(distM / 1000).toStringAsFixed(1)} km';
    final etaMin = distM == null
        ? ''
        : ' • ${((distM / 1000) / 25 * 60).ceil().clamp(1, 120)} min';
    final legColor =
        isPickupLeg ? const Color(0xFF2563EB) : AppTheme.accentGreen;
    final stepText = (nextStep?.instruction.isNotEmpty == true)
        ? nextStep!.instruction
        : targetTitle;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: legColor.withValues(alpha: 0.45)),
        boxShadow: AppTheme.cardShadow,
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: legColor.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(
              maneuverIcon(nextStep?.maneuver ?? ''),
              color: legColor,
              size: 21,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$phaseLabel • $distLabel$etaMin',
                  style: TextStyle(
                    color: legColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.3,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  stepText,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$targetTitle • $targetAddress',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ElevatedButton.icon(
                onPressed: onToggleNavMode,
                icon: Icon(
                  isFollowingNav
                      ? Icons.zoom_out_map_rounded
                      : Icons.near_me_rounded,
                  size: 14,
                ),
                label: Text(
                  isFollowingNav ? 'Overview' : 'Nav View',
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: isFollowingNav ? AppTheme.primary : legColor,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 32),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
              ),
              const SizedBox(height: 4),
              GestureDetector(
                onTap: onRecenter,
                child: const Text(
                  'Recenter',
                  style: TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
