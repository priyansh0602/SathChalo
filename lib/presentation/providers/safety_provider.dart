import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/constants/app_constants.dart';
import '../../data/datasources/help_places_service.dart';
import '../../data/datasources/local_storage_service.dart';
import '../../data/models/profile_model.dart';

enum SafetyAlertType {
  none,
  checkInGrace,
  deviationPrompt,
  escalated,
  sos,
}

class SafetyState {
  final bool isTripActive;
  final bool isSharingLocation;
  final bool checklistCompleted;
  final bool vehicleVerified;
  final bool profileSentToContact;
  final String rideId;
  final String routeLabel;
  final String vehicleLabel;
  final String partnerLabel;
  final String communityLabel;
  final String? shareToken;
  final DateTime? linkExpiresAt;
  final bool isLinkExpired;
  final int checkInIntervalSeconds;
  final int checkInRemainingSeconds;
  final int graceRemainingSeconds;
  final SafetyAlertType alertType;
  final String? alertMessage;
  final double? lastLat;
  final double? lastLng;
  final String? nearestStationSummary;
  final List<TrustedContact> trustedContacts;
  final DateTime? tripEndedSafelyAt;

  const SafetyState({
    this.isTripActive = false,
    this.isSharingLocation = false,
    this.checklistCompleted = false,
    this.vehicleVerified = false,
    this.profileSentToContact = false,
    this.rideId = '',
    this.routeLabel = '',
    this.vehicleLabel = '',
    this.partnerLabel = '',
    this.communityLabel = '',
    this.shareToken,
    this.linkExpiresAt,
    this.isLinkExpired = false,
    this.checkInIntervalSeconds = 900, // 15 min default
    this.checkInRemainingSeconds = 900,
    this.graceRemainingSeconds = 0,
    this.alertType = SafetyAlertType.none,
    this.alertMessage,
    this.lastLat,
    this.lastLng,
    this.nearestStationSummary,
    this.trustedContacts = const [],
    this.tripEndedSafelyAt,
  });

  String get shareUrl {
    if (shareToken == null || isLinkExpired) return '';
    final exp = linkExpiresAt?.millisecondsSinceEpoch ?? 0;
    final payload = {
      'r': routeLabel,
      'v': vehicleLabel,
      'p': partnerLabel,
      if (lastLat != null) 'lat': double.parse(lastLat!.toStringAsFixed(4)),
      if (lastLng != null) 'lng': double.parse(lastLng!.toStringAsFixed(4)),
      if (nearestStationSummary != null) 'ps': nearestStationSummary,
      if (alertMessage != null) 'am': alertMessage,
      'al': alertType == SafetyAlertType.sos ||
          alertType == SafetyAlertType.escalated,
      'exp': exp,
    };
    final encoded = base64Url.encode(utf8.encode(jsonEncode(payload)));
    return 'https://sathchalo-safe.web.app/?track=$shareToken&d=$encoded';
  }

  bool get hasActiveShareLink =>
      shareToken != null &&
      !isLinkExpired &&
      isSharingLocation &&
      (linkExpiresAt == null || DateTime.now().isBefore(linkExpiresAt!));

