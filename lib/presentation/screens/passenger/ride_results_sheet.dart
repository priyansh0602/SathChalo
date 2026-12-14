// lib/presentation/screens/passenger/ride_results_sheet.dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/constants/app_theme.dart';
import '../../../data/datasources/supabase_datasource.dart';
import '../../../data/models/map_models.dart';
import '../../../data/models/profile_model.dart';
import '../../../presentation/providers/app_providers.dart';
import '../../../presentation/providers/safety_provider.dart';
import '../../widgets/in_app_nav_card.dart';
import '../../widgets/map_widget.dart';
import '../../widgets/radar_search_animation.dart';
import '../../widgets/driver_card_horizontal.dart';
import '../../widgets/rating_dialog.dart';
import '../../widgets/safety_panel.dart';
import '../home/home_screen.dart';

class RideResultsSheet extends ConsumerStatefulWidget {
  const RideResultsSheet({super.key});

  @override
  ConsumerState<RideResultsSheet> createState() => _RideResultsSheetState();
}

class _RideResultsSheetState extends ConsumerState<RideResultsSheet>
    with TickerProviderStateMixin {
  AppMapController? _mapCtrl;
  final _sheetCtrl = DraggableScrollableController();

  // ETA cache: rideId -> {duration, distance}
  final Map<String, Map<String, String>> _etaCache = {};

  // Lifecycle state
  _ScreenPhase _phase = _ScreenPhase.searching;
  RideModel? _selectedRide;
  BookingModel? _activeBooking;
  bool _isRequesting = false;

  // Realtime & Polling fallback for two-device sync
  SupabaseDataSource? _db;
  RealtimeChannel? _newRidesChannel;
  RealtimeChannel? _bookingChannel;
  RealtimeChannel? _locationChannel;
  Timer? _bookingPollTimer;
  Timer? _ridesPollTimer;
  bool _autoRequestOnMatch = false;

  // Driver live location & in-app route tracking for map
  LatLng? _driverLivePos;
  double _driverBearing = 0;
  LatLng? _lastNavFrom;
  String? _lastNavKey;
  List<LatLng> _navRoutePoints = const [];
  List<RouteStep> _navRouteSteps = const [];
  final List<LatLng> _followedBreadcrumbPoints = [];
  double? _liveDistanceMeters;
  bool _inAppNavMode = true;

  // Proximity for "Complete Ride"
  bool _nearDestination = false;

  @override
  void initState() {
    super.initState();
    _db = ref.read(supabaseDataSourceProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) => _startSearch());
  }

  @override
  void dispose() {
    _bookingPollTimer?.cancel();
    _ridesPollTimer?.cancel();
    if (_newRidesChannel != null) _db?.removeChannel(_newRidesChannel!);
    if (_bookingChannel != null) _db?.removeChannel(_bookingChannel!);
    if (_locationChannel != null) _db?.removeChannel(_locationChannel!);
    super.dispose();
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // PHASE 1: SEARCHING
  // ═══════════════════════════════════════════════════════════════════════════

  Future<void> _startSearch() async {
    setState(() => _phase = _ScreenPhase.searching);

    final search = ref.read(searchProvider);
    final profile = ref.read(authProvider);
    if (!search.isComplete) return;

    await ref.read(rideResultsProvider.notifier).searchRides(
          pickup: search.pickupLatLng!,
          dropoff: search.dropoffLatLng!,
          vehicleType: search.vehicleType,
          seatsNeeded: search.seatsNeeded,
          requestedTime: search.requestedTime,
          communityDomain: profile?.communityDomain,
          trustedCircleOnly: profile?.trustedCircleOnly ?? false,
          womenOnly: search.womenOnlyMode,
          requesterIsFemale: profile?.isFemaleVerified ?? false,
        );

    final results = ref.read(rideResultsProvider);

    if (results.rides.isEmpty) {
      // Subscribe + poll every 4s for drivers publishing within 1.5 km
      _subscribeToNewRides();
      _startNoResultsPolling();
      setState(() => _phase = _ScreenPhase.noResults);
    } else {
      _ridesPollTimer?.cancel();
      if (_autoRequestOnMatch) {
        _autoRequestOnMatch = false;
        _fetchETAs(results.rides);
        setState(() => _phase = _ScreenPhase.results);
        _fitMapToSearchBounds();
        await _requestSeat(results.rides.first);
        return;
      }
      // Fetch ETAs for all found rides
      _fetchETAs(results.rides);
      setState(() => _phase = _ScreenPhase.results);
      _fitMapToSearchBounds();
    }
  }

  void _startNoResultsPolling() {
    _ridesPollTimer?.cancel();
    _ridesPollTimer =
        Timer.periodic(const Duration(seconds: 4), (timer) async {
      if (!mounted || _phase != _ScreenPhase.noResults) {
        timer.cancel();
        return;
      }
      final search = ref.read(searchProvider);
      final profile = ref.read(authProvider);
      if (!search.isComplete) return;
      await ref.read(rideResultsProvider.notifier).searchRides(
            pickup: search.pickupLatLng!,
            dropoff: search.dropoffLatLng!,
            vehicleType: search.vehicleType,
            seatsNeeded: search.seatsNeeded,
            requestedTime: search.requestedTime,
            communityDomain: profile?.communityDomain,
            trustedCircleOnly: profile?.trustedCircleOnly ?? false,
            womenOnly: search.womenOnlyMode,
            requesterIsFemale: profile?.isFemaleVerified ?? false,
          );
      if (!mounted) return;
      final refreshed = ref.read(rideResultsProvider);
      if (refreshed.rides.isNotEmpty) {
        timer.cancel();
        if (_autoRequestOnMatch) {
          _autoRequestOnMatch = false;
          await _requestSeat(refreshed.rides.first);
        } else {
          _fetchETAs(refreshed.rides);
          setState(() => _phase = _ScreenPhase.results);
          _fitMapToSearchBounds();
        }
      }
    });
  }

  void _subscribeToNewRides() {
    final db = ref.read(supabaseDataSourceProvider);
    final maps = ref.read(mapsServiceProvider);
    final search = ref.read(searchProvider);

    if (_newRidesChannel != null) db.removeChannel(_newRidesChannel!);
    _newRidesChannel = db.subscribeToNewRides(onNewRide: (newRide) {
      if (!mounted) return;
      final isFemale = ref.read(authProvider)?.isFemaleVerified ?? false;
      if (search.womenOnlyMode && !isFemale) return;
      if (search.womenOnlyMode && !newRide.isWomenOnly) return;
      if (newRide.isWomenOnly && !isFemale) return;
      // Check if this new ride passes near both pickup and dropoff
      if (newRide.routePolyline.isEmpty) return;
      final polyPoints = maps.decodePolyline(newRide.routePolyline);
      if (polyPoints.isEmpty) return;

      final pickupNear = maps.isPointNearPolyline(
        point: search.pickupLatLng!,
        polylinePoints: polyPoints,
      );
      final dropoffNear = maps.isPointNearPolyline(
        point: search.dropoffLatLng!,
        polylinePoints: polyPoints,
      );

      if (pickupNear && dropoffNear) {
        // New match found! Re-search
        _startSearch();
        _showSnack('🎉 A new matching ride just appeared!');
      }
    });
  }

  Future<void> _fetchETAs(List<RideModel> rides) async {
    final maps = ref.read(mapsServiceProvider);
    final search = ref.read(searchProvider);
    if (search.pickupLatLng == null) return;

    for (final ride in rides) {
      if (_etaCache.containsKey(ride.id)) continue;
      final eta = await maps.getEstimatedPickupTime(
        driverLocation: LatLng(ride.originLat, ride.originLng),
        passengerPickup: search.pickupLatLng!,
      );
      if (mounted) {
        setState(() => _etaCache[ride.id] = eta);
      }
    }
  }

  void _fitMapToSearchBounds() {
    final search = ref.read(searchProvider);
    final results = ref.read(rideResultsProvider);
    if (_mapCtrl == null) return;

    final points = <LatLng>[];
    if (search.pickupLatLng != null) points.add(search.pickupLatLng!);
    if (search.dropoffLatLng != null) points.add(search.dropoffLatLng!);
    for (final r in results.rides) {
      points.add(LatLng(r.originLat, r.originLng));
    }

    if (points.length >= 2) {
      _mapCtrl!.fitPoints(points, padding: 60);
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // PHASE 2: REQUEST SEAT (P2P Handshake)
  // ═══════════════════════════════════════════════════════════════════════════

  Future<void> _requestSeat(RideModel ride) async {
    var profile = ref.read(authProvider);
    if (profile == null) {
      await ref.read(authProvider.notifier).mockLogin(
            name: 'Demo Passenger',
            phone: '+918888888888',
          );
      profile = ref.read(authProvider);
    }
    
    final search = ref.read(searchProvider);
    if (profile == null || !search.isComplete) return;

    setState(() {
      _isRequesting = true;
      _selectedRide = ride;
    });

    try {
      await ref.read(passengerBookingProvider.notifier).requestSeat(
            ride: ride,
            passengerId: profile.id,
            pickupAddress: search.pickupAddress,
            dropoffAddress: search.dropoffAddress,
            pickupLatLng: search.pickupLatLng!,
            dropoffLatLng: search.dropoffLatLng!,
            seatsRequested: search.seatsNeeded,
            vehicleType: ride.vehicleType,
            passengerProfile: profile,
          );

      final bookingState = ref.read(passengerBookingProvider);
      setState(() {
        _activeBooking = bookingState.activeBooking;
        _phase = _ScreenPhase.bookingPending;
        _isRequesting = false;
      });

      // Subscribe to booking updates (accept/reject)
      _subscribeToBookingUpdates(profile.id);
    } catch (e) {
      setState(() => _isRequesting = false);
      _showSnack('Failed to request seat');
    }
  }

  void _subscribeToBookingUpdates(String passengerId) {
    final db = ref.read(supabaseDataSourceProvider);
    if (_bookingChannel != null) db.removeChannel(_bookingChannel!);
    _bookingChannel = db.subscribeToPassengerBooking(
      passengerId: passengerId,
      onUpdate: _handleBookingUpdate,
    );

    _bookingPollTimer?.cancel();
    _bookingPollTimer =
        Timer.periodic(const Duration(seconds: 3), (timer) async {
      if (!mounted ||
          (_phase != _ScreenPhase.bookingPending &&
              _phase != _ScreenPhase.bookingAccepted &&
              _phase != _ScreenPhase.rideInProgress)) {
        timer.cancel();
        return;
      }
      final activeId = _activeBooking?.id;
      if (activeId == null || activeId.startsWith('local_')) return;
      try {
        final list = await db.getBookingsByPassenger(passengerId);
        final match = list.where((b) => b.id == activeId).toList();
        if (match.isNotEmpty) {
          _handleBookingUpdate(match.first);
        }
        if (_selectedRide != null &&
            (_phase == _ScreenPhase.bookingAccepted ||
                _phase == _ScreenPhase.rideInProgress)) {
          final liveLoc = await db.getLiveLocation(_selectedRide!.driverId);
          if (liveLoc != null && mounted) {
            final newPos = LatLng(liveLoc.latitude, liveLoc.longitude);
            _onLiveDriverPosUpdate(
              newPos,
              bearing: liveLoc.bearing ?? _driverBearing,
            );
          } else if (_phase == _ScreenPhase.rideInProgress) {
            await _refreshRiderNavigation();
          }
        }
      } catch (_) {}
    });
  }

  void _handleBookingUpdate(BookingModel booking) {
    if (!mounted) return;
    if (_activeBooking != null && booking.id != _activeBooking!.id) return;
    final prevStatus = _activeBooking?.status;
    setState(() => _activeBooking = booking);

    if (booking.isAccepted && prevStatus != 'accepted') {
      _navRoutePoints = const [];
      _navRouteSteps = const [];
      _lastNavKey = null;
      _followedBreadcrumbPoints.clear();
      setState(() => _phase = _ScreenPhase.bookingAccepted);
      if (_selectedRide != null) {
        _watchDriverLocation(_selectedRide!.driverId);
        _refreshRiderNavigation(fitBounds: true);
      }
    } else if (booking.status == 'in_progress' &&
        prevStatus != 'in_progress') {
      _navRoutePoints = const [];
      _navRouteSteps = const [];
      _lastNavKey = null;
      _followedBreadcrumbPoints.clear();
      setState(() => _phase = _ScreenPhase.rideInProgress);
      _activatePassengerSafety();
      _refreshRiderNavigation(fitBounds: true);
    } else if (booking.status == 'completed' && prevStatus != 'completed') {
      _bookingPollTimer?.cancel();
      ref.read(safetyProvider.notifier).confirmReachedSafely();
      _showRatingDialog();
    } else if (booking.status == 'rejected' && prevStatus != 'rejected') {
      _bookingPollTimer?.cancel();
      setState(() => _phase = _ScreenPhase.results);
      _showSnack('Driver declined your request');
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // PHASE 3: LIVE TRACKING & IN-APP NAVIGATION
  // ═══════════════════════════════════════════════════════════════════════════

  void _watchDriverLocation(String driverId) {
    final db = ref.read(supabaseDataSourceProvider);

    // Fetch immediately so map doesn't wait 3 seconds for first frame
    db.getLiveLocation(driverId).then((loc) {
      if (loc != null && mounted) {
        _onLiveDriverPosUpdate(
          LatLng(loc.latitude, loc.longitude),
          bearing: loc.bearing ?? 0,
          fitBounds: true,
        );
      }
    }).catchError((_) {});

    if (_locationChannel != null) db.removeChannel(_locationChannel!);
    _locationChannel = db.subscribeToDriverLocation(
      driverId: driverId,
      onUpdate: (loc) {
        if (!mounted) return;
        _onLiveDriverPosUpdate(
          LatLng(loc.latitude, loc.longitude),
          bearing: loc.bearing ?? _driverBearing,
        );
      },
    );
  }

  void _onLiveDriverPosUpdate(
    LatLng newPos, {
    double bearing = 0,
    bool fitBounds = false,
  }) {
    if (!mounted) return;
    final maps = ref.read(mapsServiceProvider);
    final search = ref.read(searchProvider);
    if (search.dropoffLatLng != null && _phase == _ScreenPhase.rideInProgress) {
      final distToDest = maps.calculateDistance(newPos, search.dropoffLatLng!);
      if (distToDest <= 200 && !_nearDestination) {
        _nearDestination = true;
      }
    }

    if (_followedBreadcrumbPoints.isEmpty ||
        maps.calculateDistance(_followedBreadcrumbPoints.last, newPos) >= 10) {
      _followedBreadcrumbPoints.add(newPos);
    }

    setState(() {
      _driverLivePos = newPos;
      _driverBearing = bearing;
    });

    _refreshRiderNavigation(fitBounds: fitBounds);
  }

  ({LatLng origin, LatLng target, bool isPickupLeg, String title, String address})?
      _resolveRiderNavInfo(SearchState search) {
    final ride = _selectedRide;
    if (ride == null) return null;

    if (_phase == _ScreenPhase.bookingAccepted && search.pickupLatLng != null) {
      final driverPos = _driverLivePos ?? LatLng(ride.originLat, ride.originLng);
      return (
        origin: driverPos,
        target: search.pickupLatLng!,
        isPickupLeg: true,
        title: '${ride.driver?.fullName ?? 'Driver'} arriving',
        address: search.pickupAddress.isNotEmpty
            ? search.pickupAddress
            : 'Your pickup point',
      );
    }

    if (_phase == _ScreenPhase.rideInProgress && search.dropoffLatLng != null) {
      final userLoc = ref.read(currentLatLngProvider);
      final liveOrigin = _driverLivePos ??
          userLoc ??
          search.pickupLatLng ??
          LatLng(ride.originLat, ride.originLng);
      return (
        origin: liveOrigin,
        target: search.dropoffLatLng!,
        isPickupLeg: false,
        title: 'Dropoff',
        address: search.dropoffAddress.isNotEmpty
            ? search.dropoffAddress
            : ride.destinationAddress,
      );
    }

    return null;
  }

  Future<void> _refreshRiderNavigation({bool fitBounds = false}) async {
    if (!mounted) return;
    final search = ref.read(searchProvider);
    final info = _resolveRiderNavInfo(search);
    if (info == null) return;

    final maps = ref.read(mapsServiceProvider);
    final distM = maps.calculateDistance(info.origin, info.target);
    if (mounted) {
      setState(() => _liveDistanceMeters = distM);
    }

    final navKey =
        '${info.isPickupLeg}_${info.target.latitude.toStringAsFixed(5)}_${info.target.longitude.toStringAsFixed(5)}';
    final movedMeters = _lastNavFrom == null
        ? double.infinity
        : maps.calculateDistance(info.origin, _lastNavFrom!);
    final shouldFetch =
        _lastNavKey != navKey || movedMeters > 60 || _navRoutePoints.isEmpty;

    if (shouldFetch) {
      _lastNavKey = navKey;
      _lastNavFrom = info.origin;
      try {
        final routes = await maps.getRouteOptions(
          origin: info.origin,
          destination: info.target,
          alternatives: 1,
        );
        if (routes.isNotEmpty && mounted) {
          setState(() {
            _navRoutePoints = routes.first.polylinePoints;
            _navRouteSteps = routes.first.steps;
          });
        }
      } catch (_) {}
    }

    if (!mounted || _mapCtrl == null) return;
    if (_inAppNavMode && !fitBounds) {
      await _mapCtrl!.followNavigation(
        info.origin,
        bearing: _driverBearing,
        zoom: 17.0,
        tilt: 42.0,
      );
    } else if (fitBounds || !_inAppNavMode || movedMeters == double.infinity) {
      final pts = <LatLng>[
        info.origin,
        info.target,
        ..._navRoutePoints,
      ];
      await _mapCtrl!.fitPoints(pts, padding: 64);
    }
  }

  Future<void> _callDriver(String? phone) async {
    if (phone == null) return;
    final cleaned = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (cleaned.isEmpty || phone.contains('•')) return;
    final uri = Uri.parse('tel:$cleaned');
    try {
      await launchUrl(uri);
    } catch (_) {
      _showSnack('Could not launch phone dialer');
    }
  }

  void _activatePassengerSafety({bool checklistDone = false}) {
    final safety = ref.read(safetyProvider);
    if (safety.isTripActive) return;
    final profile = ref.read(authProvider);
    final ride = _selectedRide;
    final search = ref.read(searchProvider);
    if (ride == null) return;
    ref.read(safetyProvider.notifier).startSafeTrip(
          rideId: ride.id,
          routeLabel: '${search.pickupAddress} → ${search.dropoffAddress}',
          vehicleLabel:
              '${ride.driver?.vehicleNumber ?? ''} ${ride.driver?.vehicleModel ?? ''}'
                  .trim(),
          partnerLabel: ride.driver?.fullName ?? 'Driver',
          communityLabel:
              ride.driver?.institutionName ?? profile?.institutionName ?? 'Verified Community',
          contacts: profile?.trustedContacts ?? const [],
          initialLat: search.pickupLatLng?.latitude,
          initialLng: search.pickupLatLng?.longitude,
          checklistAlreadyCompleted: checklistDone,
        );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // PHASE 4: COMPLETION & RATING
  // ═══════════════════════════════════════════════════════════════════════════

  void _showRatingDialog() {
    final driver = _selectedRide?.driver;
    final ride = _selectedRide;
    final search = ref.read(searchProvider);
    final profile = ref.read(authProvider);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => RatingDialog(
        partnerName: driver?.fullName ?? 'Driver',
        partnerInitials: driver?.initials,
        isDriver: true,
        onSubmit: (rating, feedback) async {
          if (profile != null && ride != null) {
            final maps = ref.read(mapsServiceProvider);
            final distKm = search.pickupLatLng != null &&
                    search.dropoffLatLng != null
                ? maps.calculateDistance(
                        search.pickupLatLng!, search.dropoffLatLng!) /
                    1000.0
                : 6.0;
            final fuelSaved = ((ride.pricePerSeat ?? 25) > 0
                ? (distKm * 7 - (ride.pricePerSeat ?? 25)).clamp(15, 200)
                : distKm * 6);
            await ref.read(localStorageServiceProvider).addRideHistoryEntry(
                  userId: profile.id,
                  role: 'passenger',
                  originAddress: search.pickupAddress.isNotEmpty
                      ? search.pickupAddress
                      : ride.originAddress,
                  destinationAddress: search.dropoffAddress.isNotEmpty
                      ? search.dropoffAddress
                      : ride.destinationAddress,
                  distanceKm: distKm,
                  fuelSavedInr: fuelSaved.toDouble(),
                  partnerName: driver?.fullName ?? 'Driver',
                  ratingGiven: rating > 0 ? rating : null,
                  feedback: feedback,
                  institutionName: profile.institutionName,
                );
            if (rating > 0) {
              await ref.read(supabaseDataSourceProvider).submitRating(
                    rideId: ride.id,
                    raterId: profile.id,
                    rateeId: ride.driverId,
                    rating: rating,
                    feedback: feedback,
                  );
            }
          }
          if (mounted) _navigateHome();
        },
      ),
    );
  }

  void _navigateHome() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const HomeScreen()),
      (_) => false,
    );
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // BUILD
  // ═══════════════════════════════════════════════════════════════════════════

  @override
  Widget build(BuildContext context) {
    final search = ref.watch(searchProvider);
    final results = ref.watch(rideResultsProvider);
    final userLoc = ref.watch(currentLatLngProvider);
    final isTrackingPhase = _phase == _ScreenPhase.bookingAccepted ||
        _phase == _ScreenPhase.rideInProgress;
    final navInfo = isTrackingPhase ? _resolveRiderNavInfo(search) : null;

    return Scaffold(
      body: SizedBox.expand(
        child: Stack(
          fit: StackFit.expand,
          children: [
            // ─── Google Map ──────────────────────────────────────────────────
            MapWidget(
              initialPosition: search.pickupLatLng ??
                  const LatLng(AppConstants.defaultLat, AppConstants.defaultLng),
              zoom: 13,
              padding: isTrackingPhase
                  ? const EdgeInsets.fromLTRB(12, 130, 12, 320)
                  : const EdgeInsets.fromLTRB(0, 64, 0, 340),
              userLocation: userLoc,
              markers: _buildMarkers(search, results),
              polylines: _buildPolylines(search),
              onMapCreated: (ctrl) {
                _mapCtrl = ctrl;
                if (isTrackingPhase) {
                  _refreshRiderNavigation(fitBounds: true);
                }
              },
            ),

            // ─── Top Bar + In-App Navigation Card ───────────────────────────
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
                          _circleButton(
                              Icons.arrow_back, () => Navigator.pop(context)),
                          const Spacer(),
                          if (isTrackingPhase) _liveBadge(),
                        ],
                      ),
                      if (navInfo != null) ...[
                        const SizedBox(height: 10),
                        InAppNavCard(
                          isPickupLeg: navInfo.isPickupLeg,
                          phaseLabel: navInfo.isPickupLeg
                              ? 'DRIVER EN ROUTE'
                              : 'FOLLOWING PATH',
                          distanceMeters: _liveDistanceMeters,
                          targetTitle: navInfo.title,
                          targetAddress: navInfo.address,
                          nextStep: RouteOption.resolveNextStep(
                            currentPos: navInfo.origin,
                            steps: _navRouteSteps,
                            target: navInfo.target,
                            targetLabel: navInfo.title,
                          ),
                          isFollowingNav: _inAppNavMode,
                          onToggleNavMode: () {
                            setState(() => _inAppNavMode = !_inAppNavMode);
                            _refreshRiderNavigation(fitBounds: !_inAppNavMode);
                          },
                          onRecenter: () =>
                              _refreshRiderNavigation(fitBounds: !_inAppNavMode),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),

            // ─── Bottom Content ─────────────────────────────────────────────
            _buildBottomContent(search, results),
          ],
        ),
      ),
    );
  }

  // ── Map Markers ──────────────────────────────────────────────────────────
  List<MapPinData> _buildMarkers(SearchState search, RideResultsState results) {
    final markers = <MapPinData>[];

    // Pickup
    if (search.pickupLatLng != null) {
      markers.add(MapPinData(
        id: 'pickup',
        point: search.pickupLatLng!,
        hue: MapPinData.hueGreen,
        title: 'Pickup',
      ));
    }

    // Dropoff
    if (search.dropoffLatLng != null) {
      markers.add(MapPinData(
        id: 'dropoff',
        point: search.dropoffLatLng!,
        hue: MapPinData.hueRed,
        title: 'Dropoff',
      ));
    }

    // Driver markers (in results phase)
    if (_phase == _ScreenPhase.results) {
      for (final ride in results.rides) {
        markers.add(MapPinData(
          id: 'driver_${ride.id}',
          point: LatLng(ride.originLat, ride.originLng),
          hue: MapPinData.hueAzure,
          title: ride.driver?.fullName ?? 'Driver',
        ));
      }
    }

    // Live driver marker (in tracking phase)
    if (_driverLivePos != null &&
        (_phase == _ScreenPhase.bookingAccepted ||
            _phase == _ScreenPhase.rideInProgress)) {
      markers.add(MapPinData(
        id: 'live_driver',
        point: _driverLivePos!,
        hue: MapPinData.hueBlue,
        rotation: _driverBearing,
        title: 'Driver Live',
      ));
    }

    return markers;
  }

  // ── Polylines (Uber/Ola live route + breadcrumb trail + planned corridor) ──
  List<MapPolylineData> _buildPolylines(SearchState search) {
    final polylines = <MapPolylineData>[];

    if (_selectedRide != null && _selectedRide!.routePolyline.isNotEmpty) {
      final maps = ref.read(mapsServiceProvider);
      final plannedPoints = maps.decodePolyline(_selectedRide!.routePolyline);

      if (plannedPoints.length >= 2) {
        polylines.add(MapPolylineData(
          id: 'planned_corridor',
          points: plannedPoints,
          color: (_phase == _ScreenPhase.bookingAccepted ||
                  _phase == _ScreenPhase.rideInProgress)
              ? const Color(0x5564748B)
              : Colors.grey.shade500,
          width: 4,
        ));
      }

      if (_followedBreadcrumbPoints.length >= 2) {
        polylines.add(MapPolylineData(
          id: 'followed_trail',
          points: List<LatLng>.from(_followedBreadcrumbPoints),
          color: const Color(0xFF0E6B2F),
          width: 6,
        ));
      }

      if (_navRoutePoints.length >= 2) {
        polylines.add(MapPolylineData(
          id: 'live_nav_route',
          points: _navRoutePoints,
          color: _phase == _ScreenPhase.bookingAccepted
              ? const Color(0xFF2563EB)
              : AppTheme.accentGreen,
          width: 7,
        ));
      } else if (_driverLivePos != null && search.pickupLatLng != null) {
        final fallbackPts = _extractSegment(
          plannedPoints,
          _driverLivePos!,
          _phase == _ScreenPhase.rideInProgress && search.dropoffLatLng != null
              ? search.dropoffLatLng!
              : search.pickupLatLng!,
        );
        if (fallbackPts.length >= 2) {
          polylines.add(MapPolylineData(
            id: 'pickup_segment',
            points: fallbackPts,
            color: _phase == _ScreenPhase.bookingAccepted
                ? const Color(0xFF2563EB)
                : AppTheme.accentGreen,
            width: 6,
          ));
        }
      }
    } else if ((_phase == _ScreenPhase.bookingAccepted ||
            _phase == _ScreenPhase.rideInProgress) &&
        _navRoutePoints.length >= 2) {
      polylines.add(MapPolylineData(
        id: 'live_nav_route',
        points: _navRoutePoints,
        color: _phase == _ScreenPhase.bookingAccepted
            ? const Color(0xFF2563EB)
            : AppTheme.accentGreen,
        width: 7,
      ));
    }

    return polylines;
  }

  /// Extract the sub-polyline between the two points nearest to `from` and `to`
  List<LatLng> _extractSegment(
      List<LatLng> polyline, LatLng from, LatLng to) {
    if (polyline.length < 2) return [];
    final maps = ref.read(mapsServiceProvider);

    int fromIdx = 0, toIdx = polyline.length - 1;
    double minFromDist = double.infinity, minToDist = double.infinity;

    for (int i = 0; i < polyline.length; i++) {
      final d1 = maps.calculateDistance(polyline[i], from);
      if (d1 < minFromDist) {
        minFromDist = d1;
        fromIdx = i;
      }
      final d2 = maps.calculateDistance(polyline[i], to);
      if (d2 < minToDist) {
        minToDist = d2;
        toIdx = i;
      }
    }

    if (fromIdx > toIdx) {
      final tmp = fromIdx;
      fromIdx = toIdx;
      toIdx = tmp;
    }

    return polyline.sublist(fromIdx, toIdx + 1);
  }

  // ── Bottom Content (phase-dependent) ─────────────────────────────────────
  Widget _buildBottomContent(SearchState search, RideResultsState results) {
    switch (_phase) {
      case _ScreenPhase.searching:
        return _buildSearchingSheet();
      case _ScreenPhase.noResults:
        return _buildNoResultsSheet();
      case _ScreenPhase.results:
        return _buildResultsSheet(results);
      case _ScreenPhase.bookingPending:
        return _buildBookingPendingSheet();
      case _ScreenPhase.bookingAccepted:
        return _buildBookingAcceptedSheet();
      case _ScreenPhase.rideInProgress:
        return _buildRideInProgressSheet();
    }
  }

  // ── SEARCHING ──────────────────────────────────────────────────────────
  Widget _buildSearchingSheet() {
    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: AppTheme.bottomSheetShadow,
        ),
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 40),
        child: RadarSearchAnimation(
          message: 'Scanning for rides...',
          submessage: 'Matching same direction within 1.5 km • ±15 min',
          onCancel: () => Navigator.pop(context),
        ),
      ),
    );
  }

  // ── NO RESULTS ──────────────────────────────────────────────────────────
  Widget _buildNoResultsSheet() {
    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: AppTheme.bottomSheetShadow,
        ),
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _handle(),
            const SizedBox(height: 16),
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: AppTheme.background,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.directions_car_outlined,
                  size: 32, color: AppTheme.textSecondary),
            ),
            const SizedBox(height: 16),
            const Text('No rides found',
                style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.textPrimary)),
            const SizedBox(height: 8),
            const Text(
              'We\'re listening for new drivers.\nYou\'ll be notified instantly when one appears.',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 13,
                  color: AppTheme.textSecondary,
                  height: 1.5),
            ),
            const SizedBox(height: 16),
            // Pulsing dot indicator
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: AppTheme.accentGreen,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                const Text('Listening for matches...',
                    style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.accentGreen,
                        fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: AppTheme.background,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.divider),
              ),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Auto-request ride within 1.5 km when driver appears',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ),
                  Switch.adaptive(
                    value: _autoRequestOnMatch,
                    activeTrackColor: AppTheme.accentGreen,
                    onChanged: (v) =>
                        setState(() => _autoRequestOnMatch = v),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      side: const BorderSide(color: AppTheme.divider),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    child: const Text('Cancel',
                        style: TextStyle(
                            color: AppTheme.textPrimary,
                            fontWeight: FontWeight.w600)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: _startSearch,
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      backgroundColor: AppTheme.primary,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    child: const Text('Retry',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ── RESULTS (Uber-style horizontal cards) ─────────────────────────────
  Widget _buildResultsSheet(RideResultsState results) {
    return DraggableScrollableSheet(
      controller: _sheetCtrl,
      initialChildSize: 0.48,
      minChildSize: 0.15,
      maxChildSize: 0.85,
      builder: (_, scrollCtrl) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: AppTheme.bottomSheetShadow,
        ),
        child: ListView(
          controller: scrollCtrl,
          padding: EdgeInsets.zero,
          children: [
            _handle(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${results.rides.length} ride${results.rides.length != 1 ? 's' : ''} found',
                          style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.textPrimary),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Swipe to compare drivers',
                          style: TextStyle(
                              fontSize: 12,
                              color: AppTheme.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: _startSearch,
                    icon: const Icon(Icons.refresh_rounded,
                        color: AppTheme.textSecondary, size: 20),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Horizontal scrolling driver cards
            SizedBox(
              height: 360,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: results.rides.length,
                itemBuilder: (_, i) {
                  final ride = results.rides[i];
                  final eta = _etaCache[ride.id];
                  return DriverCardHorizontal(
                    ride: ride,
                    estimatedPickupTime: eta?['duration'] ?? '—',
                    estimatedDistance: eta?['distance'] ?? '—',
                    onRequestSeat: () => _requestSeat(ride),
                    isRequesting: _isRequesting && _selectedRide?.id == ride.id,
                  );
                },
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  // ── BOOKING PENDING ─────────────────────────────────────────────────────
  Widget _buildBookingPendingSheet() {
    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: AppTheme.bottomSheetShadow,
        ),
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _handle(),
            const SizedBox(height: 20),
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: AppTheme.warning.withOpacity(0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.hourglass_top_rounded,
                  size: 32, color: AppTheme.warning),
            ),
            const SizedBox(height: 16),
            const Text('Request Sent!',
                style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.textPrimary)),
            const SizedBox(height: 8),
            Text(
              'Waiting for ${_selectedRide?.driver?.fullName ?? "driver"} to accept...',
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 13, color: AppTheme.textSecondary, height: 1.5),
            ),
            const SizedBox(height: 20),
            const LinearProgressIndicator(
              color: AppTheme.primary,
              backgroundColor: AppTheme.divider,
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () async {
                  final ok = await ref
                      .read(passengerBookingProvider.notifier)
                      .cancelBooking();
                  if (!mounted) return;
                  if (ok) {
                    setState(() {
                      _activeBooking = null;
                      _phase = _ScreenPhase.results;
                    });
                    _showSnack('Request cancelled');
                  }
                },
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  side: const BorderSide(color: AppTheme.divider),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('Cancel Request',
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPrimary)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── BOOKING ACCEPTED (show OTP) ─────────────────────────────────────────
  Widget _buildBookingAcceptedSheet() {
    final driverPhone = _selectedRide?.driver?.phone;
    final canCall = driverPhone != null &&
        driverPhone.trim().isNotEmpty &&
        !driverPhone.contains('•');

    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.44,
        ),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: AppTheme.bottomSheetShadow,
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _handle(),
                const SizedBox(height: 10),

                // Driver info row (pinned header)
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: const BoxDecoration(
                        color: AppTheme.primary,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        _selectedRide?.driver?.initials ?? 'D',
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 16),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _selectedRide?.driver?.fullName ?? 'Driver',
                            style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.textPrimary),
                          ),
                          Text(
                            '${_selectedRide?.driver?.vehicleModel ?? 'Car'} • ${_selectedRide?.driver?.vehicleNumber ?? ''}',
                            style: const TextStyle(
                                fontSize: 11, color: AppTheme.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    if (canCall)
                      IconButton(
                        tooltip: 'Call Driver',
                        onPressed: () => _callDriver(driverPhone),
                        style: IconButton.styleFrom(
                          backgroundColor: const Color(0xFFE6F7ED),
                        ),
                        icon: const Icon(Icons.call_rounded,
                            color: Color(0xFF0E6B2F), size: 18),
                      ),
                    const SizedBox(width: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                        color: AppTheme.accentGreen.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text('Ride Assigned ✓',
                          style: TextStyle(
                              color: AppTheme.accentGreen,
                              fontSize: 11,
                              fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),

                const SizedBox(height: 10),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('Your OTP',
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textSecondary,
                                letterSpacing: 1)),
                        const SizedBox(height: 8),

                        // OTP display
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 30, vertical: 14),
                          decoration: BoxDecoration(
                            color: AppTheme.primary,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            _activeBooking?.otp ?? '----',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 38,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 12,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Share this code with your driver when they arrive',
                          style: TextStyle(
                              fontSize: 12, color: AppTheme.textSecondary),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          height: 46,
                          child: ElevatedButton.icon(
                            onPressed: () async {
                              final profile = ref.read(authProvider);
                              final driver = _selectedRide?.driver;
                              final ok = await showSafeRideChecklistDialog(
                                context: context,
                                vehicleLabel:
                                    '${driver?.vehicleNumber ?? ''} ${driver?.vehicleModel ?? ''}'
                                        .trim(),
                                partnerLabel: driver?.fullName ?? 'Driver',
                                communityLabel: driver?.institutionName ??
                                    profile?.institutionName ??
                                    'Verified Community',
                                contacts:
                                    profile?.trustedContacts ?? const [],
                              );
                              if (ok && mounted) {
                                _activatePassengerSafety(checklistDone: true);
                                setState(
                                    () => _phase = _ScreenPhase.rideInProgress);
                                _refreshRiderNavigation(fitBounds: true);
                              }
                            },
                            icon: const Icon(Icons.verified_user_rounded,
                                size: 18),
                            label: const Text('Complete Safe Ride Checklist',
                                style: TextStyle(fontWeight: FontWeight.w800)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.accentGreen,
                              foregroundColor: Colors.black,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton(
                            onPressed: () async {
                              final ok = await ref
                                  .read(passengerBookingProvider.notifier)
                                  .cancelBooking();
                              if (!mounted) return;
                              if (ok) {
                                setState(() {
                                  _activeBooking = null;
                                  _phase = _ScreenPhase.results;
                                });
                                _showSnack('Ride cancelled');
                              }
                            },
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              side: const BorderSide(color: AppTheme.divider),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12)),
                            ),
                            child: const Text('Cancel Ride',
                                style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: AppTheme.textPrimary)),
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
    );
  }

  // ── RIDE IN PROGRESS ────────────────────────────────────────────────────
  Widget _buildRideInProgressSheet() {
    final driverPhone = _selectedRide?.driver?.phone;
    final canCall = driverPhone != null &&
        driverPhone.trim().isNotEmpty &&
        !driverPhone.contains('•');

    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.44,
        ),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: AppTheme.bottomSheetShadow,
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _handle(),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: const BoxDecoration(
                        color: AppTheme.accentGreen,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text('Ride in progress',
                          style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.textPrimary)),
                    ),
                    if (canCall)
                      IconButton(
                        tooltip: 'Call Driver',
                        onPressed: () => _callDriver(driverPhone),
                        style: IconButton.styleFrom(
                          backgroundColor: const Color(0xFFE6F7ED),
                        ),
                        icon: const Icon(Icons.call_rounded,
                            color: Color(0xFF0E6B2F), size: 18),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Driver info
                        Row(
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: const BoxDecoration(
                                color: AppTheme.primary,
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                _selectedRide?.driver?.initials ?? 'D',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _selectedRide?.driver?.fullName ?? 'Driver',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: AppTheme.textPrimary),
                                  ),
                                  Text(
                                    '${_selectedRide?.driver?.vehicleModel ?? 'Car'} • ${_selectedRide?.driver?.vehicleNumber ?? ''}',
                                    style: const TextStyle(
                                        fontSize: 11,
                                        color: AppTheme.textSecondary),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (_nearDestination) ...[
                          const SizedBox(height: 10),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppTheme.accentGreen.withOpacity(0.08),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                  color: AppTheme.accentGreen.withOpacity(0.3)),
                            ),
                            child: const Row(
                              children: [
                                Icon(Icons.flag_rounded,
                                    color: AppTheme.accentGreen, size: 18),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Almost there! You\'re within 200m of your destination.',
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: AppTheme.accentGreen,
                                        fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        SafetyPanel(
                          darkMode: false,
                          onReachedSafely: () {
                            _showSnack(
                                'Safe arrival confirmed! Live link expired.');
                            _showRatingDialog();
                          },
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
    );
  }

  // ── Small Helpers ───────────────────────────────────────────────────────
  Widget _handle() {
    return Center(
      child: Container(
        width: 36,
        height: 4,
        margin: const EdgeInsets.only(top: 12),
        decoration: BoxDecoration(
          color: AppTheme.divider,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }

  Widget _circleButton(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          boxShadow: AppTheme.cardShadow,
        ),
        child: Icon(icon, size: 20, color: AppTheme.textPrimary),
      ),
    );
  }

  Widget _liveBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.8),
        borderRadius: BorderRadius.circular(20),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 8, color: AppTheme.errorRed),
          SizedBox(width: 6),
          Text('LIVE',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

enum _ScreenPhase {
  searching,
  noResults,
  results,
  bookingPending,
  bookingAccepted,
  rideInProgress,
}