// lib/presentation/screens/driver/active_ride_screen.dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/app_theme.dart';
import '../../../data/models/map_models.dart';
import '../../../domain/entities/ride.dart';
import '../../providers/app_providers.dart';
import '../../providers/driver_provider.dart';
import '../../providers/map_provider.dart';
import '../../providers/safety_provider.dart';
import '../../widgets/in_app_nav_card.dart';
import '../../widgets/map_widget.dart';
import '../../widgets/booking_request_card.dart';
import '../../widgets/rating_dialog.dart';
import '../../widgets/safety_panel.dart';
import '../home/home_screen.dart';

class ActiveRideScreen extends ConsumerStatefulWidget {
  final Ride? initialRide;
  const ActiveRideScreen({super.key, this.initialRide});

  @override
  ConsumerState<ActiveRideScreen> createState() => _ActiveRideScreenState();
}

class _ActiveRideScreenState extends ConsumerState<ActiveRideScreen> {
  Timer? _locationTimer;
  StreamSubscription<Position>? _navLocationSub;
  MapNotifier? _mapNotifier;
  String? _lastNavKey;
  LatLng? _lastRoutedFrom;
  List<LatLng> _navRoutePoints = const [];
  List<RouteStep> _navRouteSteps = const [];
  final List<LatLng> _followedBreadcrumbPoints = [];
  double? _liveDistanceMeters;
  double _driverHeading = 0;
  bool _inAppNavMode = true;
  bool _hasStartedLocationUpload = false;
  bool _hasFittedInitialRide = false;

