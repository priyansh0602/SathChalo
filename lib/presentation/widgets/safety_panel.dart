import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/constants/app_theme.dart';
import '../../data/models/profile_model.dart';
import '../providers/safety_provider.dart';
import '../screens/safety/help_map_screen.dart';
import '../screens/safety/live_track_public_screen.dart';

/// Shows the Safe Ride pre-start checklist (#16) before starting/joining a trip.
Future<bool> showSafeRideChecklistDialog({
  required BuildContext context,
  required String vehicleLabel,
  required String partnerLabel,
  required String communityLabel,
  required List<TrustedContact> contacts,
}) async {
  bool vehicleChecked = vehicleLabel.trim().isNotEmpty;
  bool profileSent = contacts.isNotEmpty;

  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.verified_user_rounded, color: AppTheme.accentGreen),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Safe Ride Checklist',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Safer, verified, traceable commute ($communityLabel)',
              style: const TextStyle(
                  fontSize: 12, color: AppTheme.textSecondary),
            ),
            const SizedBox(height: 12),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              activeColor: AppTheme.accentGreen,
              value: vehicleChecked,
              onChanged: (v) =>
                  setDialogState(() => vehicleChecked = v ?? false),
              title: const Text('Verify vehicle number & model',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              subtitle: Text(
                vehicleLabel.isNotEmpty
                    ? vehicleLabel
                    : 'No plate saved — confirm visually before boarding',
                style: const TextStyle(fontSize: 12),
              ),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              activeColor: AppTheme.accentGreen,
              value: profileSent,
              onChanged: (v) => setDialogState(() => profileSent = v ?? false),
              title: const Text('Share trip & profile with trusted contact',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              subtitle: Text(
                contacts.isNotEmpty
                    ? 'Ready: ${contacts.map((c) => c.name).take(2).join(', ')}'
                    : 'Add contacts in Profile or confirm to generate share link',
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: (vehicleChecked && profileSent)
                ? () => Navigator.pop(ctx, true)
                : null,
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(130, 46),
              backgroundColor: AppTheme.accentGreen,
              foregroundColor: Colors.black,
            ),
            child: const Text('Start Safe Ride',
                style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    ),
  );
  return result == true;
}

/// Interactive in-ride Safety Panel covering SOS, 112/1091, Check-In timer,
/// Deviation prompt, WhatsApp live link, One-Tap Stop Sharing, and "I Reached Safely".
class SafetyPanel extends ConsumerWidget {
  final VoidCallback onReachedSafely;
  final VoidCallback? onStopSharing;
  final bool darkMode;

  const SafetyPanel({
    super.key,
    required this.onReachedSafely,
    this.onStopSharing,
    this.darkMode = false,
  });

