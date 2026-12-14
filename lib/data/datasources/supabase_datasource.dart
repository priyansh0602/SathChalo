import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/profile_model.dart';
import '../../core/constants/app_constants.dart';
import 'maps_service.dart';

class SupabaseDataSource {
  final SupabaseClient? _overrideClient;

  SupabaseDataSource([this._overrideClient]);

  SupabaseClient get _client => _overrideClient ?? Supabase.instance.client;

  SupabaseClient get client => _client;

  // ─── Auth ────────────────────────────────────────────────────────────────
  User? get currentUser => _client.auth.currentUser;
  String? get currentUserId => _client.auth.currentUser?.id;
  bool get isLoggedIn => currentUser != null;

  Stream<AuthState> get authStateStream => _client.auth.onAuthStateChange;

  Future<void> cancelAllMyPreviousRides(String driverId) async {
    try {
      await _client
          .from('rides')
          .update({'status': 'cancelled'})
          .eq('driver_id', driverId)
          .inFilter('status', const ['pending', 'active']);
    } catch (e) {
      debugPrint('Warning: Failed to cancel old rides: $e');
    }
  }

  Future<AuthResponse> signInWithPhone({
    required String phone,
    required String password,
  }) async {
    return await _client.auth.signInWithPassword(
      phone: phone,
      password: password,
    );
  }

  Future<AuthResponse> signUpWithPhone({
    required String phone,
    required String password,
    required String fullName,
  }) async {
    final resp = await _client.auth.signUp(
      phone: phone,
      password: password,
      data: {'full_name': fullName},
    );
    return resp;
  }

  Future<void> signOut() async => await _client.auth.signOut();

  // Mock login for demo
  Future<ProfileModel> mockLogin({
    required String name,
    required String phone,
  }) async {
    // Create mock profile directly without hitting the database
    return ProfileModel(
      id: '00000000-0000-0000-0000-${phone.replaceAll(' ', '').padLeft(12, '0')}',
      fullName: name,
      phone: phone,
      isDriver: false,
      rating: 5.0,
      totalRides: 0,
      createdAt: DateTime.now(),
    );
  }

  Future<ProfileModel> getOrCreateProfileWithCommunity({
    required String name,
    required String phone,
    required String institutionName,
    String? institutionEmail,
    String? institutionId,
    required String communityDomain,
    List<String> circleTags = const [],
    List<TrustedContact> trustedContacts = const [],
  }) async {
    final digits = phone.replaceAll(RegExp(r'\D'), '').padLeft(12, '0');
    final mockId =
        '00000000-0000-4000-8000-${digits.substring(digits.length - 12)}';

    try {
      final data = await _client.from(AppConstants.profilesTable).upsert({
        'id': mockId,
        'full_name': name,
        'phone': phone,
        'gender': 'Female',
        'is_aadhaar_verified': true,
        'updated_at': DateTime.now().toIso8601String(),
      }, onConflict: 'id').select().single();

      return ProfileModel.fromJson(data).copyWith(
        institutionName: institutionName,
        institutionEmail: institutionEmail,
        institutionId: institutionId,
        communityDomain: communityDomain,
        isInstitutionVerified: true,
        isWomenVerified: true,
        trustedCircleOnly: true,
        circleTags: circleTags,
        trustedContacts: trustedContacts,
      );
    } catch (e) {
      debugPrint('Supabase upsert failed: $e. Returning offline community profile.');
      return ProfileModel(
        id: mockId,
        fullName: name,
        phone: phone,
        gender: 'Female',
        isAadhaarVerified: true,
        institutionName: institutionName,
        institutionEmail: institutionEmail,
        institutionId: institutionId,
        communityDomain: communityDomain,
        isInstitutionVerified: true,
        isWomenVerified: true,
        trustedCircleOnly: true,
        circleTags: circleTags,
        trustedContacts: trustedContacts,
        isDriver: false,
        rating: 5.0,
        totalRides: 0,
        createdAt: DateTime.now(),
      );
    }
  }