  @override
  void initState() {
    super.initState();
    _mapNotifier = ref.read(mapProvider.notifier);

    final driverNotifier = ref.read(driverProvider.notifier);
    driverNotifier.onDeviationDetected = () {
      if (mounted) {
        ref.read(safetyProvider.notifier).triggerRouteDeviation();
      }
    };

    if (widget.initialRide != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final ride = widget.initialRide!;
        final current = ref.read(driverProvider);
        if (current.activeRide?.id != ride.id) {
          ref.read(driverProvider.notifier).syncRide(ride);
        }
        if (!_hasFittedInitialRide) {
          _hasFittedInitialRide = true;
          ref.read(mapProvider.notifier).showActiveRide(ride);
        }
        _ensureLiveTrackerStarted();
        _refreshNavigationToTarget(fitBounds: true);
      });
    }
  }

  Future<void> _ensureLiveTrackerStarted() async {
    final driverState = ref.read(driverProvider);
    final ride = driverState.activeRide ?? widget.initialRide;
    if (ride == null) return;

    if (!_hasStartedLocationUpload) {
      _hasStartedLocationUpload = true;
      final profile = ref.read(authProvider);
      _mapNotifier?.startLocationUpload(ride.id, driverId: profile?.id);
    }

    if (_navLocationSub != null) return;
    try {
      final maps = ref.read(mapsServiceProvider);
      await maps.requestLocationPermission();
      final pos = await maps.getCurrentPosition();
      if (pos != null && mounted) {
        _driverHeading = pos.heading;
        _refreshNavigationToTarget(
          driverPosOverride: LatLng(pos.latitude, pos.longitude),
          fitBounds: true,
        );
      }
      _navLocationSub = maps.getLocationStream().listen((pos) {
        if (!mounted) return;
        if (pos.heading.isFinite && pos.heading >= 0) {
          _driverHeading = pos.heading;
        }
        _refreshNavigationToTarget(
          driverPosOverride: LatLng(pos.latitude, pos.longitude),
        );
      }, onError: (_) {});
    } catch (_) {}
  }

  ({
    LatLng target,
    String title,
    String address,
    bool isPickupLeg,
    Booking? activeBooking,
  })? _resolveCurrentTarget(DriverState state) {
    final ride = state.activeRide ?? widget.initialRide;
    if (ride == null) return null;
    final accepted =
        state.rideBookings.where((b) => b.isAccepted || b.isActive).toList();
    if (accepted.isNotEmpty) {
      final pickupPending = accepted.where((b) => !b.otpVerified).toList();
      if (pickupPending.isNotEmpty) {
        final b = pickupPending.first;
        return (
          target: b.pickupLocation,
          title: 'Pick up ${b.passengerName ?? 'Passenger'}',
          address: b.pickupAddress,
          isPickupLeg: true,
          activeBooking: b,
        );
      }
      final dropoffLeg = accepted.first;
      return (
        target: dropoffLeg.dropoffLocation,
        title: 'Drop off ${dropoffLeg.passengerName ?? 'Passenger'}',
        address: dropoffLeg.dropoffAddress,
        isPickupLeg: false,
        activeBooking: dropoffLeg,
      );
    }
    return (
      target: ride.destination,
      title: 'Destination',
      address: ride.destinationAddress,
      isPickupLeg: false,
      activeBooking: null,
    );
  }

  Future<void> _refreshNavigationToTarget({
    LatLng? driverPosOverride,
    bool fitBounds = false,
  }) async {
    if (!mounted) return;
    final driverState = ref.read(driverProvider);
    final info = _resolveCurrentTarget(driverState);
    if (info == null) return;

    final mapState = ref.read(mapProvider);
    final driverPos = driverPosOverride ??
        mapState.currentLocation ??
        driverState.activeRide?.origin ??
        widget.initialRide?.origin;
    if (driverPos == null) return;

    final maps = ref.read(mapsServiceProvider);
    final distMeters = maps.calculateDistance(driverPos, info.target);
    if (_followedBreadcrumbPoints.isEmpty ||
        maps.calculateDistance(_followedBreadcrumbPoints.last, driverPos) >= 10) {
      _followedBreadcrumbPoints.add(driverPos);
    }
    if (mounted) {
      setState(() => _liveDistanceMeters = distMeters);
    }

    final navKey =
        '${info.isPickupLeg}_${info.target.latitude.toStringAsFixed(5)}_${info.target.longitude.toStringAsFixed(5)}';
    final movedMeters = _lastRoutedFrom == null
        ? double.infinity
        : maps.calculateDistance(driverPos, _lastRoutedFrom!);
    final shouldFetchRoute =
        _lastNavKey != navKey || movedMeters > 60 || _navRoutePoints.isEmpty;

    if (shouldFetchRoute) {
      _lastNavKey = navKey;
      _lastRoutedFrom = driverPos;
      try {
        final routes = await maps.getRouteOptions(
          origin: driverPos,
          destination: info.target,
          alternatives: 1,
        );
        if (routes.isNotEmpty && mounted) {
          _navRoutePoints = routes.first.polylinePoints;
          _navRouteSteps = routes.first.steps;
        }
      } catch (_) {}
    }

    if (!mounted) return;
    final plannedPoly = driverState.activeRide?.routePolyline ??
        widget.initialRide?.routePolyline ??
        '';
    final plannedPoints =
        plannedPoly.isNotEmpty ? maps.decodePolyline(plannedPoly) : const <LatLng>[];

    _mapNotifier?.showLiveNavigationToTarget(
      driverPos: driverPos,
      target: info.target,
      targetTitle: info.title,
      targetAddress: info.address,
      routePoints: _navRoutePoints,
      plannedRoutePoints: plannedPoints,
      followedPoints: List<LatLng>.from(_followedBreadcrumbPoints),
      isPickupLeg: info.isPickupLeg,
      fitBounds: fitBounds || !_inAppNavMode || movedMeters == double.infinity,
      followNavCamera: _inAppNavMode && !fitBounds,
      bearing: _driverHeading,
    );
  }

  void _toggleInAppNavMode() {
    setState(() => _inAppNavMode = !_inAppNavMode);
    _refreshNavigationToTarget(fitBounds: !_inAppNavMode);
  }

  void _startActiveSafetyAndLocation(Ride ride) {
    final profile = ref.read(authProvider);
    final driverId = profile?.id;
    _mapNotifier?.startLocationUpload(ride.id, driverId: driverId);

    final safetyNotifier = ref.read(safetyProvider.notifier);
    safetyNotifier.onStopSharingCallback = () {
      _mapNotifier?.stopLocationUpload();
    };
    if (!ref.read(safetyProvider).isTripActive) {
      safetyNotifier.startSafeTrip(
        rideId: ride.id,
        routeLabel: '${ride.originAddress} → ${ride.destinationAddress}',
        vehicleLabel:
            '${profile?.vehicleNumber ?? ride.vehiclePlate ?? ''} ${profile?.vehicleModel ?? ride.vehicleModel ?? ''}'
                .trim(),
        partnerLabel: ride.driverName,
        communityLabel: profile?.institutionName ?? 'Verified Community',
        contacts: profile?.trustedContacts ?? const [],
        initialLat: ride.origin.latitude,
        initialLng: ride.origin.longitude,
        checklistAlreadyCompleted: true,
      );
    }
  }

  @override
  void dispose() {
    _locationTimer?.cancel();
    _navLocationSub?.cancel();
    _mapNotifier?.stopLocationUpload();
    super.dispose();
  }

  Future<void> _callPassenger(String phone) async {
    final cleaned = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (cleaned.isEmpty || phone.contains('•')) return;
    final uri = Uri.parse('tel:$cleaned');
    try {
      await launchUrl(uri);
    } catch (_) {
      if (mounted) {
        _showErrorSnack(context, 'Could not launch phone dialer');
      }
    }
  }

  Future<void> _openOtpModal(Booking booking) async {
    final verified = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _OtpVerificationSheet(
        passengerName: booking.passengerName ?? 'Passenger',
        onVerify: (code) =>
            ref.read(driverProvider.notifier).verifyOtp(booking.id, code),
      ),
    );

    if (verified == true && mounted) {
      // Wait for modal route reverse-transition frame before mutating parent map & safety state
      await Future<void>.delayed(const Duration(milliseconds: 120));
      if (!mounted) return;
      _navRoutePoints = const [];
      _lastNavKey = null;
      await _refreshNavigationToTarget(fitBounds: true);
      final ride = ref.read(driverProvider).activeRide;
      if (ride != null && mounted) {
        _startActiveSafetyAndLocation(ride);
      }
      if (mounted) {
        _showSuccessSnack(
            context, 'OTP verified! Following live route to destination.');
      }
    }
  }

  void _showSuccessSnack(BuildContext context, String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: AppTheme.successGreen,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  void _showErrorSnack(BuildContext context, String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: AppTheme.errorRed,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final driverState = ref.watch(driverProvider);
    final mapState = ref.watch(mapProvider);

    // Update live route whenever ride bookings change (e.g. pickup accepted or OTP verified)
    ref.listen(driverProvider.select((s) => s.rideBookings), (prev, next) {
      Future.microtask(() {
        if (!mounted) return;
        _ensureLiveTrackerStarted();
        _refreshNavigationToTarget(fitBounds: true);
      });
    });

    // Only share GPS location while trip is ACTIVE (isOnRide == true)
    ref.listen(driverProvider.select((s) => s.isOnRide), (prev, next) {
      final ride = ref.read(driverProvider).activeRide;
      if (next && ride != null && prev != true) {
        Future.microtask(() {
          if (mounted) _startActiveSafetyAndLocation(ride);
        });
      }
    });

    // Forward live location coordinates to safety view only while sharing
    ref.listen(mapProvider.select((s) => s.currentLocation), (prev, next) {
      if (next != null && ref.read(safetyProvider).isSharingLocation) {
        ref
            .read(safetyProvider.notifier)
            .updateLivePosition(next.latitude, next.longitude);
      }
    });

    if (driverState.activeRide == null) {
      // If we have an initialRide, give it time to sync rather than showing blank
      if (widget.initialRide != null) {
        return _buildSyncingScreen();
      }
      return _buildLoadingScreen();
    }

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SizedBox.expand(
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Full-screen Map (camera padded between top nav card & bottom sheet so route sits centered)
            MapWidget(
              markers: mapState.markers,
              polylines: mapState.polylines,
              circles: mapState.circles,
              userLocation: mapState.currentLocation,
              padding: const EdgeInsets.fromLTRB(12, 130, 12, 320),
              initialPosition: mapState.currentLocation ??
                  driverState.activeRide?.origin ??
                  const LatLng(26.9124, 75.7873),
              onMapCreated: (ctrl) {
                ref.read(mapProvider.notifier).setMapController(ctrl);
                _refreshNavigationToTarget(fitBounds: true);
              },
            ),

            // Top bar + Live Target Navigation Card
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          _topChip(
                            icon: Icons.radio_button_checked,
                            label: 'LIVE',
                            color: AppTheme.errorRed,
                          ),
                          const Spacer(),
                          _topChip(
                            icon: Icons.directions_car_rounded,
                            label: driverState.activeRide?.vehicleInfo.isNotEmpty == true
                                ? driverState.activeRide!.vehicleInfo
                                : 'Your Vehicle',
                            color: AppTheme.accentGreen,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (_resolveCurrentTarget(driverState) != null)
                        _buildLiveNavigationCard(
                          _resolveCurrentTarget(driverState)!,
                        ),
                    ],
                  ),
                ),
              ),
            ),

            // Bottom Panel — anchored at bottom
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: _buildBottomPanel(context, driverState),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLiveNavigationCard(
    ({
      LatLng target,
      String title,
      String address,
      bool isPickupLeg,
      Booking? activeBooking,
    }) info,
  ) {
    final mapState = ref.watch(mapProvider);
    final driverState = ref.read(driverProvider);
    final currentPos = mapState.currentLocation ??
        driverState.activeRide?.origin ??
        widget.initialRide?.origin ??
        info.target;
    final nextStep = RouteOption.resolveNextStep(
      currentPos: currentPos,
      steps: _navRouteSteps,
      target: info.target,
      targetLabel: info.title,
    );

    return InAppNavCard(
      isPickupLeg: info.isPickupLeg,
      phaseLabel: info.isPickupLeg ? 'NAV TO PICKUP' : 'FOLLOWING PATH',
      distanceMeters: _liveDistanceMeters,
      targetTitle: info.title,
      targetAddress: info.address,
      nextStep: nextStep,
      isFollowingNav: _inAppNavMode,
      onToggleNavMode: _toggleInAppNavMode,
      onRecenter: () => _refreshNavigationToTarget(fitBounds: !_inAppNavMode),
    );
  }

  Widget _topChip({
    required IconData icon,
    required String label,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: AppTheme.cardShadow,
        border: Border.all(color: AppTheme.divider),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 14),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
                color: AppTheme.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomPanel(BuildContext context, DriverState state) {
    final pending = state.rideBookings.where((b) => b.isPending).toList();
    final accepted =
        state.rideBookings.where((b) => b.isAccepted || b.isActive).toList();
    final awaitingOtp = accepted.where((b) => !b.otpVerified).toList();
    final onTripVerified = accepted.where((b) => b.otpVerified || b.isActive).toList();
    final bool tripStarted = onTripVerified.isNotEmpty || state.isOnRide;

    final String headerTitle;
    if (tripStarted) {
      headerTitle = 'On Trip • Following Route';
    } else if (awaitingOtp.isNotEmpty) {
      headerTitle = 'Pickup • Verify Passenger OTP';
    } else if (pending.isNotEmpty) {
      headerTitle = 'New Rider Request';
    } else {
      headerTitle = 'Ride Live • Searching Riders';
    }

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.45,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: AppTheme.bottomSheetShadow,
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 10),

              // Header
              Row(
                children: [
                  Expanded(
                    child: Text(
                      headerTitle,
                      style: const TextStyle(
                        color: AppTheme.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE6F7ED),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.person_rounded,
                            color: Color(0xFF0E6B2F), size: 14),
                        const SizedBox(width: 4),
                        Text(
                          '${accepted.length}/${state.availableSeats}',
                          style: const TextStyle(
                            color: Color(0xFF0E6B2F),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Scrollable middle details
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Incoming pending requests
                      if (pending.isNotEmpty) ...[
                        const Text(
                          'New Requests',
                          style: TextStyle(
                              color: AppTheme.textSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 170,
                          child: _buildRequestsList(context, state),
                        ),
                        const SizedBox(height: 10),
                      ],

                      // Accepted / On-board passenger cards
                      if (accepted.isNotEmpty) ...[
                        ...accepted.map((b) => _buildOlaDriverPassengerCard(b, state)),
                      ] else if (pending.isEmpty) ...[
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            child: Column(
                              children: [
                                const _SearchingIndicator(),
                                const SizedBox(height: 10),
                                const Text(
                                  'Matching passengers within 1.5 km corridor...',
                                  style: TextStyle(
                                      color: AppTheme.textSecondary,
                                      fontSize: 13),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],

                      if (tripStarted) ...[
                        const SizedBox(height: 6),
                        SafetyPanel(
                          darkMode: false,
                          onStopSharing: () => _mapNotifier?.stopLocationUpload(),
                          onReachedSafely: () => _finishTripWithRating(state),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 10),

              // Pinned Bottom CTAs (always visible, never clipped)
              if (awaitingOtp.isNotEmpty) ...[
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton.icon(
                    onPressed: () => _openOtpModal(awaitingOtp.first),
                    icon: const Icon(Icons.lock_open_rounded, size: 19),
                    label: Text(
                      'Arrived • Enter ${awaitingOtp.first.passengerName?.split(' ').first ?? 'Rider'}\'s OTP',
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w800),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.accentGreen,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],

              if (tripStarted)
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton.icon(
                    onPressed: () => _finishTripWithRating(state),
                    icon: const Icon(Icons.check_circle_rounded, size: 19),
                    label: const Text(
                      'Complete Ride & Reach Destination',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                )
              else
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: OutlinedButton.icon(
                    onPressed: () => _confirmEndRide(context),
                    icon: const Icon(Icons.stop_circle_outlined,
                        color: AppTheme.errorRed, size: 18),
                    label: const Text('End Ride',
                        style: TextStyle(
                            color: AppTheme.errorRed,
                            fontWeight: FontWeight.w700)),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: AppTheme.errorRed),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOlaDriverPassengerCard(Booking booking, DriverState state) {
    final name = (booking.passengerName?.trim().isNotEmpty == true)
        ? booking.passengerName!.trim()
        : 'Passenger';
    final initial = name.substring(0, 1).toUpperCase();
    final canCall = booking.passengerPhone != null &&
        booking.passengerPhone!.trim().isNotEmpty &&
        !booking.passengerPhone!.contains('•');

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.background,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: booking.otpVerified
              ? AppTheme.accentGreen
              : AppTheme.divider,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: AppTheme.primary,
                child: Text(
                  initial,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppTheme.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        if (booking.passengerRating != null) ...[
                          const Icon(Icons.star_rounded,
                              color: Colors.amber, size: 14),
                          Text(
                            booking.passengerRating!.toStringAsFixed(1),
                            style: const TextStyle(
                                color: AppTheme.textSecondary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      booking.otpVerified
                          ? 'OTP Verified • In Ride'
                          : 'Waiting for 4-digit OTP at pickup',
                      style: TextStyle(
                        color: booking.otpVerified
                            ? const Color(0xFF0E6B2F)
                            : AppTheme.warning,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              if (canCall)
                IconButton(
                  tooltip: 'Call Passenger',
                  onPressed: () => _callPassenger(booking.passengerPhone!),
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xFFE6F7ED),
                  ),
                  icon: const Icon(Icons.call_rounded,
                      color: Color(0xFF0E6B2F), size: 18),
                ),
              if (state.pricePerSeat > 0) ...[
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppTheme.divider),
                  ),
                  child: Text(
                    '₹${state.pricePerSeat.toStringAsFixed(0)}',
                    style: const TextStyle(
                      color: AppTheme.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(Icons.my_location_rounded,
                  size: 13, color: Color(0xFF2563EB)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  booking.pickupAddress,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: AppTheme.textSecondary, fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              const Icon(Icons.flag_rounded,
                  size: 13, color: AppTheme.accentGreen),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  booking.dropoffAddress,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: AppTheme.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          if (!booking.otpVerified) ...[
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () =>
                    ref.read(driverProvider.notifier).rejectBooking(booking.id),
                style: TextButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.close,
                    size: 14, color: AppTheme.errorRed),
                label: const Text('Cancel Pickup',
                    style: TextStyle(
                        color: AppTheme.errorRed,
                        fontSize: 11,
                        fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRequestsList(BuildContext context, DriverState state) {
    final pending = state.rideBookings.where((b) => b.isPending).toList();
    if (pending.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _SearchingIndicator(),
            const SizedBox(height: 16),
            Text(
              state.passengersOnRoute.isNotEmpty
                  ? 'Matched ${state.passengersOnRoute.length} potential passengers!'
                  : 'Searching for people near your route...',
              style: TextStyle(
                color: Colors.white.withOpacity(0.9),
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              state.passengersOnRoute.isNotEmpty
                  ? 'They will see your ride in their search results'
                  : 'Matching passengers within 1.5 km corridor',
              style: TextStyle(
                color: Colors.white.withOpacity(0.3),
                fontSize: 12,
              ),
            ),
          ],
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      itemCount: pending.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) => BookingRequestCard(
        booking: pending[i],
        onAccept: () =>
            ref.read(driverProvider.notifier).acceptBooking(pending[i].id),
        onReject: () =>
            ref.read(driverProvider.notifier).rejectBooking(pending[i].id),
      ),
    );
  }



  void _confirmEndRide(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A1A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('End ride?',
            style: TextStyle(
                color: Colors.white, fontWeight: FontWeight.w700)),
        content: Text(
          'This will mark the ride as complete.',
          style: TextStyle(color: Colors.white.withOpacity(0.5)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel',
                style: TextStyle(color: Colors.white.withOpacity(0.5))),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              ref.read(safetyProvider.notifier).confirmReachedSafely();
              _mapNotifier?.stopLocationUpload();
              await _finishTripWithRating(ref.read(driverProvider));
            },
            child: const Text('End Ride',
                style: TextStyle(
                    color: AppTheme.errorRed,
                    fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  Future<void> _finishTripWithRating(DriverState state) async {
    final ride = state.activeRide;
    final profile = ref.read(authProvider);
    final accepted = state.rideBookings
        .where((b) => b.isAccepted || b.isActive)
        .toList();
    final passengerName = accepted.isNotEmpty
        ? (accepted.first.passengerName ?? 'Passenger')
        : 'Community Passenger';

    int? givenRating;
    String? givenFeedback;
    if (mounted && accepted.isNotEmpty) {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => RatingDialog(
          partnerName: passengerName,
          isDriver: false,
          onSubmit: (rating, feedback) {
            givenRating = rating > 0 ? rating : null;
            givenFeedback = feedback;
          },
        ),
      );
    }

    if (profile != null && ride != null) {
      await ref.read(localStorageServiceProvider).addRideHistoryEntry(
            userId: profile.id,
            role: 'driver',
            originAddress: ride.originAddress,
            destinationAddress: ride.destinationAddress,
            distanceKm: 8.0,
            fuelSavedInr: 40,
            partnerName: passengerName,
            ratingGiven: givenRating,
            feedback: givenFeedback,
            institutionName: profile.institutionName,
          );
      if (givenRating != null && accepted.isNotEmpty) {
        await ref.read(supabaseDataSourceProvider).submitRating(
              rideId: ride.id,
              raterId: profile.id,
              rateeId: accepted.first.passengerId,
              rating: givenRating!,
              feedback: givenFeedback,
            );
      }
    }

    await ref.read(driverProvider.notifier).endRide();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const HomeScreen()),
      (_) => false,
    );
  }

  Widget _buildSyncingScreen() {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Animated car icon
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: AppTheme.accentGreen.withOpacity(0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.directions_car_rounded,
                color: AppTheme.accentGreen,
                size: 36,
              ),
            ),
            const SizedBox(height: 28),
            const Text(
              'Preparing your ride...',
              style: TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.3,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: 140,
              child: LinearProgressIndicator(
                backgroundColor: Colors.white.withOpacity(0.08),
                valueColor: const AlwaysStoppedAnimation<Color>(
                    AppTheme.accentGreen),
                minHeight: 3,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Loading map and route data',
              style: TextStyle(
                color: Colors.white.withOpacity(0.35),
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoadingScreen() {
    return Scaffold(
      backgroundColor: const Color(0xFF1E1E1E),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(
              width: 56,
              height: 56,
              child: CircularProgressIndicator(
                color: AppTheme.accentGreen,
                strokeWidth: 4,
              ),
            ),
            const SizedBox(height: 32),
            const Text(
              'Publishing your ride...',
              style: TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              widget.initialRide != null
                  ? 'Ride ID: ${widget.initialRide!.id.substring(0, widget.initialRide!.id.length.clamp(0, 8))}...'
                  : 'Syncing with SathChalo...',
              style: TextStyle(
                color: Colors.white.withOpacity(0.5),
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Waiting for data synchronization...',
              style: TextStyle(
                color: Colors.white.withOpacity(0.3),
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OtpVerificationSheet extends StatefulWidget {
  final String passengerName;
  final Future<Map<String, dynamic>> Function(String code) onVerify;

  const _OtpVerificationSheet({
    required this.passengerName,
    required this.onVerify,
  });

  @override
  State<_OtpVerificationSheet> createState() => _OtpVerificationSheetState();
}

class _OtpVerificationSheetState extends State<_OtpVerificationSheet> {
  final TextEditingController _otpCtrl = TextEditingController();
  bool _verifying = false;
  String? _inlineError;

  @override
  void dispose() {
    _otpCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final code = _otpCtrl.text.trim();
    if (code.length != 4 || _verifying) return;
    setState(() {
      _verifying = true;
      _inlineError = null;
    });
    try {
      final res = await widget.onVerify(code);
      if (!mounted) return;
      if (res['success'] == true) {
        FocusManager.instance.primaryFocus?.unfocus();
        Navigator.pop(context, true);
      } else {
        _otpCtrl.clear();
        setState(() {
          _verifying = false;
          _inlineError = res['message']?.toString() ??
              'Wrong OTP. Ask passenger and try again.';
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _verifying = false;
        _inlineError = 'Could not verify OTP. Check internet.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(24, 18, 24, bottomInset + 24),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppTheme.divider,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 18),
            Container(
              width: 54,
              height: 54,
              decoration: const BoxDecoration(
                color: Color(0xFFE6F7ED),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.pin_rounded,
                  color: Color(0xFF0E6B2F), size: 28),
            ),
            const SizedBox(height: 14),
            Text(
              'Enter ${widget.passengerName}\'s OTP',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppTheme.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Ask for the 4-digit boarding code on their SathChalo screen',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppTheme.textSecondary,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _otpCtrl,
              autofocus: true,
              keyboardType: TextInputType.number,
              maxLength: 4,
              textAlign: TextAlign.center,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: const TextStyle(
                color: AppTheme.textPrimary,
                fontSize: 32,
                fontWeight: FontWeight.w900,
                letterSpacing: 16,
              ),
              decoration: InputDecoration(
                counterText: '',
                hintText: '• • • •',
                hintStyle: TextStyle(
                  color: AppTheme.textHint.withValues(alpha: 0.7),
                  letterSpacing: 10,
                ),
                filled: true,
                fillColor: AppTheme.background,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(
                    color: _inlineError != null
                        ? AppTheme.errorRed
                        : AppTheme.divider,
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(
                    color: _inlineError != null
                        ? AppTheme.errorRed
                        : AppTheme.divider,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(
                    color: _inlineError != null
                        ? AppTheme.errorRed
                        : AppTheme.accentGreen,
                    width: 2,
                  ),
                ),
              ),
              onChanged: (_) {
                if (_inlineError != null) {
                  setState(() => _inlineError = null);
                } else {
                  setState(() {});
                }
              },
            ),
            if (_inlineError != null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: AppTheme.errorRed.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border:
                      Border.all(color: AppTheme.errorRed.withValues(alpha: 0.5)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline,
                        color: AppTheme.errorRed, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _inlineError!,
                        style: const TextStyle(
                          color: AppTheme.errorRed,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                onPressed: (_otpCtrl.text.trim().length != 4 || _verifying)
                    ? null
                    : _submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.accentGreen,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor:
                      AppTheme.accentGreen.withValues(alpha: 0.35),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                child: _verifying
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2.5),
                      )
                    : const Text(
                        'Verify OTP & Start Ride',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w800),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchingIndicator extends StatefulWidget {
  const _SearchingIndicator();

  @override
  State<_SearchingIndicator> createState() => _SearchingIndicatorState();
}

class _SearchingIndicatorState extends State<_SearchingIndicator>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 40 * _controller.value,
              height: 40 * _controller.value,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTheme.accentGreen.withOpacity(0.5 * (1 - _controller.value)),
              ),
            ),
            Container(
              width: 10,
              height: 10,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: AppTheme.accentGreen,
              ),
            ),
          ],
        );
      },
    );
  }
}
