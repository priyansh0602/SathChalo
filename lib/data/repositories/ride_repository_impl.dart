import 'package:latlong2/latlong.dart';
import '../../core/constants/app_constants.dart';
import '../datasources/local_storage_service.dart';
import '../datasources/maps_service.dart';
import '../datasources/supabase_datasource.dart';
import '../models/profile_model.dart';

abstract class RideRepository {
  Future<List<RideModel>> findMatchingRides({
    required double pickupLat,
    required double pickupLng,
    required double dropoffLat,
    required double dropoffLng,
    String vehicleType = 'all',
    int seatsNeeded = 1,
    DateTime? requestedTime,
    String? communityDomain,
    bool trustedCircleOnly = false,
    bool womenOnly = false,
    bool requesterIsFemale = false,
  });

  Future<RideModel> createRide({
    required String driverId,
    required String originAddress,
    required String destinationAddress,
    required double originLat,
    required double originLng,
    required double destinationLat,
    required double destinationLng,
    required String routePolyline,
    required int availableSeats,
    required DateTime departureTime,
    double? pricePerSeat,
    String vehicleType = 'car',
    bool isRecurring = false,
    List<String> recurringDays = const [],
    String? communityDomain,
    bool isWomenOnly = false,
    ProfileModel? driverProfile,
  });

  Future<BookingModel> requestSeat({
    required String rideId,
    required String passengerId,
    required String pickupAddress,
    required String dropoffAddress,
    required double pickupLat,
    required double pickupLng,
    required double dropoffLat,
    required double dropoffLng,
    int seatsRequested = 1,
    String vehicleType = 'car',
    ProfileModel? passengerProfile,
  });

  Future<bool> acceptBooking(String bookingId);
  Future<bool> rejectBooking(String bookingId);
  Future<bool> verifyOtp({required String bookingId, required String otp});
  Future<bool> startRide(String rideId);
  Future<bool> completeRide(String rideId);
  Future<List<BookingModel>> getRideBookings(String rideId);
  Future<ProfileModel?> getProfile(String userId);
  Future<ProfileModel> upsertProfile(ProfileModel profile);
}

class RideRepositoryImpl implements RideRepository {
  final SupabaseDataSource _supabase;
  final MapsService _mapsService;
  final LocalStorageService _storage;

  RideRepositoryImpl({
    required SupabaseDataSource supabase,
    required MapsService mapsService,
    required LocalStorageService storage,
  })  : _supabase = supabase,
        _mapsService = mapsService,
        _storage = storage;