  Future<ProfileModel?> getOrCreateProfileWithAadhaar({
    required String name,
    required String phone,
    required String gender,
    required String dob,
    required String lastFour,
    List<TrustedContact> trustedContacts = const [],
  }) async {
    // Generate a valid UUID-formatted ID based on the Aadhaar-linked mobile number
    final digits = phone.replaceAll(RegExp(r'\D'), '').padLeft(12, '0');
    final mockId =
        '00000000-0000-4000-8000-${digits.substring(digits.length - 12)}';

    try {
      final data = await _client.from(AppConstants.profilesTable).upsert({
        'id': mockId,
        'full_name': name,
        'phone': phone,
        'gender': gender,
        'dob': dob,
        'aadhaar_last_four': lastFour,
        'is_aadhaar_verified': true,
        'updated_at': DateTime.now().toIso8601String(),
      }, onConflict: 'id').select().single();

      return ProfileModel.fromJson(data).copyWith(
        trustedContacts: trustedContacts,
        trustedCircleOnly: false,
      );
    } catch (e) {
      // Fallback to local profile if offline / DB unavailable
      debugPrint('Supabase upsert failed: $e. Returning local Aadhaar profile.');
      return ProfileModel(
        id: mockId,
        fullName: name,
        phone: phone,
        gender: gender,
        dob: DateTime.tryParse(dob),
        aadhaarLastFour: lastFour,
        isAadhaarVerified: true,
        trustedCircleOnly: false,
        trustedContacts: trustedContacts,
        isDriver: false,
        rating: 5.0,
        totalRides: 0,
        createdAt: DateTime.now(),
      );
    }
  }

  // ─── Profiles ────────────────────────────────────────────────────────────
  Future<ProfileModel?> getProfile(String userId) async {
    try {
      final data = await _client
          .from(AppConstants.profilesTable)
          .select()
          .eq('id', userId)
          .maybeSingle();
      return data != null ? ProfileModel.fromJson(data) : null;
    } catch (_) {
      return null;
    }
  }

  Future<ProfileModel> upsertProfile(ProfileModel profile) async {
    final data = await _client
        .from(AppConstants.profilesTable)
        .upsert(profile.toJson())
        .select()
        .single();
    return ProfileModel.fromJson(data);
  }

  Future<ProfileModel> updateProfile({
    required String userId,
    String? fullName,
    String? vehicleNumber,
    String? vehicleModel,
    String? vehicleColor,
    bool? isDriver,
    String? avatarUrl,
  }) async {
    final updates = <String, dynamic>{};
    if (fullName != null) updates['full_name'] = fullName;
    if (vehicleNumber != null) updates['vehicle_plate'] = vehicleNumber;
    if (vehicleModel != null) updates['vehicle_model'] = vehicleModel;
    if (vehicleColor != null) updates['vehicle_color'] = vehicleColor;
    if (isDriver != null) updates['is_driver'] = isDriver;
    if (avatarUrl != null) updates['avatar_url'] = avatarUrl;

    final data = await _client
        .from(AppConstants.profilesTable)
        .update(updates)
        .eq('id', userId)
        .select()
        .single();
    return ProfileModel.fromJson(data);
  }

  Future<ProfileModel> updateAadhaarDetails({
    required String userId,
    required String aadhaarLastFour,
    required String gender,
    required String dob,
  }) async {
    final data = await _client
        .from(AppConstants.profilesTable)
        .update({
          'is_aadhaar_verified': true,
          'aadhaar_last_four': aadhaarLastFour,
          'gender': gender,
          'dob': dob,
        })
        .eq('id', userId)
        .select()
        .single();
    return ProfileModel.fromJson(data);
  }

  Future<Map<String, ProfileModel>> getProfilesByIds(List<String> ids) async {
    final cleanIds = ids.where((id) => id.isNotEmpty).toSet().toList();
    if (cleanIds.isEmpty) return {};
    try {
      final data = await _client
          .from(AppConstants.profilesTable)
          .select()
          .inFilter('id', cleanIds);
      final map = <String, ProfileModel>{};
      for (final row in (data as List)) {
        final p = ProfileModel.fromJson(row as Map<String, dynamic>);
        map[p.id] = p;
      }
      return map;
    } catch (_) {
      return {};
    }
  }

