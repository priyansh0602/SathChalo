import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import '../../../core/constants/app_theme.dart';
import '../../providers/app_providers.dart';
import '../../providers/safety_provider.dart';
import '../../widgets/map_widget.dart';
import '../../widgets/safety_panel.dart';

class DemoSimulatorScreen extends ConsumerStatefulWidget {
  const DemoSimulatorScreen({super.key});

  @override
  ConsumerState<DemoSimulatorScreen> createState() =>
      _DemoSimulatorScreenState();
}

class _DemoSimulatorScreenState extends ConsumerState<DemoSimulatorScreen> {
  AppMapController? _mapCtrl;
  Timer? _simTimer;
  int _stepIdx = 0;
  String _scenario = 'Ready';
  bool _isDeviated = false;

  static const List<LatLng> _routePoints = [
    LatLng(26.9124, 75.7438), // Vaishali Nagar
    LatLng(26.9065, 75.7580),
    LatLng(26.9022, 75.7749), // Sodala
    LatLng(26.8950, 75.7845),
    LatLng(26.8898, 75.7920), // Tonk Phatak
    LatLng(26.8760, 75.8020),
    LatLng(26.8639, 75.8108), // MNIT Jaipur
  ];

  static const LatLng _deviatedPoint = LatLng(26.9240, 75.7960);

  @override
  void dispose() {
    _simTimer?.cancel();
    super.dispose();
  }

  void _ensureTripStarted() {
    final safety = ref.read(safetyProvider);
    final profile = ref.read(authProvider);
    if (!safety.isTripActive) {
      ref.read(safetyProvider.notifier).startSafeTrip(
            rideId: 'demo_sim_trip',
            routeLabel: 'Vaishali Nagar → MNIT Jaipur',
            vehicleLabel: profile?.hasVehicle == true
                ? '${profile!.vehicleNumber} • ${profile.vehicleModel}'
                : 'RJ 14 CW 4821 • Maruti Swift',
            partnerLabel: 'Ananya Verma (MNIT Jaipur)',
            communityLabel: profile?.institutionName ?? 'MNIT Jaipur',
            contacts: profile?.trustedContacts ?? const [],
            initialLat: _routePoints.first.latitude,
            initialLng: _routePoints.first.longitude,
            checkInIntervalSeconds: 30,
            checklistAlreadyCompleted: true,
          );
    }
  }

  void _runNormalTrip() {
    _simTimer?.cancel();
    _ensureTripStarted();
    setState(() {
      _stepIdx = 0;
      _isDeviated = false;
      _scenario = 'Normal Safe Trip';
    });
    ref.read(safetyProvider.notifier).confirmImOk();
    _mapCtrl?.move(_routePoints.first, 13.5);

    _simTimer = Timer.periodic(const Duration(seconds: 2), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_stepIdx >= _routePoints.length - 1) {
        t.cancel();
        setState(() => _scenario = 'Arrived — tap "I Reached Safely"');
        return;
      }
      setState(() => _stepIdx++);
      final pt = _routePoints[_stepIdx];
      ref.read(safetyProvider.notifier).updateLivePosition(pt.latitude, pt.longitude);
      _mapCtrl?.move(pt, 14);
    });
  }

  void _runDeviationScenario() {
    _simTimer?.cancel();
    _ensureTripStarted();
    setState(() {
      _isDeviated = true;
      _scenario = 'Route Deviation (>700m off route)';
    });
    ref
        .read(safetyProvider.notifier)
        .updateLivePosition(_deviatedPoint.latitude, _deviatedPoint.longitude);
    ref.read(safetyProvider.notifier).triggerRouteDeviation(graceSeconds: 15);
    _mapCtrl?.move(_deviatedPoint, 14);
  }

  void _runMissedCheckInScenario() {
    _simTimer?.cancel();
    _ensureTripStarted();
    setState(() {
      _isDeviated = false;
      _scenario = 'Missed Check-In Grace (10s)';
    });
    ref.read(safetyProvider.notifier).triggerCheckInPromptNow(graceSeconds: 10);
  }

  Future<void> _recordDemoArrival() async {
    _simTimer?.cancel();
    final userId = ref.read(authProvider)?.id ?? 'demo_user';
    final inst = ref.read(authProvider)?.institutionName ?? 'MNIT Jaipur';
    await ref.read(localStorageServiceProvider).addRideHistoryEntry(
          userId: userId,
          role: 'passenger',
          originAddress: 'Vaishali Nagar, Jaipur',
          destinationAddress: 'MNIT Jaipur, JLN Marg',
          distanceKm: 8.6,
          fuelSavedInr: 45,
          partnerName: 'Ananya Verma',
          ratingGiven: 5,
          institutionName: inst,
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Safe arrival saved to your private Ride History & link expired.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final safety = ref.watch(safetyProvider);
    final currentPos = _isDeviated ? _deviatedPoint : _routePoints[_stepIdx];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Trip Safety Simulator'),
      ),
      body: Column(
        children: [
          // ── Map Preview ──
          SizedBox(
            height: 210,
            child: Stack(
              children: [
                MapWidget(
                  initialPosition: currentPos,
                  zoom: 13.2,
                  onMapCreated: (c) => _mapCtrl = c,
                  polylines: [
                    MapPolylineData(
                      id: 'sim_route',
                      points: _routePoints,
                      color: AppTheme.primary,
                      width: 5,
                    ),
                  ],
                  markers: [
                    MapPinData(
                      id: 'sim_start',
                      point: _routePoints.first,
                      hue: MapPinData.hueGreen,
                      title: 'Start',
                    ),
                    MapPinData(
                      id: 'sim_end',
                      point: _routePoints.last,
                      hue: MapPinData.hueRed,
                      title: 'Destination',
                    ),
                    MapPinData(
                      id: 'sim_car',
                      point: currentPos,
                      hue: _isDeviated
                          ? MapPinData.hueRed
                          : MapPinData.hueAzure,
                      title: _isDeviated ? 'Deviated' : 'Live Ride',
                    ),
                  ],
                ),
                Positioned(
                  top: 10,
                  left: 10,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.78),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      'Scenario: $_scenario',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // ── Controls + Safety Panel ──
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Run Hackathon Demo Scenario',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _runNormalTrip,
                          icon: const Icon(Icons.play_arrow_rounded, size: 18),
                          label: const Text('Normal Trip',
                              style: TextStyle(fontSize: 12)),
                          style: ElevatedButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            backgroundColor: AppTheme.accentGreen,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _runDeviationScenario,
                          icon: const Icon(Icons.alt_route_rounded, size: 18),
                          label: const Text('Deviation',
                              style: TextStyle(fontSize: 12)),
                          style: ElevatedButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            backgroundColor: AppTheme.warning,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _runMissedCheckInScenario,
                          icon: const Icon(Icons.timer_off_outlined, size: 18),
                          label: const Text('Missed Check',
                              style: TextStyle(fontSize: 12)),
                          style: ElevatedButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            backgroundColor: AppTheme.errorRed,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (safety.isTripActive)
                    SafetyPanel(
                      onReachedSafely: _recordDemoArrival,
                    )
                  else
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppTheme.divider),
                      ),
                      child: const Text(
                        'Tap any scenario above to launch the live Safety Panel (Check-in timer, Route deviation prompt, SOS, 112/1091, Contact Web View, and Auto-Expiring Link).',
                        style: TextStyle(
                            fontSize: 13, color: AppTheme.textSecondary),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

