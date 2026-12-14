// lib/presentation/providers/map_provider.dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../core/constants/app_constants.dart';
import '../../core/constants/app_theme.dart';
import '../../data/datasources/maps_service.dart';
import '../../data/datasources/supabase_datasource.dart';
import '../../domain/entities/live_location.dart';
import '../../domain/entities/ride.dart';
import '../widgets/map_widget.dart';
import 'app_providers.dart';

// ── Map State ─────────────────────────────────────────────────
class MapState {
  final LatLng? currentLocation;
  final bool isLoading;
  final List<MapPinData> markers;
  final List<MapPolylineData> polylines;
  final List<MapCircleData> circles;
  final String? errorMessage;
  final AppMapController? mapController;

  final String? lastMapError;
  final bool isMapReady;

  const MapState({
    this.currentLocation,
    this.isLoading = false,
    this.markers = const [],
    this.polylines = const [],
    this.circles = const [],
    this.errorMessage,
    this.mapController,
    this.lastMapError,
    this.isMapReady = false,
  });

  MapState copyWith({
    LatLng? currentLocation,
    bool? isLoading,
    List<MapPinData>? markers,
    List<MapPolylineData>? polylines,
    List<MapCircleData>? circles,
    String? errorMessage,
    AppMapController? mapController,
    String? lastMapError,
    bool? isMapReady,
    bool clearError = false,
  }) {
    return MapState(
      currentLocation: currentLocation ?? this.currentLocation,
      isLoading: isLoading ?? this.isLoading,
      markers: markers ?? this.markers,
      polylines: polylines ?? this.polylines,
      circles: circles ?? this.circles,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      mapController: mapController ?? this.mapController,
      lastMapError: lastMapError ?? this.lastMapError,
      isMapReady: isMapReady ?? this.isMapReady,
    );
  }
}

// ── Map Notifier ──────────────────────────────────────────────
class MapNotifier extends StateNotifier<MapState> {
  final MapsService _locationService;
  final SupabaseDataSource _db;
  StreamSubscription<Position>? _locationSub;

  MapNotifier(this._locationService, this._db) : super(const MapState()) {
    _init();
  }

  Future<void> _init() async {
    await initLocation();
  }

  // ── Initialize location ────────────────────────────────────
  Future<void> initLocation() async {
    state = state.copyWith(isLoading: true);
    final position = await _locationService.getCurrentPosition();
    if (position != null) {
      final latLng = LatLng(position.latitude, position.longitude);
      state = state.copyWith(
        currentLocation: latLng,
        isLoading: false,
      );
      _animateToLocation(latLng);
    } else {
      const delhi = LatLng(AppConstants.defaultLat, AppConstants.defaultLng);
      state = state.copyWith(currentLocation: delhi, isLoading: false);
    }
  }

  // ── Set map controller ─────────────────────────────────────
  void setMapController(AppMapController controller) {
    state = state.copyWith(mapController: controller, isMapReady: true);
    if (state.currentLocation != null) {
      _animateToLocation(state.currentLocation!);
    }
  }

  void _animateToLocation(LatLng location, {double zoom = 15}) {
    if (!state.isMapReady) return;
    try {
      state.mapController?.move(location, zoom);
    } catch (_) {}
  }

  void showActiveRide(Ride ride) {
    final points = _locationService.decodePolyline(ride.routePolyline);
    if (points.isNotEmpty) {
      showRoute(
        points: points,
        pickup: LatLng(ride.origin.latitude, ride.origin.longitude),
        dropoff: LatLng(ride.destination.latitude, ride.destination.longitude),
        showCorridor: true,
      );
    }
  }

  // ── Show route polyline on map ─────────────────────────────
  void showRoute({
    required List<LatLng> points,
    required LatLng pickup,
    required LatLng dropoff,
    String routeId = 'main_route',
    Color color = AppTheme.accentGreen,
    bool showCorridor = false,
  }) {
    final newPolylines = <MapPolylineData>[
      MapPolylineData(
        id: routeId,
        points: points,
        color: color,
        width: 5,
      ),
    ];

    final newMarkers = <MapPinData>[
      MapPinData(
        id: 'pickup',
        point: pickup,
        hue: MapPinData.hueGreen,
        title: 'Pickup',
      ),
      MapPinData(
        id: 'dropoff',
        point: dropoff,
        hue: MapPinData.hueRed,
        title: 'Dropoff',
      ),
    ];

    final newCircles = <MapCircleData>[];
    if (showCorridor && points.isNotEmpty) {
      final step = (points.length ~/ 10) + 1;
      for (int i = 0; i < points.length; i += step) {
        newCircles.add(MapCircleData(
          id: 'corridor_$i',
          center: points[i],
          radiusMeters: AppConstants.matchRadiusMeters,
          fillColor: AppTheme.accentGreen.withValues(alpha: 0.06),
          strokeColor: AppTheme.accentGreen.withValues(alpha: 0.22),
          strokeWidth: 1,
        ));
      }
    }

    final preserved = state.markers
        .where((m) => m.id != 'pickup' && m.id != 'dropoff')
        .toList();

    state = state.copyWith(
      polylines: newPolylines,
      markers: [...preserved, ...newMarkers],
      circles: newCircles,
    );

    if (!state.isMapReady) return;
    final allPoints = [...points, pickup, dropoff];
    state.mapController?.fitPoints(allPoints, padding: 64);
  }