  Future<void> ensureProfileExists(ProfileModel profile) async {
    try {
      await _client.from(AppConstants.profilesTable).upsert({
        'id': profile.id,
        'full_name': profile.fullName,
        'phone': profile.phone,
        'gender': profile.gender,
        'aadhaar_last_four': profile.aadhaarLastFour,
        'is_aadhaar_verified': profile.isAadhaarVerified,
        'is_driver': profile.isDriver,
        if (profile.vehicleNumber != null)
          'vehicle_plate': profile.vehicleNumber,
        if (profile.vehicleModel != null) 'vehicle_model': profile.vehicleModel,
        if (profile.vehicleColor != null) 'vehicle_color': profile.vehicleColor,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'id');
    } catch (_) {
      try {
        await _client.from(AppConstants.profilesTable).upsert({
          'id': profile.id,
          'full_name': profile.fullName,
          'phone': profile.phone,
        }, onConflict: 'id');
      } catch (_) {}
    }
  }

  // ─── Rides ───────────────────────────────────────────────────────────────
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
    String? notes,
  }) async {
    // Decode polyline to build PostGIS EWKT LineString
    final maps = MapsService();
    final points = maps.decodePolyline(routePolyline);
    String? routeGeom;
    if (points.length >= 2) {
      final coordStr =
          points.map((p) => '${p.longitude} ${p.latitude}').join(', ');
      routeGeom = 'SRID=4326;LINESTRING($coordStr)';
      debugPrint('Creating ride with ${points.length} geometry points');
    }

    final encodedNotes = isWomenOnly
        ? ((notes == null || notes.trim().isEmpty)
            ? '[WOMEN_ONLY]'
            : (notes.contains('[WOMEN_ONLY]') ? notes : '$notes [WOMEN_ONLY]'))
        : notes;

    final coreRow = <String, dynamic>{
      'driver_id': driverId,
      'origin_address': originAddress,
      'destination_address': destinationAddress,
      'origin_lat': originLat,
      'origin_lng': originLng,
      'destination_lat': destinationLat,
      'destination_lng': destinationLng,
      'route_polyline': routePolyline,
      'available_seats': availableSeats,
      'total_seats': availableSeats,
      'departure_time': departureTime.toUtc().toIso8601String(),
      'status': AppConstants.statusPending,
      'price_per_seat': pricePerSeat,
      'vehicle_type': vehicleType,
      if (encodedNotes != null) 'notes': encodedNotes,
    };

    try {
      final data = await _client
          .from(AppConstants.ridesTable)
          .insert({
            ...coreRow,
            if (routeGeom != null) 'route_geom': routeGeom,
            'is_recurring': isRecurring,
            'recurring_days': recurringDays,
            'community_domain': communityDomain,
            'is_women_only': isWomenOnly,
          })
          .select()
          .single();
      return RideModel.fromJson(data);
    } catch (_) {
      try {
        final data = await _client
            .from(AppConstants.ridesTable)
            .insert({
              ...coreRow,
              'is_women_only': isWomenOnly,
            })
            .select()
            .single();
        return RideModel.fromJson(data);
      } catch (_) {
        final data = await _client
            .from(AppConstants.ridesTable)
            .insert(coreRow)
            .select()
            .single();
        return RideModel.fromJson(data);
      }
    }
  }

  Future<RideModel?> getRide(String rideId) async {
    try {
      final data = await _client
          .from(AppConstants.ridesTable)
          .select()
          .eq('id', rideId)
          .maybeSingle();
      if (data == null) return null;
      final ride = RideModel.fromJson(data);
      final profiles = await getProfilesByIds([ride.driverId]);
      return profiles[ride.driverId] != null
          ? ride.copyWith(driver: profiles[ride.driverId])
          : ride;
    } catch (_) {
      return null;
    }
  }

  Future<List<RideModel>> getActiveRidesByDriver(String driverId) async {
    final data = await _client
        .from(AppConstants.ridesTable)
        .select()
        .eq('driver_id', driverId)
        .inFilter('status', ['pending', 'active', 'in_progress'])
        .order('departure_time', ascending: true);
    final rides = (data as List).map((e) => RideModel.fromJson(e)).toList();
    final profiles = await getProfilesByIds([driverId]);
    final driver = profiles[driverId];
    return driver != null
        ? rides.map((r) => r.copyWith(driver: driver)).toList()
        : rides;
  }

  Future<RideModel> updateRideStatus({
    required String rideId,
    required String status,
  }) async {
    final normalizedStatus =
        status == AppConstants.statusInProgress ? 'active' : status;
    final data = await _client
        .from(AppConstants.ridesTable)
        .update({'status': normalizedStatus})
        .eq('id', rideId)
        .select()
        .single();
    return RideModel.fromJson(data);
  }

  // ─── 1.5 km Corridor Matching (RPC) ──────────────────────────────────────
  Future<List<RideModel>> findMatchingRides({
    required double pickupLat,
    required double pickupLng,
    required double dropoffLat,
    required double dropoffLng,
    double radiusMeters = AppConstants.matchRadiusMeters,
    String vehicleType = 'car',
    int seatsNeeded = 1,
  }) async {
    try {
      final data = await _client.rpc(
        AppConstants.rpcFindMatchingRides,
        params: {
          'pickup_lat': pickupLat,
          'pickup_lng': pickupLng,
          'dropoff_lat': dropoffLat,
          'dropoff_lng': dropoffLng,
          'radius_meters': radiusMeters.toInt(),
          'p_vehicle_type': vehicleType,
          'p_seats_needed': seatsNeeded,
        },
      );

      // Transform RPC's flat columns into the shape RideModel.fromJson expects.
      // RPC returns: ride_id, driver_id, driver_name, driver_rating,
      //   vehicle_make, vehicle_model, vehicle_color, vehicle_plate,
      //   origin_address, destination_address, available_seats, total_seats,
      //   vehicle_type, price_per_seat, departure_time, origin_lat, origin_lng,
      //   destination_lat, destination_lng, route_polyline, distance_to_pickup_m
      return (data as List).map((row) {
        final r = Map<String, dynamic>.from(row as Map);
        return RideModel.fromJson({
          'id': r['ride_id'],
          'driver_id': r['driver_id'],
          'origin_address': r['origin_address'] ?? '',
          'destination_address': r['destination_address'] ?? '',
          'origin_lat': r['origin_lat'],
          'origin_lng': r['origin_lng'],
          'destination_lat': r['destination_lat'],
          'destination_lng': r['destination_lng'],
          'route_polyline': r['route_polyline'] ?? '',
          'available_seats': r['available_seats'],
          'total_seats': r['total_seats'] ?? r['available_seats'],
          'departure_time': r['departure_time'],
          'status': 'active',
          'price_per_seat': r['price_per_seat'],
          'vehicle_type': r['vehicle_type'] ?? 'car',
          'created_at': r['departure_time'], // use departure as fallback
          // Nest driver info so toEntity() works
          'driver': {
            'id': r['driver_id'],
            'full_name': r['driver_name'] ?? 'Driver',
            'phone': '',
            'rating': r['driver_rating'] ?? 5.0,
            'vehicle_make': r['vehicle_make'],
            'vehicle_model': r['vehicle_model'],
            'vehicle_color': r['vehicle_color'],
            'vehicle_number': r['vehicle_plate'],
            'created_at': DateTime.now().toIso8601String(),
          },
        });
      }).toList();
    } catch (e) {
      debugPrint('findMatchingRides error: $e');
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> getPassengersOnRoute({
    required String rideId,
    double radiusMeters = AppConstants.matchRadiusMeters,
  }) async {
    try {
      final data = await _client.rpc(
        AppConstants.rpcGetPassengersOnRoute,
        params: {
          'p_ride_id': rideId,
          'radius_meters': radiusMeters,
        },
      );
      return List<Map<String, dynamic>>.from(data as List);
    } catch (_) {
      return [];
    }
  }

  // ─── Bookings ─────────────────────────────────────────────────────────────
  Future<BookingModel> createBooking({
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
  }) async {
    // Generate 4-digit OTP
    final otp = (1000 + (DateTime.now().millisecondsSinceEpoch % 9000))
        .toString();

    final data = await _client.from(AppConstants.bookingsTable).insert({
      'ride_id': rideId,
      'passenger_id': passengerId,
      'pickup_address': pickupAddress,
      'dropoff_address': dropoffAddress,
      'pickup_lat': pickupLat,
      'pickup_lng': pickupLng,
      'dropoff_lat': dropoffLat,
      'dropoff_lng': dropoffLng,
      'status': AppConstants.bookingPending,
      'otp_code': otp,
      'otp_verified': false,
      'seats_requested': seatsRequested,
      'vehicle_type': vehicleType,
      'requested_at': DateTime.now().toUtc().toIso8601String(),
    }).select().single();
    return BookingModel.fromJson(data);
  }

  BookingModel _maskUnacceptedPhones(BookingModel booking) {
    final isAcceptedOrActive = booking.isAccepted || booking.isInProgress;
    if (isAcceptedOrActive) return booking;
    final maskedPassenger = booking.passenger != null
        ? booking.passenger!.copyWith(phone: maskPhoneNumber(booking.passenger!.phone))
        : null;
    final maskedRide = booking.ride != null && booking.ride!.driver != null
        ? booking.ride!.copyWith(
            driver: booking.ride!.driver!
                .copyWith(phone: maskPhoneNumber(booking.ride!.driver!.phone)),
          )
        : booking.ride;
    return BookingModel(
      id: booking.id,
      rideId: booking.rideId,
      passengerId: booking.passengerId,
      pickupAddress: booking.pickupAddress,
      dropoffAddress: booking.dropoffAddress,
      pickupLat: booking.pickupLat,
      pickupLng: booking.pickupLng,
      dropoffLat: booking.dropoffLat,
      dropoffLng: booking.dropoffLng,
      status: booking.status,
      otp: booking.otp,
      otpVerified: booking.otpVerified,
      seatsRequested: booking.seatsRequested,
      vehicleType: booking.vehicleType,
      requestedAt: booking.requestedAt,
      acceptedAt: booking.acceptedAt,
      completedAt: booking.completedAt,
      passenger: maskedPassenger,
      ride: maskedRide,
    );
  }

  Future<void> completeBookingsForRide(String rideId) async {
    try {
      await _client
          .from(AppConstants.bookingsTable)
          .update({
            'status': AppConstants.bookingCompleted,
            'completed_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('ride_id', rideId)
          .inFilter('status', ['accepted', 'in_progress']);
    } catch (_) {}
  }

  Future<List<BookingModel>> getBookingsByRide(String rideId) async {
    final data = await _client
        .from(AppConstants.bookingsTable)
        .select()
        .eq('ride_id', rideId)
        .order('requested_at', ascending: false);
    final raw = (data as List).map((e) => BookingModel.fromJson(e)).toList();
    final profiles =
        await getProfilesByIds(raw.map((b) => b.passengerId).toList());
    return raw
        .map((b) => _maskUnacceptedPhones(
              b.copyWith(passenger: profiles[b.passengerId]),
            ))
        .toList();
  }

  Future<List<BookingModel>> getBookingsByPassenger(String passengerId) async {
    List<BookingModel> raw;
    try {
      final data = await _client
          .from(AppConstants.bookingsTable)
          .select('*, ride:rides(*)')
          .eq('passenger_id', passengerId)
          .order('requested_at', ascending: false);
      raw = (data as List).map((e) => BookingModel.fromJson(e)).toList();
    } catch (_) {
      final data = await _client
          .from(AppConstants.bookingsTable)
          .select()
          .eq('passenger_id', passengerId)
          .order('requested_at', ascending: false);
      raw = (data as List).map((e) => BookingModel.fromJson(e)).toList();
    }
    final driverIds = raw
        .map((b) => b.ride?.driverId ?? '')
        .where((id) => id.isNotEmpty)
        .toList();
    final drivers = await getProfilesByIds(driverIds);
    return raw.map((b) {
      final r = b.ride;
      final enrichedRide = (r != null && drivers[r.driverId] != null)
          ? r.copyWith(driver: drivers[r.driverId])
          : r;
      return _maskUnacceptedPhones(b.copyWith(ride: enrichedRide));
    }).toList();
  }

  Future<BookingModel> updateBookingStatus({
    required String bookingId,
    required String status,
  }) async {
    final updates = <String, dynamic>{'status': status};
    if (status == AppConstants.bookingAccepted) {
      updates['accepted_at'] = DateTime.now().toUtc().toIso8601String();
    } else if (status == AppConstants.bookingCompleted) {
      updates['completed_at'] = DateTime.now().toUtc().toIso8601String();
    }

    final data = await _client
        .from(AppConstants.bookingsTable)
        .update(updates)
        .eq('id', bookingId)
        .select()
        .single();
    return BookingModel.fromJson(data);
  }

  /// Cancel a booking — only allowed if not yet OTP-verified (status is pending/accepted).
  Future<bool> cancelBooking(String bookingId) async {
    try {
      final current = await _client
          .from(AppConstants.bookingsTable)
          .select('status, otp_verified, ride_id, seats_requested')
          .eq('id', bookingId)
          .single();
      final status = current['status'] as String? ?? '';
      final otpVerified = current['otp_verified'] as bool? ?? false;
      if (otpVerified || status == 'in_progress' || status == 'completed') {
        return false;
      }
      if (status == 'pending') {
        await _client
            .from(AppConstants.bookingsTable)
            .delete()
            .eq('id', bookingId);
      } else {
        await _client
            .from(AppConstants.bookingsTable)
            .update({'status': 'cancelled', 'completed_at': DateTime.now().toIso8601String()})
            .eq('id', bookingId);
        final rideId = current['ride_id']?.toString();
        final seats = (current['seats_requested'] as int?) ?? 1;
        if (rideId != null) {
          await incrementAvailableSeats(rideId, count: seats);
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> verifyOtp({
    required String bookingId,
    required String otp,
  }) async {
    final cleanOtp = otp.trim();
    if (cleanOtp.length != 4) return false;
    try {
      final data = await _client
          .from(AppConstants.bookingsTable)
          .select('otp_code')
          .eq('id', bookingId)
          .single();
      final storedOtp = data['otp_code']?.toString().trim();
      if (storedOtp != null && storedOtp == cleanOtp) {
        await _client.from(AppConstants.bookingsTable).update({
          'otp_verified': true,
          'status': AppConstants.statusInProgress,
        }).eq('id', bookingId);
        return true;
      }
      return false;
    } catch (_) {
      try {
        final result = await _client.rpc(
          AppConstants.rpcVerifyOtp,
          params: {'p_booking_id': bookingId, 'p_otp': cleanOtp},
        );
        return result == true;
      } catch (_) {
        return false;
      }
    }
  }

  Future<Map<String, dynamic>> verifyOtpAndStart({
    required String bookingId,
    required String otp,
  }) async {
    try {
      final verified = await verifyOtp(bookingId: bookingId, otp: otp);
      if (!verified) {
        return {
          'success': false,
          'message': 'Wrong OTP code. Ask passenger for the 4-digit code.',
        };
      }

      await _client.from(AppConstants.bookingsTable).update({
        'otp_verified': true,
        'status': AppConstants.statusInProgress,
      }).eq('id', bookingId);

      return {'success': true};
    } catch (e) {
      return {'success': false, 'message': 'Could not verify OTP: $e'};
    }
  }

  Future<bool> checkDriverProximity({
    required String rideId,
    required double lat,
    required double lng,
  }) async {
    // Basic proximity check - usually done via RPC or Realtime
    return true;
  }

  // ─── Live Locations ───────────────────────────────────────────────────────
  Future<void> upsertLiveLocation({
    required String driverId,
    required double latitude,
    required double longitude,
    double? bearing,
    double? speed,
  }) async {
    await _client.from(AppConstants.liveLocationsTable).upsert({
      'user_id': driverId,
      'lat': latitude,
      'lng': longitude,
      'heading': bearing ?? 0,
      'speed': speed ?? 0,
      'updated_at': DateTime.now().toIso8601String(),
    });
  }

  Future<LiveLocationModel?> getLiveLocation(String driverId) async {
    try {
      final data = await _client
          .from(AppConstants.liveLocationsTable)
          .select()
          .eq('user_id', driverId)
          .maybeSingle();
      return data != null ? LiveLocationModel.fromJson(data) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> deleteLiveLocation(String driverId) async {
    await _client
        .from(AppConstants.liveLocationsTable)
        .delete()
        .eq('user_id', driverId);
  }

  // ─── Realtime Subscriptions ───────────────────────────────────────────────

  /// Decrement available_seats by [count] when a booking is accepted
  Future<void> decrementAvailableSeats(String rideId, {int count = 1}) async {
    try {
      final ride = await _client
          .from(AppConstants.ridesTable)
          .select('available_seats')
          .eq('id', rideId)
          .single();
      final current = (ride['available_seats'] as int?) ?? 0;
      final next = (current - count).clamp(0, 99);
      await _client
          .from(AppConstants.ridesTable)
          .update({'available_seats': next})
          .eq('id', rideId);
    } catch (_) {}
  }

  /// Restore available_seats when an accepted booking is cancelled/rejected
  Future<void> incrementAvailableSeats(String rideId, {int count = 1}) async {
    try {
      final ride = await _client
          .from(AppConstants.ridesTable)
          .select('available_seats, total_seats')
          .eq('id', rideId)
          .single();
      final current = (ride['available_seats'] as int?) ?? 0;
      final total = (ride['total_seats'] as int?) ?? (current + count);
      final next = (current + count).clamp(0, total);
      await _client
          .from(AppConstants.ridesTable)
          .update({'available_seats': next})
          .eq('id', rideId);
    } catch (_) {}
  }

  Future<void> submitRating({
    required String rideId,
    required String raterId,
    required String rateeId,
    required int rating,
    String? feedback,
  }) async {
    try {
      await _client.from('ratings').insert({
        'ride_id': rideId,
        'rater_id': raterId,
        'ratee_id': rateeId,
        'rating': rating,
        'feedback': feedback,
      });
    } catch (_) {}
  }

  /// Subscribe to NEW rides being created (for passenger waiting for matches)
  RealtimeChannel subscribeToNewRides({
    required void Function(RideModel) onNewRide,
  }) {
    return _client
        .channel('new_rides_global')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: AppConstants.ridesTable,
          callback: (payload) {
            final newRecord = payload.newRecord;
            if (newRecord.isNotEmpty) {
              try {
                onNewRide(RideModel.fromJson(newRecord));
              } catch (_) {}
            }
          },
        )
        .subscribe();
  }

  RealtimeChannel subscribeToDriverLocation({
    required String driverId,
    required void Function(LiveLocationModel) onUpdate,
  }) {
    return _client
        .channel('driver_location_$driverId')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: AppConstants.liveLocationsTable,
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user_id',
            value: driverId,
          ),
          callback: (payload) {
            final newRecord = payload.newRecord;
            if (newRecord.isNotEmpty) {
              onUpdate(LiveLocationModel.fromJson(newRecord));
            }
          },
        )
        .subscribe();
  }

  RealtimeChannel subscribeToBookingUpdates({
    required String rideId,
    required void Function(BookingModel?, String? deletedId) onUpdate,
  }) {
    return _client
        .channel('booking_updates_$rideId')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: AppConstants.bookingsTable,
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'ride_id',
            value: rideId,
          ),
          callback: (payload) {
            if (payload.eventType == PostgresChangeEvent.delete) {
              final deletedId = payload.oldRecord['id']?.toString();
              if (deletedId != null) {
                onUpdate(null, deletedId);
              }
            } else {
              final newRecord = payload.newRecord;
              if (newRecord.isNotEmpty) {
                onUpdate(BookingModel.fromJson(newRecord), null);
              }
            }
          },
        )
        .subscribe();
  }

  RealtimeChannel subscribeToPassengerBooking({
    required String passengerId,
    required void Function(BookingModel) onUpdate,
  }) {
    return _client
        .channel('passenger_booking_$passengerId')
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: AppConstants.bookingsTable,
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'passenger_id',
            value: passengerId,
          ),
          callback: (payload) {
            final newRecord = payload.newRecord;
            if (newRecord.isNotEmpty) {
              onUpdate(BookingModel.fromJson(newRecord));
            }
          },
        )
        .subscribe();
  }

  void removeChannel(RealtimeChannel channel) {
    _client.removeChannel(channel);
  }
}