// lib/presentation/screens/driver/searching_riders_screen.dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_theme.dart';
import '../../../data/models/profile_model.dart';
import '../../providers/driver_provider.dart';
import '../../providers/app_providers.dart';
import '../../providers/map_provider.dart';
import 'active_ride_screen.dart';

class SearchingRidersScreen extends ConsumerStatefulWidget {
  final RideModel ride;
  final List<Map<String, dynamic>> initialPassengers;

  const SearchingRidersScreen({
    super.key,
    required this.ride,
    this.initialPassengers = const [],
  });

  @override
  ConsumerState<SearchingRidersScreen> createState() =>
      _SearchingRidersScreenState();
}

class _SearchingRidersScreenState extends ConsumerState<SearchingRidersScreen>
    with TickerProviderStateMixin {
  late AnimationController _pulseCtrl;
  late AnimationController _fadeCtrl;
  late Animation<double> _fadeAnim;

  int _dotCount = 1;
  Timer? _dotTimer;

  @override
  void initState() {
    super.initState();

    // Pulsing radar animation (2s loop)
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat();

    // Fade-in for content
    _fadeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _fadeAnim = CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeOut);

    // Animated dots "Searching..."
    _dotTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted) setState(() => _dotCount = (_dotCount % 3) + 1);
    });

    WidgetsBinding.instance.addPostFrameCallback((_) => _syncRide());
  }

  Future<void> _syncRide() async {
    try {
      final profile = ref.read(authProvider);
      final rideWithDriver = widget.ride.copyWith(driver: profile);

      ref.read(driverProvider.notifier).syncRide(
            rideWithDriver.toEntity(),
            widget.initialPassengers,
          );

      // Also prepare the map provider for when dashboard opens
      ref.read(mapProvider.notifier).showActiveRide(rideWithDriver.toEntity());
    } catch (e) {
      debugPrint('SearchingRidersScreen syncRide error: $e');
    }

    // Start fade-in
    if (mounted) _fadeCtrl.forward();
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _fadeCtrl.dispose();
    _dotTimer?.cancel();
    super.dispose();
  }

  void _navigateToDashboard() {
    final driverState = ref.read(driverProvider);
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => ActiveRideScreen(
          initialRide: driverState.activeRide ?? widget.ride.toEntity(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final driverState = ref.watch(driverProvider);
    final pendingCount =
        driverState.rideBookings.where((b) => b.isPending).length;
    final acceptedCount = driverState.rideBookings
        .where((b) => b.isAccepted || b.isActive)
        .length;
    final bottom = MediaQuery.of(context).padding.bottom;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: FadeTransition(
          opacity: _fadeAnim,
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(20, 16, 20, bottom + 16),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (constraints.maxHeight - bottom - 32).clamp(0.0, double.infinity),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    // ── Top Row ──
                    Row(
                      children: [
                        GestureDetector(
                          onTap: () => Navigator.pop(context),
                          child: Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                              boxShadow: AppTheme.cardShadow,
                            ),
                            child: const Icon(Icons.arrow_back_rounded,
                                color: AppTheme.textPrimary, size: 20),
                          ),
                        ),
                        const Spacer(),
                        _liveBadge(),
                      ],
                    ),

                    // ── Centered Main Body ──
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // ── Incoming Requests FIRST (immediately visible without scrolling) ──
                          if (pendingCount > 0) ...[
                            _pendingBanner(pendingCount),
                            const SizedBox(height: 12),
                            ...driverState.rideBookings
                                .where((b) => b.isPending)
                                .map((b) {
                              final maps = ref.read(mapsServiceProvider);
                              final pts = maps.decodePolyline(widget.ride.routePolyline);
                              final distM = maps.minDistanceToRouteMeters(
                                point: b.pickupLocation,
                                polylinePoints: pts,
                              );
                              final distLabel = distM.isFinite
                                  ? '${distM.round()}m from your route'
                                  : 'Along your route';
                              return Container(
                                margin: const EdgeInsets.only(bottom: 10),
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(16),
                                  boxShadow: AppTheme.cardShadow,
                                  border: Border.all(
                                      color: AppTheme.accentGreen.withValues(alpha: 0.45)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            b.passengerName ?? 'Rider Request',
                                            style: const TextStyle(
                                              color: AppTheme.textPrimary,
                                              fontWeight: FontWeight.w800,
                                              fontSize: 15,
                                            ),
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFE6F7ED),
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            distLabel,
                                            style: const TextStyle(
                                              color: Color(0xFF0E6B2F),
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      '${b.pickupAddress} → ${b.dropoffAddress}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: AppTheme.textSecondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: OutlinedButton(
                                            onPressed: () => ref
                                                .read(driverProvider.notifier)
                                                .rejectBooking(b.id),
                                            style: OutlinedButton.styleFrom(
                                              minimumSize: const Size(0, 44),
                                              foregroundColor: AppTheme.errorRed,
                                              side: const BorderSide(
                                                  color: AppTheme.errorRed),
                                            ),
                                            child: const Text('Decline'),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          flex: 2,
                                          child: ElevatedButton(
                                            onPressed: () async {
                                              await ref
                                                  .read(driverProvider.notifier)
                                                  .acceptBooking(b.id);
                                              if (mounted) _navigateToDashboard();
                                            },
                                            style: ElevatedButton.styleFrom(
                                              minimumSize: const Size(0, 44),
                                              backgroundColor: AppTheme.accentGreen,
                                              foregroundColor: Colors.white,
                                            ),
                                            child: const Text(
                                              'Accept & Pick Up',
                                              style: TextStyle(fontWeight: FontWeight.w700),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              );
                            }),
                            const SizedBox(height: 16),
                          ] else ...[
                            // ── Radar Animation ──
                            _buildRadar(),
                            const SizedBox(height: 22),

                            // ── Searching text ──
                            Text(
                              'Searching for riders${'.' * _dotCount}',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: AppTheme.textPrimary,
                                fontSize: 23,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.5,
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Passengers within 1.5 km of every point on your route can join',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: AppTheme.textSecondary,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 24),
                          ],

                          // ── Route Summary Card ──
                          _routeSummaryCard(),
                          const SizedBox(height: 14),

                          // ── Stats Row ──
                          Row(
                            children: [
                              _statChip(
                                icon: Icons.people_alt_rounded,
                                label: 'Nearby',
                                value: '${driverState.passengersOnRoute.length}',
                                color: AppTheme.accentBlue,
                              ),
                              const SizedBox(width: 10),
                              _statChip(
                                icon: Icons.notifications_active_rounded,
                                label: 'Requests',
                                value: '$pendingCount',
                                color: AppTheme.warningYellow,
                              ),
                              const SizedBox(width: 10),
                              _statChip(
                                icon: Icons.check_circle_rounded,
                                label: 'Confirmed',
                                value: '$acceptedCount',
                                color: AppTheme.accentGreen,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    // ── View Dashboard Button ──
                    SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: ElevatedButton(
                        onPressed: _navigateToDashboard,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          elevation: 0,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.dashboard_rounded, size: 20),
                            const SizedBox(width: 8),
                            Text(
                              pendingCount > 0
                                  ? 'View Requests ($pendingCount)'
                                  : 'Open Ride Dashboard',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── Radar Widget (inline, no separate class to avoid AnimatedBuilder issues)
  Widget _buildRadar() {
    return AnimatedBuilder(
      animation: _pulseCtrl,
      builder: (context, _) {
        final v = _pulseCtrl.value;
        final v2 = (v + 0.5) % 1.0;
        return SizedBox(
          width: 100,
          height: 100,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Ring 1
              Transform.scale(
                scale: 0.4 + v * 0.9,
                child: Container(
                  width: 100,
                  height: 100,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppTheme.accentGreen
                          .withValues(alpha: 0.5 * (1 - v)),
                      width: 2.5,
                    ),
                  ),
                ),
              ),
              // Ring 2
              Transform.scale(
                scale: 0.4 + v2 * 0.9,
                child: Container(
                  width: 100,
                  height: 100,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppTheme.accentGreen
                          .withValues(alpha: 0.35 * (1 - v2)),
                      width: 1.5,
                    ),
                  ),
                ),
              ),
              // Glow
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppTheme.accentGreen.withValues(alpha: 0.12),
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.accentGreen.withValues(alpha: 0.25),
                      blurRadius: 24,
                      spreadRadius: 6,
                    ),
                  ],
                ),
              ),
              // Center icon
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppTheme.accentGreen,
                ),
                child: const Icon(Icons.wifi_tethering_rounded,
                    color: Colors.white, size: 24),
              ),
            ],
          ),
        );
      },
    );
  }

  // ── Live badge
  Widget _liveBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFE6F7ED),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.accentGreen.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: const BoxDecoration(
              color: AppTheme.accentGreen,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          const Text(
            'RIDE LIVE',
            style: TextStyle(
              color: Color(0xFF0E6B2F),
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }

  // ── Route Summary Card
  Widget _routeSummaryCard() {
    final ride = widget.ride;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.divider),
        boxShadow: AppTheme.cardShadow,
      ),
      child: Row(
        children: [
          // Route dots column
          Column(
            children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: AppTheme.accentGreen.withValues(alpha: 0.2),
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: AppTheme.accentGreen, width: 2.5),
                ),
              ),
              Container(
                width: 2,
                height: 28,
                color: AppTheme.divider,
              ),
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: AppTheme.errorRed.withValues(alpha: 0.2),
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: AppTheme.errorRed, width: 2.5),
                ),
              ),
            ],
          ),
          const SizedBox(width: 14),
          // Addresses
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ride.originAddress,
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 18),
                Text(
                  ride.destinationAddress,
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          // Vehicle & price badge
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFFE6F7ED),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      ride.vehicleType == 'bike'
                          ? Icons.two_wheeler_rounded
                          : Icons.directions_car_rounded,
                      color: const Color(0xFF0E6B2F),
                      size: 15,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '${ride.availableSeats} seat${ride.availableSeats != 1 ? 's' : ''}',
                      style: const TextStyle(
                        color: Color(0xFF0E6B2F),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                ride.pricePerSeat != null && ride.pricePerSeat! > 0
                    ? '₹${ride.pricePerSeat!.toStringAsFixed(0)}/seat'
                    : 'Free ride',
                style: const TextStyle(
                  color: AppTheme.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── Stat Chip
  Widget _statChip({
    required IconData icon,
    required String label,
    required String value,
    required Color color,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppTheme.divider),
          boxShadow: AppTheme.cardShadow,
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(height: 6),
            Text(
              value,
              style: const TextStyle(
                color: AppTheme.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(
                color: AppTheme.textSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Pending Banner
  Widget _pendingBanner(int count) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8E1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.warningYellow.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppTheme.warningYellow.withValues(alpha: 0.18),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.person_add_alt_1_rounded,
                color: AppTheme.warning, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$count new ride request${count > 1 ? 's' : ''}!',
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  'Tap Accept & Pick Up below to share live location',
                  style: TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
