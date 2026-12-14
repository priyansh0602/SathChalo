// lib/presentation/providers/driver_provider.dart
import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../data/datasources/local_storage_service.dart';
import '../../data/datasources/maps_service.dart';
import '../../data/datasources/supabase_datasource.dart';
import '../../data/models/map_models.dart';
import '../../domain/entities/ride.dart';
import 'app_providers.dart';
import 'map_provider.dart';

class DriverState {
  final String originAddress;
  final String destinationAddress;
  final LatLng? originLocation;
  final LatLng? destinationLocation;
  final List<RouteOption> routeOptions;
  final RouteOption? selectedRoute;
  final List<PlaceSuggestion> suggestions;
  final Ride? activeRide;
  final List<Booking> rideBookings;
  final int availableSeats;
  final double pricePerSeat;
  final DateTime? departureTime;
  final bool isLoading;
  final bool isLoadingSuggestions;
  final String? errorMessage;
  final DriverStep step;
  final bool isOnRide;
  final List<Map<String, dynamic>> passengersOnRoute;

  const DriverState({
    this.originAddress = '',
    this.destinationAddress = '',
    this.originLocation,
    this.destinationLocation,
    this.routeOptions = const [],
    this.selectedRoute,
    this.suggestions = const [],
    this.activeRide,
    this.rideBookings = const [],
    this.availableSeats = 3,
    this.pricePerSeat = 0,
    this.departureTime,
    this.isLoading = false,
    this.isLoadingSuggestions = false,
    this.errorMessage,
    this.step = DriverStep.idle,
    this.isOnRide = false,
    this.passengersOnRoute = const [],
  });

  DriverState copyWith({
    String? originAddress,
    String? destinationAddress,
    LatLng? originLocation,
    LatLng? destinationLocation,
    List<RouteOption>? routeOptions,
    RouteOption? selectedRoute,
    List<PlaceSuggestion>? suggestions,
    Ride? activeRide,
    List<Booking>? rideBookings,
    int? availableSeats,
    double? pricePerSeat,
    DateTime? departureTime,
    bool? isLoading,
    bool? isLoadingSuggestions,
    String? errorMessage,
    DriverStep? step,
    bool? isOnRide,
    List<Map<String, dynamic>>? passengersOnRoute,
    bool clearError = false,
  }) {
    return DriverState(
      originAddress: originAddress ?? this.originAddress,
      destinationAddress: destinationAddress ?? this.destinationAddress,
      originLocation: originLocation ?? this.originLocation,
      destinationLocation: destinationLocation ?? this.destinationLocation,
      routeOptions: routeOptions ?? this.routeOptions,
      selectedRoute: selectedRoute ?? this.selectedRoute,
      suggestions: suggestions ?? this.suggestions,
      activeRide: activeRide ?? this.activeRide,
      rideBookings: rideBookings ?? this.rideBookings,
      availableSeats: availableSeats ?? this.availableSeats,
      pricePerSeat: pricePerSeat ?? this.pricePerSeat,
      departureTime: departureTime ?? this.departureTime,
      isLoading: isLoading ?? this.isLoading,
      isLoadingSuggestions: isLoadingSuggestions ?? this.isLoadingSuggestions,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      step: step ?? this.step,
      isOnRide: isOnRide ?? this.isOnRide,
      passengersOnRoute: passengersOnRoute ?? this.passengersOnRoute,
    );
  }
}

enum DriverStep {
  idle,
  destinationInput,
  fetchingRoutes,
  routeSelection,
  rideDetails,
  ridePublished,
  activeRide,
  otpEntry,
}

// ── Driver Notifier ───────────────────────────────────────────
class DriverNotifier extends StateNotifier<DriverState> {
  final MapsService _maps;
  final SupabaseDataSource _db;
  final LocalStorageService _storage;
  Timer? _debounceTimer;
  RealtimeChannel? _bookingChannel;
  Timer? _proximityCheckTimer;
  Timer? _passengersRefreshTimer;
  Timer? _bookingsPollTimer;
  Timer? _deviationCheckTimer;
  final LatLng? Function() _getCurrentLocation;
  final String? Function() _getCurrentUserId;
  void Function()? onDeviationDetected;

