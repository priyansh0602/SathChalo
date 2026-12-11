import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/constants/app_theme.dart';
import '../../../data/models/map_models.dart';
import '../../../presentation/providers/app_providers.dart';
import '../../widgets/map_widget.dart';
import '../common/map_picker_screen.dart';
import '../demo/demo_simulator_screen.dart';
import '../driver/offer_ride_screen.dart';
import '../passenger/ride_results_sheet.dart';
import '../passenger/search_screen.dart';
import '../profile/ride_history_screen.dart';
import '../profile/user_profile.dart';
import '../safety/help_map_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  AppMapController? _mapCtrl;
  bool _hasCentered = false;
  bool _customPickupSet = false;
  bool _gpsDisabled = false;
  bool _permissionDenied = false;
  bool _isDetectingGps = false;
  bool _resolvingPin = false;
  RouteOption? _previewRoute;

  static const LatLng _defaultCenter =
      LatLng(AppConstants.defaultLat, AppConstants.defaultLng);

  @override
  void initState() {
    super.initState();
    _detectAndCenterLocation(snapPickup: true);
  }

  Future<void> _detectAndCenterLocation({
    bool snapPickup = false,
    bool showFeedbackOnError = false,
  }) async {
    if (snapPickup) _customPickupSet = false;
    if (mounted) setState(() => _isDetectingGps = true);
    final mapsService = ref.read(mapsServiceProvider);

    final serviceEnabled = await mapsService.isLocationServiceEnabled();
    final hasPermission = await mapsService.requestLocationPermission();

    if (!mounted) return;
    setState(() {
      _gpsDisabled = !serviceEnabled;
      _permissionDenied = !hasPermission;
    });

    if (!serviceEnabled || !hasPermission) {
      if (mounted) setState(() => _isDetectingGps = false);
      if (showFeedbackOnError && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              !serviceEnabled
                  ? 'GPS is off. Turn on Location Services to detect where you are.'
                  : 'Location permission denied. Allow location access in Settings.',
            ),
            action: SnackBarAction(
              label: 'Settings',
              onPressed: () {
                if (!serviceEnabled) {
                  Geolocator.openLocationSettings();
                } else {
                  Geolocator.openAppSettings();
                }
              },
            ),
          ),
        );
      }
      return;
    }

    final position = await ref.read(locationProvider.notifier).refreshLocation();
    if (!mounted) return;
    setState(() => _isDetectingGps = false);

    if (position == null) {
      if (showFeedbackOnError) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Waiting for GPS signal... You can also search or tap the map.'),
          ),
        );
      }
      return;
    }

    final latLng = LatLng(position.latitude, position.longitude);
    if (snapPickup || ref.read(searchProvider).pickupLatLng == null) {
      await ref.read(searchProvider.notifier).initPickupFromLocation(latLng);
    }

    if (!mounted) return;
    final search = ref.read(searchProvider);
    if (search.isComplete) {
      await _refreshRoutePreview();
    } else if (_mapCtrl != null && (!_hasCentered || snapPickup)) {
      _hasCentered = true;
      _mapCtrl!.move(latLng, 15.5);
    }
  }

  Future<void> _refreshRoutePreview() async {
    final search = ref.read(searchProvider);
    final pickup = search.pickupLatLng;
    final dropoff = search.dropoffLatLng;

    if (dropoff == null) {
      if (mounted && _previewRoute != null) {
        setState(() => _previewRoute = null);
      }
      if (pickup != null && _mapCtrl != null) {
        _mapCtrl!.move(pickup, 15.5);
      }
      return;
    }

    if (pickup == null) {
      if (mounted) setState(() => _previewRoute = null);
      _mapCtrl?.move(dropoff, 15.5);
      return;
    }

    final routes = await ref.read(mapsServiceProvider).getRouteOptions(
          origin: pickup,
          destination: dropoff,
          alternatives: 1,
        );
    if (!mounted) return;

    final route = routes.isNotEmpty ? routes.first : null;
    setState(() => _previewRoute = route);

    if (_mapCtrl != null) {
      final boundsPoints = <LatLng>[
        pickup,
        dropoff,
        if (route != null) ...route.polylinePoints,
      ];
      _mapCtrl!.fitPoints(boundsPoints, padding: 90);
    }
  }

  Future<void> _onMapTap(LatLng point) async {
    setState(() => _resolvingPin = true);
    ref.read(searchProvider.notifier).setDropoffPin(point, 'Finding address...');
    _refreshRoutePreview();

    final addr = await ref
        .read(mapsServiceProvider)
        .reverseGeocode(point.latitude, point.longitude);
    if (!mounted) return;
    ref.read(searchProvider.notifier).setDropoffPin(point, addr);
    setState(() => _resolvingPin = false);
  }

  Future<void> _openSearch({bool startOnPickup = false}) async {
    final prevPickup = ref.read(searchProvider).pickupLatLng;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SearchScreen(
          returnToMapOnSelect: true,
          startOnPickup: startOnPickup,
        ),
      ),
    );
    if (!mounted) return;
    final nextPickup = ref.read(searchProvider).pickupLatLng;
    if (startOnPickup && nextPickup != prevPickup && nextPickup != null) {
      _customPickupSet = true;
    }
    await _refreshRoutePreview();
  }

  Future<void> _openPinPicker({required bool isPickup}) async {
    final search = ref.read(searchProvider);
    final result = await Navigator.push<PickedLocation>(
      context,
      MaterialPageRoute(
        builder: (_) => MapPickerScreen(
          title: isPickup
              ? 'Pinpoint Pickup on Map'
              : 'Pinpoint Destination on Map',
          initialPosition: isPickup
              ? (search.pickupLatLng ?? ref.read(currentLatLngProvider))
              : (search.dropoffLatLng ??
                  search.pickupLatLng ??
                  ref.read(currentLatLngProvider)),
          initialAddress:
              isPickup ? search.pickupAddress : search.dropoffAddress,
          pinColor: isPickup ? AppTheme.accentGreen : AppTheme.errorRed,
        ),
      ),
    );
    if (result == null || !mounted) return;

    if (isPickup) {
      _customPickupSet = true;
      ref
          .read(searchProvider.notifier)
          .setPickupPin(result.latLng, result.address);
    } else {
      ref
          .read(searchProvider.notifier)
          .setDropoffPin(result.latLng, result.address);
    }
    await _refreshRoutePreview();
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(authProvider);
    final locationState = ref.watch(locationProvider);
    final mapState = ref.watch(homeMapProvider);
    final search = ref.watch(searchProvider);

    ref.listen(locationProvider, (prev, next) {
      if (next == null) return;
      final latLng = LatLng(next.latitude, next.longitude);
      if (!_hasCentered && _mapCtrl != null) {
        _hasCentered = true;
        if (!search.isComplete) {
          _mapCtrl!.move(latLng, 15.5);
        }
      }
      if (!_customPickupSet) {
        final currentPickup = search.pickupLatLng;
        final movedMeters = currentPickup == null
            ? double.infinity
            : Geolocator.distanceBetween(
                currentPickup.latitude,
                currentPickup.longitude,
                latLng.latitude,
                latLng.longitude,
              );
        if (movedMeters > 20) {
          ref.read(searchProvider.notifier).initPickupFromLocation(latLng);
        }
      }
    });

    final userLatLng = locationState != null
        ? LatLng(locationState.latitude, locationState.longitude)
        : null;

    final markers = <MapPinData>[
      ...mapState.markers,
      if (search.pickupLatLng != null)
        MapPinData(
          id: 'home_pickup_pin',
          point: search.pickupLatLng!,
          hue: MapPinData.hueGreen,
          title: 'Pickup',
          snippet: search.pickupAddress,
        ),
      if (search.dropoffLatLng != null)
        MapPinData(
          id: 'home_dropoff_pin',
          point: search.dropoffLatLng!,
          hue: MapPinData.hueRed,
          title: 'Dropoff',
          snippet: search.dropoffAddress,
        ),
    ];

    final polylines = <MapPolylineData>[
      ...mapState.polylines,
      if (_previewRoute != null && _previewRoute!.polylinePoints.length >= 2)
        MapPolylineData(
          id: 'home_preview_route',
          points: _previewRoute!.polylinePoints,
          color: AppTheme.primary,
          width: 5,
        ),
    ];

    return Scaffold(
      body: Stack(
        children: [
          // ─── Native Google Maps ─────────────────────────────────────────
          MapWidget(
            initialPosition: search.pickupLatLng ?? userLatLng ?? _defaultCenter,
            zoom: AppConstants.defaultZoom,
            padding: const EdgeInsets.fromLTRB(0, 72, 0, 390),
            userLocation: userLatLng,
            markers: markers,
            polylines: polylines,
            onTap: _onMapTap,
            onMapCreated: (ctrl) {
              _mapCtrl = ctrl;
              if (search.isComplete) {
                _refreshRoutePreview();
              } else {
                final target = search.pickupLatLng ?? userLatLng;
                if (target != null) {
                  _hasCentered = true;
                  ctrl.move(target, 15.5);
                }
              }
            },
          ),

          // ─── Top Rapido-style Floating Bar ───────────────────────────────
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      // Profile avatar
                      GestureDetector(
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => const UserProfileScreen()),
                        ),
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            boxShadow: AppTheme.cardShadow,
                          ),
                          alignment: Alignment.center,
                          child: profile != null
                              ? Text(
                                  profile.initials,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 15,
                                      color: AppTheme.textPrimary),
                                )
                              : const Icon(Icons.person_outline,
                                  size: 20, color: AppTheme.textPrimary),
                        ),
                      ),
                      const SizedBox(width: 10),

                      // Detected Pickup Pill (tap to change/pin pickup)
                      Expanded(
                        child: GestureDetector(
                          onTap: () => _openPinPicker(isPickup: true),
                          child: Container(
                            height: 44,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(22),
                              boxShadow: AppTheme.cardShadow,
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: Row(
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
                                Expanded(
                                  child: Text(
                                    search.pickupAddress.isNotEmpty
                                        ? search.pickupAddress
                                        : (_isDetectingGps
                                            ? 'Detecting your location...'
                                            : 'Set pickup location'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.textPrimary,
                                    ),
                                  ),
                                ),
                                const Icon(Icons.edit_location_alt_outlined,
                                    size: 18, color: AppTheme.textSecondary),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),

                      // Police & Help Map button
                      GestureDetector(
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => const HelpMapScreen()),
                        ),
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            boxShadow: AppTheme.cardShadow,
                          ),
                          child: const Icon(
                            Icons.local_police_outlined,
                            size: 20,
                            color: AppTheme.accentBlue,
                          ),
                        ),
                      ),
                    ],
                  ),

                  // GPS Off / Permission prompt pill
                  if (_gpsDisabled || _permissionDenied) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.amber.shade50,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.amber.shade300),
                        boxShadow: AppTheme.cardShadow,
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.location_off_rounded,
                              size: 18, color: Colors.amber.shade900),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _gpsDisabled
                                  ? 'GPS is turned off'
                                  : 'Location permission needed',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Colors.amber.shade900,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () async {
                              if (_gpsDisabled) {
                                await Geolocator.openLocationSettings();
                              } else {
                                await _detectAndCenterLocation(
                                  snapPickup: true,
                                  showFeedbackOnError: true,
                                );
                              }
                            },
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text(
                              'Enable',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  // Route distance & duration pill when route is previewed
                  if (_previewRoute != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 7),
                      decoration: BoxDecoration(
                        color: AppTheme.primary,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: AppTheme.cardShadow,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.route_rounded,
                              color: Colors.white, size: 15),
                          const SizedBox(width: 6),
                          Text(
                            '${_previewRoute!.distance} • ${_previewRoute!.duration}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          // ─── Bottom Controls (My Location FAB + Rapido Bottom Sheet) ──────
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Floating My Location button cleanly aligned above the sheet
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: AppTheme.cardShadow,
                        ),
                        child: Text(
                          _resolvingPin
                              ? 'Resolving pin...'
                              : 'Tap map anywhere to pin drop',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ),
                      GestureDetector(
                        onTap: () => _detectAndCenterLocation(
                          snapPickup: true,
                          showFeedbackOnError: true,
                        ),
                        child: Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            boxShadow: AppTheme.cardShadow,
                          ),
                          child: _isDetectingGps
                              ? const Padding(
                                  padding: EdgeInsets.all(13),
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: AppTheme.primary,
                                  ),
                                )
                              : const Icon(Icons.my_location_rounded,
                                  size: 21, color: AppTheme.primary),
                        ),
                      ),
                    ],
                  ),
                ),

                // Rapido-Style Bottom Sheet
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(24)),
                    boxShadow: AppTheme.bottomSheetShadow,
                  ),
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 14),
                          decoration: BoxDecoration(
                            color: AppTheme.divider,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),

                      if (profile != null) ...[
                        Row(
                          children: [
                            Text(
                              'Good ${_greeting()}, ',
                              style: const TextStyle(
                                  fontSize: 16, color: AppTheme.textSecondary),
                            ),
                            Text(
                              profile.fullName.split(' ').first,
                              style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.textPrimary),
                            ),
                          ],
                        ),
                        if (profile.trustedContacts.length < 2) ...[
                          const SizedBox(height: 8),
                          InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => const UserProfileScreen()),
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: Colors.amber.shade50,
                                borderRadius: BorderRadius.circular(12),
                                border:
                                    Border.all(color: Colors.amber.shade300),
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.contact_phone_rounded,
                                      color: Colors.amber.shade800, size: 16),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Add ${2 - profile.trustedContacts.length} more trusted contact(s) for SOS alerts',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.amber.shade900,
                                      ),
                                    ),
                                  ),
                                  Icon(Icons.chevron_right_rounded,
                                      color: Colors.amber.shade800, size: 18),
                                ],
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                      ],

                      // ─── Women-Only Rides Toggle (Aadhaar Gender Verified) ─
                      Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: search.womenOnlyMode
                              ? AppTheme.accentGreen.withValues(alpha: 0.1)
                              : AppTheme.background,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: search.womenOnlyMode
                                ? AppTheme.accentGreen
                                : AppTheme.divider,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: (search.womenOnlyMode
                                        ? AppTheme.accentGreen
                                        : AppTheme.textSecondary)
                                    .withValues(alpha: 0.14),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.verified_user_rounded,
                                size: 18,
                                color: search.womenOnlyMode
                                    ? AppTheme.accentGreen
                                    : AppTheme.textSecondary,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Women-Only Rides',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    search.womenOnlyMode
                                        ? 'Active • Verified women riders & drivers only'
                                        : (profile?.isFemaleVerified == true
                                            ? 'Off • Match anyone or tap for women only'
                                            : 'Only for Aadhaar-verified female users'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: search.womenOnlyMode
                                          ? AppTheme.accentGreen
                                          : AppTheme.textSecondary,
                                      fontWeight: search.womenOnlyMode
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Switch.adaptive(
                              value: search.womenOnlyMode &&
                                  (profile?.isFemaleVerified ?? false),
                              activeTrackColor: AppTheme.accentGreen,
                              onChanged: (val) {
                                final error = ref
                                    .read(searchProvider.notifier)
                                    .trySetWomenOnlyMode(val, profile);
                                if (error != null) {
                                  ScaffoldMessenger.of(context)
                                    ..hideCurrentSnackBar()
                                    ..showSnackBar(
                                      SnackBar(
                                        content: Text(error),
                                        backgroundColor: AppTheme.errorRed,
                                        behavior: SnackBarBehavior.floating,
                                      ),
                                    );
                                } else if (val) {
                                  ScaffoldMessenger.of(context)
                                    ..hideCurrentSnackBar()
                                    ..showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Women-Only Rides enabled — both rider and driver will be verified women.',
                                        ),
                                        backgroundColor: AppTheme.accentGreen,
                                        behavior: SnackBarBehavior.floating,
                                      ),
                                    );
                                }
                              },
                            ),
                          ],
                        ),
                      ),

                      // ─── Rapido Pickup / Drop Card ───────────────────────
                      Container(
                        decoration: BoxDecoration(
                          color: AppTheme.background,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppTheme.divider),
                        ),
                        child: Column(
                          children: [
                            // Pickup row
                            InkWell(
                              borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(16)),
                              onTap: () => _openSearch(startOnPickup: true),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 12),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 10,
                                      height: 10,
                                      decoration: const BoxDecoration(
                                        color: AppTheme.accentGreen,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        search.pickupAddress.isNotEmpty
                                            ? search.pickupAddress
                                            : 'Detecting pickup location...',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: AppTheme.textPrimary,
                                        ),
                                      ),
                                    ),
                                    GestureDetector(
                                      onTap: () => _openPinPicker(isPickup: true),
                                      child: const Icon(
                                        Icons.add_location_alt_outlined,
                                        size: 18,
                                        color: AppTheme.accentGreen,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const Divider(height: 1, indent: 36),
                            // Dropoff row ("Where are you going?")
                            InkWell(
                              borderRadius: const BorderRadius.vertical(
                                  bottom: Radius.circular(16)),
                              onTap: () => _openSearch(startOnPickup: false),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 13),
                                child: Row(
                                  children: [
                                    const Icon(Icons.search_rounded,
                                        size: 18, color: AppTheme.errorRed),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        search.dropoffAddress.isNotEmpty
                                            ? search.dropoffAddress
                                            : 'Where are you going?',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: search.dropoffLatLng != null
                                              ? FontWeight.w700
                                              : FontWeight.w600,
                                          color: search.dropoffLatLng != null
                                              ? AppTheme.textPrimary
                                              : AppTheme.textSecondary,
                                        ),
                                      ),
                                    ),
                                    if (search.dropoffLatLng != null) ...[
                                      GestureDetector(
                                        onTap: () {
                                          ref
                                              .read(searchProvider.notifier)
                                              .clearDropoff();
                                          _refreshRoutePreview();
                                        },
                                        child: const Padding(
                                          padding: EdgeInsets.only(right: 8),
                                          child: Icon(Icons.close,
                                              size: 17,
                                              color: AppTheme.textSecondary),
                                        ),
                                      ),
                                    ],
                                    GestureDetector(
                                      onTap: () =>
                                          _openPinPicker(isPickup: false),
                                      child: const Icon(
                                        Icons.pin_drop_outlined,
                                        size: 18,
                                        color: AppTheme.primary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 14),

                      // ─── Find / Offer Ride Buttons ───────────────────────
                      Row(
                        children: [
                          Expanded(
                            child: _ActionButton(
                              icon: Icons.search_rounded,
                              label: search.isComplete
                                  ? 'Find Rides'
                                  : 'Find a Ride',
                              subtitle: search.isComplete
                                  ? (_previewRoute?.distance ?? 'Along route')
                                  : 'Passenger',
                              color: AppTheme.primary,
                              textColor: Colors.white,
                              onTap: () {
                                if (search.isComplete) {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                        builder: (_) =>
                                            const RideResultsSheet()),
                                  );
                                } else {
                                  _openSearch();
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _ActionButton(
                              icon: Icons.drive_eta_rounded,
                              label: 'Offer a Ride',
                              subtitle: 'Driver',
                              color: AppTheme.background,
                              textColor: AppTheme.textPrimary,
                              border: true,
                              onTap: () {
                                if (profile == null) return;
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                      builder: (_) => const OfferRideScreen()),
                                );
                              },
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 14),

                      // ─── Quick Utility Chips ─────────────────────────────
                      const _QuickDestRow(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'morning';
    if (hour < 17) return 'afternoon';
    return 'evening';
  }
}

// ─── Action Button ─────────────────────────────────────────────────────────────
class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final String subtitle;
  final Color color;
  final Color textColor;
  final bool border;
  final VoidCallback onTap;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.color,
    required this.textColor,
    required this.onTap,
    this.border = false,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(16),
          border: border
              ? Border.all(color: AppTheme.divider, width: 1.5)
              : null,
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: border
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon,
                  color: border ? AppTheme.textPrimary : Colors.white,
                  size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: textColor),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                  Text(subtitle,
                      style: TextStyle(
                          fontSize: 11,
                          color: textColor.withValues(alpha: 0.65)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Quick Actions Row ──────────────────────────────────────────────────────
class _QuickDestRow extends StatelessWidget {
  const _QuickDestRow();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _QuickDestChip(
          icon: Icons.play_circle_outline_rounded,
          label: 'Demo Sim',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const DemoSimulatorScreen()),
          ),
        ),
        _QuickDestChip(
          icon: Icons.local_police_outlined,
          label: 'Police Map',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const HelpMapScreen()),
          ),
        ),
        _QuickDestChip(
          icon: Icons.history_rounded,
          label: 'History',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const RideHistoryScreen()),
          ),
        ),
        _QuickDestChip(
          icon: Icons.shield_outlined,
          label: 'Trusted',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const UserProfileScreen()),
          ),
        ),
      ],
    );
  }
}

class _QuickDestChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _QuickDestChip({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            width: 48,
            height: 40,
            decoration: BoxDecoration(
              color: AppTheme.background,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 18, color: AppTheme.textSecondary),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              color: AppTheme.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