  // ─── Smart Matching (~1.5 km corridor, same direction, ±15 min) ──────────
  @override
  Future<List<RideModel>> findMatchingRides({
    required double pickupLat,
    required double pickupLng,
    required double dropoffLat,
    required double dropoffLng,
    String vehicleType = 'all',
    int seatsNeeded = 1,
    DateTime? requestedTime,
    String? communityDomain,
    bool trustedCircleOnly = false,
    bool womenOnly = false,
    bool requesterIsFemale = false,
  }) async {
    if (womenOnly && !requesterIsFemale) {
      return [];
    }
    final pickup = LatLng(pickupLat, pickupLng);
    final dropoff = LatLng(dropoffLat, dropoffLng);

    final candidateRides = <RideModel>[];

    // 1. Query Supabase pending/active rides directly and attach driver profiles
    final seenIds = <String>{};
    var supabaseOnline = false;
    try {
      final allRides = await _supabase.client
          .from(AppConstants.ridesTable)
          .select()
          .inFilter('status', ['pending', 'active', 'in_progress'])
          .order('created_at', ascending: false)
          .limit(50);

      supabaseOnline = true;
      final parsedRides = <RideModel>[];
      for (final item in (allRides as List)) {
        final ride = RideModel.fromJson(item as Map<String, dynamic>);
        if (seenIds.add(ride.id)) {
          parsedRides.add(ride);
        }
      }

      if (parsedRides.isNotEmpty) {
        final profilesMap = await _supabase.getProfilesByIds(
          parsedRides.map((r) => r.driverId).toList(),
        );
        for (final ride in parsedRides) {
          final driverProfile = profilesMap[ride.driverId];
          candidateRides.add(
            driverProfile != null ? ride.copyWith(driver: driverProfile) : ride,
          );
        }
      }
    } catch (_) {}

    // 2. Also merge Supabase PostGIS RPC results if deployed (only when filtering single vehicle type)
    if (vehicleType != 'all') {
      try {
        final serverResults = await _supabase.findMatchingRides(
          pickupLat: pickupLat,
          pickupLng: pickupLng,
          dropoffLat: dropoffLat,
          dropoffLng: dropoffLng,
          radiusMeters: AppConstants.matchRadiusMeters,
          vehicleType: vehicleType,
          seatsNeeded: seatsNeeded,
        );
        supabaseOnline = true;
        for (final ride in serverResults) {
          if (seenIds.add(ride.id)) {
            candidateRides.add(ride);
          }
        }
      } catch (_) {}
    }

    // 3. Only merge local / seeded Jaipur demo rides when offline (so fake demo rides
    //    never masquerade as real drivers during live two-device testing).
    if (!supabaseOnline) {
      final localRides = await _storage.loadLocalRides();
      final seeded = _storage.seededJaipurRides(anchorTime: requestedTime);
      for (final ride in [...localRides, ...seeded]) {
        if (seenIds.add(ride.id)) {
          candidateRides.add(ride);
        }
      }
    }

    // 4. Apply smart direction + 1.5 km corridor + ±15 min + women-only filters
    return candidateRides.where((ride) {
      if (ride.availableSeats < seatsNeeded) return false;
      if (vehicleType != 'all' && ride.vehicleType != vehicleType) return false;

      // Both rider and driver must be Aadhaar-verified women when either enables Women-Only Mode
      if (womenOnly) {
        if (!requesterIsFemale) return false;
        final driverIsFemale = ride.driver?.isFemaleVerified ?? false;
        if (!ride.isWomenOnly && !driverIsFemale) return false;
      }
      if (ride.isWomenOnly && !requesterIsFemale) {
        return false;
      }

      if (trustedCircleOnly &&
          communityDomain != null &&
          communityDomain.isNotEmpty &&
          ride.communityDomain != null &&
          ride.communityDomain!.isNotEmpty &&
          ride.communityDomain != communityDomain) {
        return false;
      }

      if (requestedTime != null && !_matchesTimeWindow(ride, requestedTime)) {
        return false;
      }

      if (ride.routePolyline.isEmpty) return false;
      final polyPoints = _mapsService.decodePolyline(ride.routePolyline);
      if (polyPoints.length < 2) return false;

      return _mapsService.isDirectionCompatible(
        pickup: pickup,
        dropoff: dropoff,
        polylinePoints: polyPoints,
        radiusMeters: AppConstants.matchRadiusMeters,
      );
    }).toList();
  }

  bool _matchesTimeWindow(RideModel ride, DateTime requested) {
    final dep = ride.departureTime;
    if (ride.isRecurring) {
      final depMinutes = dep.hour * 60 + dep.minute;
      final reqMinutes = requested.hour * 60 + requested.minute;
      return (depMinutes - reqMinutes).abs() <=
          AppConstants.matchTimeWindowMinutes;
    }
    return dep.difference(requested).abs().inMinutes <=
        AppConstants.matchTimeWindowMinutes;
  }

  // ─── Create Ride (Supabase + Local fallback) ──────────────────────────────
  @override
  Future<RideModel> createRide({
    required String driverId,
    required String originAddress,
    required String destinationAddress,
    required double originLat,
    required double originLng,
    required double destinationLat,
    required double destinationLng,
    required String routePolyline,
    required int availableSeats,
    required DateTime departureTime,
    double? pricePerSeat,
    String vehicleType = 'car',
    bool isRecurring = false,
    List<String> recurringDays = const [],
    String? communityDomain,
    bool isWomenOnly = false,
    ProfileModel? driverProfile,
  }) async {
    final verifiedWomenOnly =
        isWomenOnly && (driverProfile?.isFemaleVerified ?? false);
    try {
      if (driverProfile != null) {
        await _supabase.ensureProfileExists(driverProfile);
      }
      await _supabase.cancelAllMyPreviousRides(driverId);
      final remote = await _supabase.createRide(
        driverId: driverId,
        originAddress: originAddress,
        destinationAddress: destinationAddress,
        originLat: originLat,
        originLng: originLng,
        destinationLat: destinationLat,
        destinationLng: destinationLng,
        routePolyline: routePolyline,
        availableSeats: availableSeats,
        departureTime: departureTime,
        pricePerSeat: pricePerSeat,
        vehicleType: vehicleType,
        isRecurring: isRecurring,
        recurringDays: recurringDays,
        communityDomain: communityDomain,
        isWomenOnly: verifiedWomenOnly,
      );
      final enriched = remote.copyWith(
        isRecurring: isRecurring,
        recurringDays: recurringDays,
        communityDomain: communityDomain,
        isWomenOnly: verifiedWomenOnly,
        driver: driverProfile,
      );
      await _storage.saveLocalRide(enriched);
      return enriched;
    } catch (_) {
      final localRide = RideModel(
        id: 'local_ride_${DateTime.now().millisecondsSinceEpoch}',
        driverId: driverId,
        originAddress: originAddress,
        destinationAddress: destinationAddress,
        originLat: originLat,
        originLng: originLng,
        destinationLat: destinationLat,
        destinationLng: destinationLng,
        routePolyline: routePolyline,
        availableSeats: availableSeats,
        totalSeats: availableSeats,
        departureTime: departureTime,
        status: AppConstants.statusPending,
        pricePerSeat: pricePerSeat,
        vehicleType: vehicleType,
        isRecurring: isRecurring,
        recurringDays: recurringDays,
        communityDomain: communityDomain,
        isWomenOnly: verifiedWomenOnly,
        driver: driverProfile,
        createdAt: DateTime.now(),
      );
      await _storage.saveLocalRide(localRide);
      return localRide;
    }
  }