  DriverNotifier(
    this._maps,
    this._db,
    this._storage,
    this._getCurrentLocation,
    this._getCurrentUserId,
  ) : super(const DriverState());

  void syncRide(Ride ride, [List<Map<String, dynamic>>? passengers]) {
    final alreadySynced = state.activeRide?.id == ride.id;
    if (alreadySynced) {
      _loadBookings();
      return;
    }
    _cleanupSubscriptions();
    state = state.copyWith(
      activeRide: ride,
      originAddress: ride.originAddress,
      destinationAddress: ride.destinationAddress,
      originLocation: LatLng(ride.origin.latitude, ride.origin.longitude),
      destinationLocation:
          LatLng(ride.destination.latitude, ride.destination.longitude),
      availableSeats: ride.availableSeats,
      pricePerSeat: ride.pricePerSeat,
      isOnRide: ride.status == RideStatus.active,
      passengersOnRoute: passengers ?? state.passengersOnRoute,
      step: DriverStep.activeRide,
    );
    _subscribeToBookings(ride.id);
    _startBookingsPolling();
    _startDeviationCheck();
    _startPassengersRefresh(ride.id);
    _loadBookings();
  }

  void _startBookingsPolling() {
    _bookingsPollTimer?.cancel();
    _bookingsPollTimer =
        Timer.periodic(const Duration(seconds: 3), (timer) async {
      if (!mounted || state.activeRide == null) {
        timer.cancel();
        return;
      }
      await _loadBookings();
    });
  }

  void _startPassengersRefresh(String rideId) {
    _passengersRefreshTimer?.cancel();
    _passengersRefreshTimer = Timer.periodic(const Duration(seconds: 30), (timer) async {
      if (!mounted) {
        timer.cancel();
        return;
      }
      try {
        final passengers = await _db.getPassengersOnRoute(rideId: rideId);
        if (mounted) {
          state = state.copyWith(passengersOnRoute: passengers);
        }
      } catch (_) {}
    });
  }


  // ── Auto-fill origin from GPS ──────────────────────────────
  Future<void> autoFillOrigin(LatLng location) async {
    try {
      final address = await _maps.reverseGeocode(
        location.latitude,
        location.longitude,
      );
      state = state.copyWith(
        originAddress: address,
        originLocation: location,
      );
    } catch (_) {
      state = state.copyWith(
        originAddress: 'Current Location',
        originLocation: location,
      );
    }
  }

  // ── Search destination ─────────────────────────────────────
  Future<void> searchDestination(String query) async {
    state = state.copyWith(
        destinationAddress: query, step: DriverStep.destinationInput);

    _debounceTimer?.cancel();
    if (query.length < 2) {
      state = state.copyWith(suggestions: []);
      return;
    }

    _debounceTimer = Timer(const Duration(milliseconds: 400), () async {
      state = state.copyWith(isLoadingSuggestions: true);
      try {
        final suggestions = await _maps.getPlaceSuggestions(
          input: query,
          biasLocation: state.originLocation,
        );
        state = state.copyWith(
            suggestions: suggestions, isLoadingSuggestions: false);
      } catch (_) {
        state = state.copyWith(
            suggestions: [], isLoadingSuggestions: false);
      }
    });
  }

  // ── Select destination & fetch routes ─────────────────────
  Future<void> selectDestination(PlaceSuggestion suggestion) async {
    state = state.copyWith(
      isLoading: true,
      suggestions: [],
      destinationAddress: suggestion.mainText,
      step: DriverStep.fetchingRoutes,
    );

    try {
      final latLng = suggestion.location ??
          await _maps.getPlaceLatLng(
            suggestion.placeId,
            suggestion: suggestion,
          );
      if (latLng == null) throw Exception('Could not get coordinates');

      state = state.copyWith(destinationLocation: latLng);

      final routes = await _maps.getRouteOptions(
        origin: state.originLocation!,
        destination: latLng,
      );

      state = state.copyWith(
        routeOptions: routes,
        selectedRoute: routes.isNotEmpty ? routes.first : null,
        isLoading: false,
        step: DriverStep.routeSelection,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: e.toString(),
        step: DriverStep.idle,
      );
    }
  }

