import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/constants/app_theme.dart';
import '../../widgets/map_widget.dart';

/// Public, no-login live status screen for a trusted contact.
/// Opens directly when launched from a `?track=...&d=...` web link or from
/// the in-app Contact View preview.
class LiveTrackPublicScreen extends StatelessWidget {
  final String token;
  final String routeLabel;
  final String vehicleLabel;
  final String partnerLabel;
  final double? lat;
  final double? lng;
  final String? nearestPolice;
  final String? alertMessage;
  final bool isAlert;
  final DateTime? expiresAt;
  final bool forceExpired;

  const LiveTrackPublicScreen({
    super.key,
    required this.token,
    required this.routeLabel,
    required this.vehicleLabel,
    required this.partnerLabel,
    this.lat,
    this.lng,
    this.nearestPolice,
    this.alertMessage,
    this.isAlert = false,
    this.expiresAt,
    this.forceExpired = false,
  });

  factory LiveTrackPublicScreen.fromUri(Uri uri) {
    final token = uri.queryParameters['track'] ?? '';
    final encoded = uri.queryParameters['d'] ?? '';
    Map<String, dynamic> payload = {};
    if (encoded.isNotEmpty) {
      try {
        final normalized = base64Url.normalize(encoded);
        final jsonStr = utf8.decode(base64Url.decode(normalized));
        payload = Map<String, dynamic>.from(jsonDecode(jsonStr) as Map);
      } catch (_) {}
    }

    final expMs = (payload['exp'] as num?)?.toInt();
    final expiresAt =
        expMs != null ? DateTime.fromMillisecondsSinceEpoch(expMs) : null;

    return LiveTrackPublicScreen(
      token: token,
      routeLabel: payload['r']?.toString() ?? 'Shared Safe Ride',
      vehicleLabel: payload['v']?.toString() ?? '—',
      partnerLabel: payload['p']?.toString() ?? 'Community Ride',
      lat: (payload['lat'] as num?)?.toDouble(),
      lng: (payload['lng'] as num?)?.toDouble(),
      nearestPolice: payload['ps']?.toString(),
      alertMessage: payload['am']?.toString(),
      isAlert: payload['al'] == true,
      expiresAt: expiresAt,
      forceExpired: payload['ex'] == true,
    );
  }

  bool get isExpired =>
      forceExpired ||
      (expiresAt != null && DateTime.now().isAfter(expiresAt!));

  Future<void> _dial(String number) async {
    try {
      await launchUrl(Uri(scheme: 'tel', path: number));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final hasCoords = lat != null && lng != null && !isExpired;
    final center = hasCoords
        ? LatLng(lat!, lng!)
        : const LatLng(AppConstants.defaultLat, AppConstants.defaultLng);

    return Scaffold(
      appBar: AppBar(
        title: const Text('SathChalo Live Status'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: isExpired
                      ? AppTheme.errorRed.withOpacity(0.15)
                      : AppTheme.accentGreen.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  isExpired ? 'EXPIRED' : 'LIVE',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: isExpired ? AppTheme.errorRed : AppTheme.accentGreen,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: isExpired
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.verified_user_outlined,
                        size: 56, color: AppTheme.accentGreen),
                    const SizedBox(height: 16),
                    const Text(
                      'Tracking Link Expired',
                      style:
                          TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'This trip ended safely or location sharing was turned off. Live coordinates are no longer visible.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 14, color: AppTheme.textSecondary),
                    ),
                  ],
                ),
              ),
            )
          : Column(
              children: [
                SizedBox(
                  height: 260,
                  child: MapWidget(
                    initialPosition: center,
                    zoom: 15,
                    markers: hasCoords
                        ? [
                            MapPinData(
                              id: 'public_live_pin',
                              point: center,
                              hue: isAlert
                                  ? MapPinData.hueRed
                                  : MapPinData.hueGreen,
                              title: partnerLabel,
                              snippet: routeLabel,
                            ),
                          ]
                        : [],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (isAlert && alertMessage != null)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppTheme.errorRed.withOpacity(0.12),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppTheme.errorRed),
                            ),
                            child: Text(
                              'ALERT: $alertMessage',
                              style: const TextStyle(
                                color: AppTheme.errorRed,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        _infoRow('Route', routeLabel),
                        _infoRow('Vehicle', vehicleLabel),
                        _infoRow('Riding With', partnerLabel),
                        _infoRow(
                          'Nearest Police',
                          nearestPolice ?? 'Checking nearby stations...',
                        ),
                        if (expiresAt != null)
                          _infoRow(
                            'Auto-Expires',
                            '${expiresAt!.hour.toString().padLeft(2, '0')}:${expiresAt!.minute.toString().padLeft(2, '0')}',
                          ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () => _dial('112'),
                                icon: const Icon(Icons.call, size: 18),
                                label: const Text('Call 112'),
                                style: ElevatedButton.styleFrom(
                                  minimumSize: const Size(0, 48),
                                  backgroundColor: AppTheme.errorRed,
                                  foregroundColor: Colors.white,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () => _dial('1091'),
                                icon: const Icon(Icons.support_agent, size: 18),
                                label: const Text('1091 Women'),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 48),
                                  foregroundColor: AppTheme.errorRed,
                                  side: const BorderSide(
                                      color: AppTheme.errorRed),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(label,
                style: const TextStyle(
                    fontSize: 13, color: AppTheme.textSecondary)),
          ),
          Expanded(
            child: Text(value,
                style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary)),
          ),
        ],
      ),
    );
  }
}