  // ─── Request Seat ─────────────────────────────────────────────────────────
  @override
  Future<BookingModel> requestSeat({
    required String rideId,
    required String passengerId,
    required String pickupAddress,
    required String dropoffAddress,
    required double pickupLat,
    required double pickupLng,
    required double dropoffLat,
    required double dropoffLng,
    int seatsRequested = 1,
    String vehicleType = 'car',
    ProfileModel? passengerProfile,
  }) async {
    try {
      if (passengerProfile != null) {
        await _supabase.ensureProfileExists(passengerProfile);
      }
      return await _supabase.createBooking(
        rideId: rideId,
        passengerId: passengerId,
        pickupAddress: pickupAddress,
        dropoffAddress: dropoffAddress,
        pickupLat: pickupLat,
        pickupLng: pickupLng,
        dropoffLat: dropoffLat,
        dropoffLng: dropoffLng,
        seatsRequested: seatsRequested,
        vehicleType: vehicleType,
      );
    } catch (_) {
      final otp =
          (1000 + (DateTime.now().millisecondsSinceEpoch % 9000)).toString();
      final booking = BookingModel(
        id: 'local_booking_${DateTime.now().millisecondsSinceEpoch}',
        rideId: rideId,
        passengerId: passengerId,
        pickupAddress: pickupAddress,
        dropoffAddress: dropoffAddress,
        pickupLat: pickupLat,
        pickupLng: pickupLng,
        dropoffLat: dropoffLat,
        dropoffLng: dropoffLng,
        status: AppConstants.bookingPending,
        otp: otp,
        otpVerified: false,
        seatsRequested: seatsRequested,
        vehicleType: vehicleType,
        requestedAt: DateTime.now(),
      );
      await _storage.saveLocalBooking(booking);
      return booking;
    }
  }

  // ─── Booking Actions ──────────────────────────────────────────────────────
  @override
  Future<bool> acceptBooking(String bookingId) async {
    try {
      await _supabase.updateBookingStatus(
        bookingId: bookingId,
        status: 'accepted',
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> rejectBooking(String bookingId) async {
    try {
      await _supabase.updateBookingStatus(
        bookingId: bookingId,
        status: 'rejected',
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> verifyOtp({
    required String bookingId,
    required String otp,
  }) async {
    return await _supabase.verifyOtp(bookingId: bookingId, otp: otp);
  }

  @override
  Future<bool> startRide(String rideId) async {
    try {
      await _supabase.updateRideStatus(
          rideId: rideId, status: 'active');
      final bookings = await _supabase.getBookingsByRide(rideId);
      for (final b in bookings) {
        if (b.isAccepted) {
          await _supabase.updateBookingStatus(
              bookingId: b.id, status: 'in_progress');
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> completeRide(String rideId) async {
    try {
      await _supabase.updateRideStatus(rideId: rideId, status: 'completed');
      final bookings = await _supabase.getBookingsByRide(rideId);
      for (final b in bookings) {
        if (b.isInProgress) {
          await _supabase.updateBookingStatus(
              bookingId: b.id, status: 'completed');
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<List<BookingModel>> getRideBookings(String rideId) async {
    try {
      return await _supabase.getBookingsByRide(rideId);
    } catch (_) {
      final local = await _storage.loadLocalBookings();
      return local.where((b) => b.rideId == rideId).toList();
    }
  }

  @override
  Future<ProfileModel?> getProfile(String userId) async {
    return await _supabase.getProfile(userId);
  }

  @override
  Future<ProfileModel> upsertProfile(ProfileModel profile) async {
    return await _supabase.upsertProfile(profile);
  }
}