  void selectRoute(RouteOption route) {
    state = state.copyWith(selectedRoute: route);
  }

  void confirmRoute() {
    state = state.copyWith(step: DriverStep.rideDetails);
  }

  void setSeats(int seats) => state = state.copyWith(availableSeats: seats);
  void setPrice(double price) => state = state.copyWith(pricePerSeat: price);
  void setDepartureTime(DateTime time) =>
      state = state.copyWith(departureTime: time);

  // ── Publish ride ───────────────────────────────────────────
  Future<void> publishRide() async {
    final route = state.selectedRoute;
    if (route == null ||
        state.originLocation == null ||
        state.destinationLocation == null) return;

    state = state.copyWith(isLoading: true);
    try {
      final driverId = _getCurrentUserId() ?? _db.currentUserId;
      if (driverId == null) {
        throw Exception('Please sign in first to publish a ride.');
      }

      // CLEANUP: Cancel any phantom duplicate rides before creating a new one!
      await _db.cancelAllMyPreviousRides(driverId);

      final ride = await _db.createRide(
        driverId: driverId,
        originAddress: state.originAddress,
        destinationAddress: state.destinationAddress,
        originLat: state.originLocation!.latitude,
        originLng: state.originLocation!.longitude,
        destinationLat: state.destinationLocation!.latitude,
        destinationLng: state.destinationLocation!.longitude,
        routePolyline: route.encodedPolyline,
        availableSeats: state.availableSeats,
        departureTime: state.departureTime ??
            DateTime.now().add(const Duration(minutes: 15)),
        pricePerSeat: state.pricePerSeat,
      );

      state = state.copyWith(
        activeRide: ride.toEntity(),
        isLoading: false,
        step: DriverStep.ridePublished,
      );

      // Subscribe to incoming bookings + poll every 3s for multi-device sync
      _subscribeToBookings(ride.id);
      _startBookingsPolling();
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Failed to publish: ${e.toString()}',
      );
    }
  }

  void _subscribeToBookings(String rideId) {
    if (_bookingChannel != null) {
      try {
        _db.removeChannel(_bookingChannel!);
      } catch (_) {}
      _bookingChannel = null;
    }
    _bookingChannel = _db.subscribeToBookingUpdates(
      rideId: rideId,
      onUpdate: (bookingModel, deletedId) {
        if (deletedId != null) {
          // Remove deleted booking from UI immediately
          final updated = state.rideBookings.where((b) => b.id != deletedId).toList();
          state = state.copyWith(rideBookings: updated);
        } else if (bookingModel != null) {
          final booking = bookingModel.toDomain();
          final existingIdx =
              state.rideBookings.indexWhere((b) => b.id == booking.id);
          if (existingIdx >= 0) {
            final updated = [...state.rideBookings];
            updated[existingIdx] = booking;
            state = state.copyWith(rideBookings: updated);
          } else {
            state = state.copyWith(
                rideBookings: [...state.rideBookings, booking]);
          }
          // Refresh joined passenger profile details
          _loadBookings();
        }
      },
    );
  }

  // ── Accept a booking ───────────────────────────────────────
  Future<void> acceptBooking(String bookingId) async {
    if (state.activeRide == null) return;
    final match = state.rideBookings.where((b) => b.id == bookingId).toList();
    final seatsNeeded = match.isNotEmpty ? match.first.seatsRequested : 1;
    final currentSeats = state.availableSeats;
    if (currentSeats < seatsNeeded) {
      state = state.copyWith(errorMessage: 'Not enough seats available');
      return;
    }

    try {
      if (!bookingId.startsWith('local_')) {
        try {
          await _db.updateBookingStatus(
            bookingId: bookingId,
            status: 'accepted',
          );
          await _db.decrementAvailableSeats(
            state.activeRide!.id,
            count: seatsNeeded,
          );
        } catch (_) {
          await _updateLocalBookingStatus(bookingId, 'accepted');
        }
      } else {
        await _updateLocalBookingStatus(bookingId, 'accepted');
      }
      await _storage.decrementLocalRideSeats(state.activeRide!.id, seatsNeeded);

      final nextSeats = (currentSeats - seatsNeeded).clamp(0, currentSeats);
      final updatedList = state.rideBookings
          .map((b) =>
              b.id == bookingId ? b.copyWith(status: BookingStatus.accepted) : b)
          .toList();
      state = state.copyWith(
        availableSeats: nextSeats,
        rideBookings: updatedList,
      );
      await _loadBookings();
    } catch (e) {
      state = state.copyWith(errorMessage: 'Could not accept booking: $e');
    }
  }

  Future<void> rejectBooking(String bookingId) async {
    try {
      final match = state.rideBookings.where((b) => b.id == bookingId).toList();
      final wasAccepted = match.isNotEmpty &&
          (match.first.isAccepted || match.first.isActive);
      final seatsToRestore = match.isNotEmpty ? match.first.seatsRequested : 1;

      if (!bookingId.startsWith('local_')) {
        try {
          await _db.updateBookingStatus(
            bookingId: bookingId,
            status: 'rejected',
          );
          if (wasAccepted && state.activeRide != null) {
            await _db.incrementAvailableSeats(
              state.activeRide!.id,
              count: seatsToRestore,
            );
          }
        } catch (_) {
          await _updateLocalBookingStatus(bookingId, 'rejected');
        }
      } else {
        await _updateLocalBookingStatus(bookingId, 'rejected');
      }

      if (wasAccepted && state.activeRide != null) {
        await _storage.restoreLocalRideSeats(
          state.activeRide!.id,
          seatsToRestore,
        );
      }

      final updatedList = state.rideBookings
          .map((b) =>
              b.id == bookingId ? b.copyWith(status: BookingStatus.rejected) : b)
          .toList();
      state = state.copyWith(
        availableSeats: wasAccepted
            ? state.availableSeats + seatsToRestore
            : state.availableSeats,
        rideBookings: updatedList,
      );
      await _loadBookings();
    } catch (e) {
      state = state.copyWith(errorMessage: 'Could not decline booking: $e');
    }
  }

  Future<void> _updateLocalBookingStatus(
    String bookingId,
    String status, {
    bool? otpVerified,
  }) async {
    final local = await _storage.loadLocalBookings();
    final idx = local.indexWhere((b) => b.id == bookingId);
    if (idx < 0) return;
    await _storage.saveLocalBooking(
      local[idx].copyWith(
        status: status,
        otpVerified: otpVerified,
        acceptedAt: status == 'accepted' ? DateTime.now() : null,
      ),
    );
  }

  Future<void> _loadBookings() async {
    if (state.activeRide == null) return;
    final rideId = state.activeRide!.id;
    final byId = <String, Booking>{};
    try {
      final rawBookings = await _db.getBookingsByRide(rideId);
      for (final b in rawBookings) {
        final entity = b.toDomain();
        byId[entity.id] = entity;
      }
    } catch (_) {}

    final localBookings = await _storage.loadLocalBookings();
    for (final b in localBookings.where((b) => b.rideId == rideId)) {
      byId.putIfAbsent(b.id, () => b.toDomain());
    }
    state = state.copyWith(rideBookings: byId.values.toList());
  }

  // ── Verify OTP ─────────────────────────────────────────────
  Future<Map<String, dynamic>> verifyOtp(
      String bookingId, String otp) async {
    final cleanOtp = otp.trim();
    if (cleanOtp.length != 4) {
      return {'success': false, 'message': 'Enter all 4 digits of OTP.'};
    }

    if (!bookingId.startsWith('local_')) {
      final res = await _db.verifyOtpAndStart(
        bookingId: bookingId,
        otp: cleanOtp,
      );
      if (res['success'] == true) {
        final updatedList = state.rideBookings
            .map((b) => b.id == bookingId
                ? b.copyWith(otpVerified: true, status: BookingStatus.inProgress)
                : b)
            .toList();
        state = state.copyWith(rideBookings: updatedList);
        await startRide();
        await _loadBookings();
      }
      return res;
    }

    final local = await _storage.loadLocalBookings();
    final idx = local.indexWhere((b) => b.id == bookingId);
    if (idx >= 0) {
      final b = local[idx];
      if (b.otp == cleanOtp) {
        await _updateLocalBookingStatus(
          bookingId,
          'in_progress',
          otpVerified: true,
        );
        await startRide();
        await _loadBookings();
        return {'success': true, 'booking_id': bookingId};
      }
      return {'success': false, 'message': 'Wrong OTP code.'};
    }

    final memMatch = state.rideBookings.where((b) => b.id == bookingId).toList();
    if (memMatch.isNotEmpty && memMatch.first.otpCode == cleanOtp) {
      final updatedList = state.rideBookings
          .map((b) => b.id == bookingId
              ? b.copyWith(otpVerified: true, status: BookingStatus.inProgress)
              : b)
          .toList();
      state = state.copyWith(rideBookings: updatedList);
      await startRide();
      return {'success': true, 'booking_id': bookingId};
    }

    return {'success': false, 'message': 'Wrong OTP code.'};
  }

  // ── Check if driver is near pickup ─────────────────────────
  Future<bool> checkProximityToPickup(LatLng pickupLocation) async {
    return await _db.checkDriverProximity(
      rideId: state.activeRide?.id ?? '',
      lat: pickupLocation.latitude,
      lng: pickupLocation.longitude,
    );
  }

  // ── Start active ride ──────────────────────────────────────
  Future<void> startRide() async {
    state = state.copyWith(isOnRide: true, step: DriverStep.activeRide);
    _startDeviationCheck();
    final rideId = state.activeRide?.id;
    if (rideId != null && !rideId.startsWith('local_') && !rideId.startsWith('demo_')) {
      try {
        await _db.updateRideStatus(rideId: rideId, status: 'active');
      } catch (_) {}
    }
  }

  void _startDeviationCheck() {
    _deviationCheckTimer?.cancel();
    _deviationCheckTimer = Timer.periodic(const Duration(seconds: 10), (timer) async {
      if (state.activeRide == null || !state.isOnRide) return;
      final currentLoc = _getCurrentLocation();
      if (currentLoc == null) return;

      final polylineStr = state.activeRide!.routePolyline;
      final points = _maps.decodePolyline(polylineStr);
      final isNear = _maps.isPointNearPolyline(
        point: currentLoc,
        polylinePoints: points,
        radiusMeters: 500,
      );

      if (!isNear) {
        onDeviationDetected?.call();
      }
    });
  }

  // ── End ride ──────────────────────────────────────────────
  Future<void> endRide() async {
    if (state.activeRide == null) return;
    try {
      await _db.completeBookingsForRide(state.activeRide!.id);
      await _db.updateRideStatus(
          rideId: state.activeRide!.id, status: 'completed');
    } catch (_) {}
    _cleanupSubscriptions();
    state = const DriverState();
  }

  void _cleanupSubscriptions() {
    if (_bookingChannel != null) {
      _db.removeChannel(_bookingChannel!);
      _bookingChannel = null;
    }
    _bookingsPollTimer?.cancel();
    _passengersRefreshTimer?.cancel();
    _proximityCheckTimer?.cancel();
    _deviationCheckTimer?.cancel();
  }

  void reset() {
    _cleanupSubscriptions();
    _debounceTimer?.cancel();
    state = const DriverState();
  }

  @override
  void dispose() {
    _cleanupSubscriptions();
    _debounceTimer?.cancel();
    super.dispose();
  }
}

final driverProvider =
    StateNotifierProvider<DriverNotifier, DriverState>((ref) {
  final maps = ref.watch(mapsServiceProvider);
  final db = ref.watch(supabaseDataSourceProvider);
  final storage = ref.watch(localStorageServiceProvider);
  final notifier = DriverNotifier(
    maps,
    db,
    storage,
    () => ref.read(mapProvider).currentLocation,
    () => ref.read(authProvider)?.id ?? db.currentUserId,
  );

  return notifier;
});