  String get checkInFormatted {
    final m = (checkInRemainingSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (checkInRemainingSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  SafetyState copyWith({
    bool? isTripActive,
    bool? isSharingLocation,
    bool? checklistCompleted,
    bool? vehicleVerified,
    bool? profileSentToContact,
    String? rideId,
    String? routeLabel,
    String? vehicleLabel,
    String? partnerLabel,
    String? communityLabel,
    String? shareToken,
    DateTime? linkExpiresAt,
    bool? isLinkExpired,
    int? checkInIntervalSeconds,
    int? checkInRemainingSeconds,
    int? graceRemainingSeconds,
    SafetyAlertType? alertType,
    String? alertMessage,
    bool clearAlertMessage = false,
    double? lastLat,
    double? lastLng,
    String? nearestStationSummary,
    List<TrustedContact>? trustedContacts,
    DateTime? tripEndedSafelyAt,
  }) {
    return SafetyState(
      isTripActive: isTripActive ?? this.isTripActive,
      isSharingLocation: isSharingLocation ?? this.isSharingLocation,
      checklistCompleted: checklistCompleted ?? this.checklistCompleted,
      vehicleVerified: vehicleVerified ?? this.vehicleVerified,
      profileSentToContact: profileSentToContact ?? this.profileSentToContact,
      rideId: rideId ?? this.rideId,
      routeLabel: routeLabel ?? this.routeLabel,
      vehicleLabel: vehicleLabel ?? this.vehicleLabel,
      partnerLabel: partnerLabel ?? this.partnerLabel,
      communityLabel: communityLabel ?? this.communityLabel,
      shareToken: shareToken ?? this.shareToken,
      linkExpiresAt: linkExpiresAt ?? this.linkExpiresAt,
      isLinkExpired: isLinkExpired ?? this.isLinkExpired,
      checkInIntervalSeconds:
          checkInIntervalSeconds ?? this.checkInIntervalSeconds,
      checkInRemainingSeconds:
          checkInRemainingSeconds ?? this.checkInRemainingSeconds,
      graceRemainingSeconds:
          graceRemainingSeconds ?? this.graceRemainingSeconds,
      alertType: alertType ?? this.alertType,
      alertMessage:
          clearAlertMessage ? null : (alertMessage ?? this.alertMessage),
      lastLat: lastLat ?? this.lastLat,
      lastLng: lastLng ?? this.lastLng,
      nearestStationSummary:
          nearestStationSummary ?? this.nearestStationSummary,
      trustedContacts: trustedContacts ?? this.trustedContacts,
      tripEndedSafelyAt: tripEndedSafelyAt ?? this.tripEndedSafelyAt,
    );
  }
}

class SafetyNotifier extends StateNotifier<SafetyState> {
  Timer? _tickTimer;
  VoidCallback? onStopSharingCallback;
  final HelpPlacesService _helpPlacesService;

  SafetyNotifier(this._helpPlacesService) : super(const SafetyState());

  void startSafeTrip({
    required String rideId,
    required String routeLabel,
    required String vehicleLabel,
    required String partnerLabel,
    required String communityLabel,
    required List<TrustedContact> contacts,
    double? initialLat,
    double? initialLng,
    int checkInIntervalSeconds = 900,
    bool checklistAlreadyCompleted = false,
  }) {
    _tickTimer?.cancel();
    final token =
        'sc_${rideId.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').padRight(6, '0').substring(0, 6)}_${DateTime.now().millisecondsSinceEpoch % 100000}';
    state = SafetyState(
      isTripActive: true,
      isSharingLocation: true,
      checklistCompleted: checklistAlreadyCompleted,
      vehicleVerified: checklistAlreadyCompleted,
      profileSentToContact: checklistAlreadyCompleted,
      rideId: rideId,
      routeLabel: routeLabel,
      vehicleLabel: vehicleLabel,
      partnerLabel: partnerLabel,
      communityLabel: communityLabel,
      shareToken: token,
      linkExpiresAt: DateTime.now().add(const Duration(hours: 2)),
      isLinkExpired: false,
      checkInIntervalSeconds: checkInIntervalSeconds,
      checkInRemainingSeconds: checkInIntervalSeconds,
      graceRemainingSeconds: 0,
      alertType: SafetyAlertType.none,
      lastLat: initialLat,
      lastLng: initialLng,
      trustedContacts: contacts,
    );

    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    refreshNearestStation(
      initialLat ?? AppConstants.defaultLat,
      initialLng ?? AppConstants.defaultLng,
    );
  }

  Future<void> refreshNearestStation(double lat, double lng) async {
    try {
      final result =
          await _helpPlacesService.fetchNearbyHelpPlaces(lat: lat, lng: lng);
      final nearest = result.nearestPolice;
      if (nearest != null) {
        updateNearestStationSummary(
          '${nearest.name} (${nearest.distanceLabel})',
        );
      }
    } catch (_) {}
  }

  void completeChecklist({
    required bool vehicleVerified,
    required bool profileSentToContact,
  }) {
    state = state.copyWith(
      vehicleVerified: vehicleVerified,
      profileSentToContact: profileSentToContact,
      checklistCompleted: vehicleVerified && profileSentToContact,
    );
  }

  void updateLivePosition(double lat, double lng) {
    if (!state.isTripActive || !state.isSharingLocation) return;
    state = state.copyWith(lastLat: lat, lastLng: lng);
  }

  void updateNearestStationSummary(String summary) {
    state = state.copyWith(nearestStationSummary: summary);
  }

  void setCheckInInterval(int seconds) {
    state = state.copyWith(
      checkInIntervalSeconds: seconds,
      checkInRemainingSeconds: seconds,
    );
  }

  void _onTick() {
    if (!state.isTripActive) return;

    // Auto-expire tracking link if expiry reached
    if (!state.isLinkExpired &&
        state.linkExpiresAt != null &&
        DateTime.now().isAfter(state.linkExpiresAt!)) {
      state = state.copyWith(isLinkExpired: true, isSharingLocation: false);
      onStopSharingCallback?.call();
      return;
    }

    // Handle active grace countdown for check-in or deviation
    if (state.alertType == SafetyAlertType.checkInGrace ||
        state.alertType == SafetyAlertType.deviationPrompt) {
      final nextGrace = state.graceRemainingSeconds - 1;
      if (nextGrace <= 0) {
        final reason = state.alertType == SafetyAlertType.deviationPrompt
            ? 'Route deviation unanswered — escalated to trusted contacts.'
            : 'Missed check-in after grace period — escalated to trusted contacts.';
        state = state.copyWith(
          graceRemainingSeconds: 0,
          alertType: SafetyAlertType.escalated,
          alertMessage: reason,
        );
      } else {
        state = state.copyWith(graceRemainingSeconds: nextGrace);
      }
      return;
    }

    if (state.alertType == SafetyAlertType.none) {
      final next = state.checkInRemainingSeconds - 1;
      if (next <= 0) {
        state = state.copyWith(
          checkInRemainingSeconds: 0,
          graceRemainingSeconds: 60,
          alertType: SafetyAlertType.checkInGrace,
          alertMessage: 'Check-in due! Tap "I\'m OK" within 60s.',
        );
      } else {
        state = state.copyWith(checkInRemainingSeconds: next);
      }
    }
  }

  void triggerCheckInPromptNow({int graceSeconds = 60}) {
    if (!state.isTripActive) return;
    state = state.copyWith(
      checkInRemainingSeconds: 0,
      graceRemainingSeconds: graceSeconds,
      alertType: SafetyAlertType.checkInGrace,
      alertMessage: 'Check-in due! Tap "I\'m OK" within ${graceSeconds}s.',
    );
  }

  void triggerRouteDeviation({int graceSeconds = 45}) {
    if (!state.isTripActive) return;
    if (state.alertType == SafetyAlertType.sos ||
        state.alertType == SafetyAlertType.escalated) {
      return;
    }
    state = state.copyWith(
      graceRemainingSeconds: graceSeconds,
      alertType: SafetyAlertType.deviationPrompt,
      alertMessage:
          'You seem off the planned route (>500m). Are you OK? Confirm within ${graceSeconds}s.',
    );
  }

  void confirmImOk() {
    state = state.copyWith(
      checkInRemainingSeconds: state.checkInIntervalSeconds,
      graceRemainingSeconds: 0,
      alertType: SafetyAlertType.none,
      clearAlertMessage: true,
    );
  }

  void escalateNow(String reason) {
    state = state.copyWith(
      graceRemainingSeconds: 0,
      alertType: SafetyAlertType.escalated,
      alertMessage: reason,
    );
  }

  void triggerSos() {
    state = state.copyWith(
      graceRemainingSeconds: 0,
      alertType: SafetyAlertType.sos,
      alertMessage:
          'SOS Alert active! Share status with trusted contacts or dial 112 / 1091.',
    );
  }

  /// One-tap Stop Sharing: halts location upload & invalidates live link.
  void stopSharing() {
    onStopSharingCallback?.call();
    state = state.copyWith(
      isSharingLocation: false,
      isLinkExpired: true,
    );
  }

  /// Trip end confirmation ("I reached safely") with automatic link expiry.
  void confirmReachedSafely() {
    _tickTimer?.cancel();
    onStopSharingCallback?.call();
    state = state.copyWith(
      isTripActive: false,
      isSharingLocation: false,
      isLinkExpired: true,
      graceRemainingSeconds: 0,
      alertType: SafetyAlertType.none,
      clearAlertMessage: true,
      tripEndedSafelyAt: DateTime.now(),
    );
  }

  String buildShareMessage({bool isAlert = false}) {
    final buffer = StringBuffer();
    if (state.alertType == SafetyAlertType.sos || isAlert) {
      buffer.writeln('🚨 SATHCHALO SAFETY ALERT');
    } else {
      buffer.writeln('🛡️ SathChalo Live Ride Status (Women-Only Community)');
    }
    if (state.routeLabel.isNotEmpty) {
      buffer.writeln('Route: ${state.routeLabel}');
    }
    if (state.vehicleLabel.isNotEmpty) {
      buffer.writeln('Vehicle: ${state.vehicleLabel}');
    }
    if (state.partnerLabel.isNotEmpty) {
      buffer.writeln('Riding with: ${state.partnerLabel}');
    }
    if (state.lastLat != null && state.lastLng != null) {
      final latStr = state.lastLat!.toStringAsFixed(4);
      final lngStr = state.lastLng!.toStringAsFixed(4);
      buffer.writeln('Coords: $latStr, $lngStr');
      if (state.hasActiveShareLink) {
        buffer.writeln(
            'Map Pin: https://www.openstreetmap.org/?mlat=$latStr&mlon=$lngStr#map=16/$latStr/$lngStr');
      }
    }
    if (state.nearestStationSummary != null &&
        state.nearestStationSummary!.isNotEmpty) {
      buffer.writeln('Nearest Police: ${state.nearestStationSummary}');
    }
    if (state.hasActiveShareLink) {
      buffer.writeln('Live link (auto-expires on arrival): ${state.shareUrl}');
    } else {
      buffer.writeln('Status: Trip ended safely / live link expired.');
    }
    return buffer.toString().trim();
  }

  Future<bool> shareViaWhatsApp({bool isAlert = false}) async {
    try {
      final text = Uri.encodeComponent(buildShareMessage(isAlert: isAlert));
      final uri = Uri.parse('https://wa.me/?text=$text');
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  Future<bool> dialEmergency(String number) async {
    try {
      final uri = Uri(scheme: 'tel', path: number);
      return await launchUrl(uri);
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    super.dispose();
  }
}

final safetyProvider = StateNotifierProvider<SafetyNotifier, SafetyState>((ref) {
  return SafetyNotifier(HelpPlacesService(LocalStorageService()));
});