  // ── Show matching drivers on map ───────────────────────────
  void showDriverMarkers(List<Ride> rides) {
    final driverMarkers = rides.map((ride) {
      return MapPinData(
        id: 'driver_${ride.id}',
        point: ride.origin,
        hue: MapPinData.hueAzure,
        title: ride.driverName,
      );
    }).toList();

    final existing = state.markers
        .where((m) => m.id == 'pickup' || m.id == 'dropoff')
        .toList();

    state = state.copyWith(markers: [...existing, ...driverMarkers]);
  }

  // ── Live car marker update ────────────────────────────────
  void updateDriverLocation(String driverId, LiveLocation location) {
    final markerId = 'live_driver_$driverId';
    final newMarker = MapPinData(
      id: markerId,
      point: location.latLng,
      hue: MapPinData.hueGreen,
      rotation: location.heading,
      title: 'Driver',
    );

    final updated = state.markers.where((m) => m.id != markerId).toList()
      ..add(newMarker);
    state = state.copyWith(markers: updated);
  }

  // ── Start live location upload (driver) ───────────────────
  void startLocationUpload(String? rideId, {String? driverId}) {
    _locationService.requestLocationPermission();
    _locationSub?.cancel();
    _locationSub = _locationService.getLocationStream().listen((pos) async {
      final liveLatLng = LatLng(pos.latitude, pos.longitude);
      if (mounted) {
        state = state.copyWith(currentLocation: liveLatLng);
      }
      final activeDriverId = driverId ?? _db.currentUserId;
      if (activeDriverId == null) return;
      try {
        await _db.upsertLiveLocation(
          driverId: activeDriverId,
          latitude: pos.latitude,
          longitude: pos.longitude,
          bearing: pos.heading,
          speed: pos.speed,
        );
      } catch (e) {
        debugPrint('Location upload error: $e');
      }
    });
  }

  void stopLocationUpload() {
    _locationSub?.cancel();
    _locationSub = null;
  }

  // ── Clear map ─────────────────────────────────────────────
  void clearMap() {
    state = state.copyWith(
      markers: const [],
      polylines: const [],
      circles: const [],
    );
  }

  void addUserLocationMarker(LatLng location) {
    final marker = MapPinData(
      id: 'user_location',
      point: location,
      hue: MapPinData.hueBlue,
      title: 'You',
    );
    final updated = state.markers.where((m) => m.id != 'user_location').toList()
      ..add(marker);
    state = state.copyWith(markers: updated);
  }

  /// Displays live navigation route from [driverPos] to [target] (passenger pickup or dropoff),
  /// plus optional planned corridor and followed breadcrumb path like Uber/Ola.
  void showLiveNavigationToTarget({
    required LatLng driverPos,
    required LatLng target,
    required String targetTitle,
    required String targetAddress,
    List<LatLng>? routePoints,
    List<LatLng>? plannedRoutePoints,
    List<LatLng>? followedPoints,
    bool isPickupLeg = true,
    bool fitBounds = false,
    bool followNavCamera = false,
    double bearing = 0,
  }) {
    final linePoints =
        (routePoints != null && routePoints.length >= 2) ? routePoints : [driverPos, target];

    final navMarkers = <MapPinData>[
      MapPinData(
        id: 'live_driver_self',
        point: driverPos,
        hue: MapPinData.hueAzure,
        rotation: bearing,
        title: 'Your Live Location',
      ),
      MapPinData(
        id: 'nav_target',
        point: target,
        hue: isPickupLeg ? MapPinData.hueGreen : MapPinData.hueRed,
        title: targetTitle,
        snippet: targetAddress,
      ),
    ];

    final nextPolylines = <MapPolylineData>[
      if (plannedRoutePoints != null && plannedRoutePoints.length >= 2)
        MapPolylineData(
          id: 'planned_corridor',
          points: plannedRoutePoints,
          color: const Color(0x5564748B),
          width: 4,
        ),
      if (followedPoints != null && followedPoints.length >= 2)
        MapPolylineData(
          id: 'followed_trail',
          points: followedPoints,
          color: const Color(0xFF0E6B2F),
          width: 6,
        ),
      MapPolylineData(
        id: 'live_nav_route',
        points: linePoints,
        color: isPickupLeg ? const Color(0xFF2563EB) : AppTheme.accentGreen,
        width: 7,
      ),
    ];

    state = state.copyWith(
      currentLocation: driverPos,
      markers: navMarkers,
      polylines: nextPolylines,
    );

    if (!state.isMapReady) return;
    if (followNavCamera && !fitBounds) {
      state.mapController?.followNavigation(
        driverPos,
        bearing: bearing,
        zoom: 17.0,
        tilt: 42.0,
      );
    } else if (fitBounds) {
      state.mapController?.fitPoints([...linePoints, driverPos, target], padding: 64);
    }
  }

  @override
  void dispose() {
    stopLocationUpload();
    super.dispose();
  }
}

final mapProvider =
    StateNotifierProvider<MapNotifier, MapState>((ref) {
  return MapNotifier(
    ref.read(mapsServiceProvider),
    ref.read(supabaseDataSourceProvider),
  );
});