  void _showContactPreviewModal(BuildContext context, SafetyState safety) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Icon(Icons.public_rounded, color: AppTheme.accentBlue),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Trusted Contact Web View (No Login Required)',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: safety.hasActiveShareLink
                        ? AppTheme.accentGreen.withOpacity(0.15)
                        : AppTheme.errorRed.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    safety.hasActiveShareLink ? 'LIVE' : 'EXPIRED',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: safety.hasActiveShareLink
                          ? AppTheme.accentGreen
                          : AppTheme.errorRed,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (!safety.hasActiveShareLink)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'This live tracking link has expired or location sharing was stopped.',
                  style: TextStyle(color: AppTheme.errorRed, fontSize: 14),
                ),
              )
            else ...[
              if (safety.alertType == SafetyAlertType.sos ||
                  safety.alertType == SafetyAlertType.escalated)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.errorRed.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.errorRed),
                  ),
                  child: Text(
                    'ALERT: ${safety.alertMessage ?? 'Safety escalation triggered'}',
                    style: const TextStyle(
                      color: AppTheme.errorRed,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
              _previewRow('Route', safety.routeLabel),
              _previewRow('Vehicle', safety.vehicleLabel),
              _previewRow('Co-traveler', safety.partnerLabel),
              _previewRow(
                'Coordinates',
                safety.lastLat != null && safety.lastLng != null
                    ? '${safety.lastLat!.toStringAsFixed(4)}, ${safety.lastLng!.toStringAsFixed(4)}'
                    : 'Waiting for GPS',
              ),
              _previewRow(
                'Nearest Police',
                safety.nearestStationSummary ??
                    'See Police Map (Phase 4 integration)',
              ),
              _previewRow(
                'Auto-Expires',
                safety.linkExpiresAt != null
                    ? '${safety.linkExpiresAt!.hour.toString().padLeft(2, '0')}:${safety.linkExpiresAt!.minute.toString().padLeft(2, '0')} or on safe arrival'
                    : 'On trip end',
              ),
              const SizedBox(height: 10),
              SelectableText(
                safety.shareUrl,
                style: const TextStyle(
                    fontSize: 11, color: AppTheme.accentBlue),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _previewRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 105,
            child: Text(label,
                style: const TextStyle(
                    fontSize: 12, color: AppTheme.textSecondary)),
          ),
          Expanded(
            child: Text(value.isEmpty ? '—' : value,
                style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final safety = ref.watch(safetyProvider);
    final notifier = ref.read(safetyProvider.notifier);

    final bgColor = darkMode ? const Color(0xFF1A1A1A) : AppTheme.background;
    final textColor = darkMode ? Colors.white : AppTheme.textPrimary;
    final subTextColor = darkMode ? Colors.white70 : AppTheme.textSecondary;

    final isUrgent = safety.alertType == SafetyAlertType.checkInGrace ||
        safety.alertType == SafetyAlertType.deviationPrompt ||
        safety.alertType == SafetyAlertType.escalated ||
        safety.alertType == SafetyAlertType.sos;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isUrgent ? AppTheme.errorRed.withOpacity(0.12) : bgColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isUrgent
              ? AppTheme.errorRed
              : AppTheme.accentGreen.withOpacity(0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // ── Header + Check-In Timer ──
          Row(
            children: [
              Icon(
                isUrgent ? Icons.warning_amber_rounded : Icons.shield_rounded,
                color: isUrgent ? AppTheme.errorRed : AppTheme.accentGreen,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  safety.isSharingLocation
                      ? 'Safe Ride Active • Sharing Live'
                      : 'Location Sharing Stopped',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: textColor,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppTheme.accentGreen.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'Check-in ${safety.checkInFormatted}',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.accentGreen,
                  ),
                ),
              ),
            ],
          ),

          // ── Alert Prompt ("Are you OK?" / Check-in Grace / SOS) ──
          if (isUrgent) ...[
            const SizedBox(height: 10),
            Text(
              safety.alertMessage ?? 'Safety alert active!',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: darkMode ? Colors.white : AppTheme.errorRed,
              ),
            ),
            if (safety.graceRemainingSeconds > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Escalating to trusted contacts in ${safety.graceRemainingSeconds}s',
                  style: TextStyle(fontSize: 12, color: subTextColor),
                ),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                if (safety.alertType == SafetyAlertType.checkInGrace ||
                    safety.alertType == SafetyAlertType.deviationPrompt)
                  Expanded(
                    child: ElevatedButton(
                      onPressed: notifier.confirmImOk,
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        backgroundColor: AppTheme.accentGreen,
                        foregroundColor: Colors.black,
                      ),
                      child: const Text("I'm OK",
                          style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                if (safety.alertType == SafetyAlertType.checkInGrace ||
                    safety.alertType == SafetyAlertType.deviationPrompt)
                  const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () {
                      notifier.triggerSos();
                      notifier.shareViaWhatsApp(isAlert: true);
                    },
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      backgroundColor: AppTheme.errorRed,
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Need Help / SOS',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          ],

          const SizedBox(height: 10),

          // ── SOS + 112 + 1091 Row (Large Touch Targets) ──
          Row(
            children: [
              Expanded(
                flex: 2,
                child: ElevatedButton.icon(
                  onPressed: () async {
                    notifier.triggerSos();
                    await notifier.shareViaWhatsApp(isAlert: true);
                  },
                  icon: const Icon(Icons.sos_rounded, size: 18),
                  label: const Text('SOS Alert',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    backgroundColor: AppTheme.errorRed,
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => notifier.dialEmergency('112'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    side: const BorderSide(color: AppTheme.errorRed),
                    foregroundColor: AppTheme.errorRed,
                    padding: EdgeInsets.zero,
                  ),
                  child: const Text('112',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => notifier.dialEmergency('1091'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    side: const BorderSide(color: AppTheme.errorRed),
                    foregroundColor: AppTheme.errorRed,
                    padding: EdgeInsets.zero,
                  ),
                  child: const Text('1091',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),

          const SizedBox(height: 8),

          // ── Shareable Link + Stop Sharing Row ──
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ActionChip(
                avatar: const Icon(Icons.share_rounded, size: 15),
                label: const Text('WhatsApp Link',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                onPressed: safety.hasActiveShareLink
                    ? () => notifier.shareViaWhatsApp()
                    : null,
              ),
              ActionChip(
                avatar: const Icon(Icons.copy_rounded, size: 15),
                label: const Text('Copy Link',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                onPressed: safety.hasActiveShareLink
                    ? () {
                        Clipboard.setData(ClipboardData(text: safety.shareUrl));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text(
                                  'Live link copied (auto-expires when trip ends).')),
                        );
                      }
                    : null,
              ),
              ActionChip(
                avatar: const Icon(Icons.visibility_outlined, size: 15),
                label: const Text('Contact View',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                onPressed: () {
                  if (safety.shareToken != null) {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => LiveTrackPublicScreen(
                          token: safety.shareToken!,
                          routeLabel: safety.routeLabel,
                          vehicleLabel: safety.vehicleLabel,
                          partnerLabel: safety.partnerLabel,
                          lat: safety.lastLat,
                          lng: safety.lastLng,
                          nearestPolice: safety.nearestStationSummary,
                          alertMessage: safety.alertMessage,
                          isAlert: safety.alertType == SafetyAlertType.sos ||
                              safety.alertType == SafetyAlertType.escalated,
                          expiresAt: safety.linkExpiresAt,
                          forceExpired: !safety.hasActiveShareLink,
                        ),
                      ),
                    );
                  } else {
                    _showContactPreviewModal(context, safety);
                  }
                },
              ),
              ActionChip(
                avatar: const Icon(Icons.local_police_outlined,
                    size: 15, color: AppTheme.accentBlue),
                label: const Text('Police Map',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.accentBlue)),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const HelpMapScreen()),
                ),
              ),
              if (safety.isSharingLocation)
                ActionChip(
                  avatar: const Icon(Icons.location_off_rounded,
                      size: 15, color: AppTheme.errorRed),
                  label: const Text('Stop Sharing',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.errorRed)),
                  onPressed: () {
                    notifier.stopSharing();
                    onStopSharing?.call();
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                          content: Text(
                              'Location sharing stopped & live link expired.')),
                    );
                  },
                ),
            ],
          ),

          const SizedBox(height: 10),

          // ── "I Reached Safely" Confirmation ──
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              onPressed: () {
                notifier.confirmReachedSafely();
                onStopSharing?.call();
                onReachedSafely();
              },
              icon: const Icon(Icons.check_circle_rounded, size: 18),
              label: const Text('I Reached Safely (Expire Link)',
                  style: TextStyle(fontWeight: FontWeight.w800)),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.accentGreen,
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

