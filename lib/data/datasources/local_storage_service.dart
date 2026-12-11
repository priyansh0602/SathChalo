import 'dart:convert';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/map_models.dart';
import '../models/profile_model.dart';

/// Persists user session, community verification, trusted contacts,
/// offline/demo rides & bookings, and preferences locally via SharedPreferences.
class LocalStorageService {
  static const String _profileKey = 'sathchalo_profile_v1';
  static const String _contactsKey = 'sathchalo_trusted_contacts_v1';
  static const String _languageKey = 'sathchalo_language_v1';
  static const String _ridesKey = 'sathchalo_local_rides_v1';
  static const String _bookingsKey = 'sathchalo_local_bookings_v1';
  static const String _helpPlacesKey = 'sathchalo_help_places_cache_v1';
  static const String _historyKeyPrefix = 'sathchalo_history_v1_';

  Future<void> saveProfile(ProfileModel profile) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_profileKey, jsonEncode(profile.toLocalJson()));
    } catch (_) {}
  }

  Future<ProfileModel?> loadProfile() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_profileKey);
      if (raw == null || raw.isEmpty) return null;
      return ProfileModel.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> clearProfile() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_profileKey);
    } catch (_) {}
  }

  Future<void> saveTrustedContacts(List<TrustedContact> contacts) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(contacts.map((c) => c.toJson()).toList());
      await prefs.setString(_contactsKey, encoded);
    } catch (_) {}
  }

  Future<List<TrustedContact>> loadTrustedContacts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_contactsKey);
      if (raw == null || raw.isEmpty) return [];
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => TrustedContact.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveLanguageCode(String code) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_languageKey, code);
    } catch (_) {}
  }

  Future<String> loadLanguageCode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_languageKey) ?? 'en';
    } catch (_) {
      return 'en';
    }
  }

  // ─── Local / Demo Rides ────────────────────────────────────────────────────
  Future<List<RideModel>> loadLocalRides() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_ridesKey);
      if (raw == null || raw.isEmpty) return [];
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => RideModel.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveLocalRide(RideModel ride) async {
    try {
      final existing = await loadLocalRides();
      final updated = [
        ride,
        ...existing.where((r) => r.id != ride.id),
      ];
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _ridesKey,
        jsonEncode(updated.map((r) => r.toLocalJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> decrementLocalRideSeats(String rideId, int count) async {
    final rides = await loadLocalRides();
    final idx = rides.indexWhere((r) => r.id == rideId);
    if (idx < 0) return;
    final current = rides[idx];
    final nextSeats = (current.availableSeats - count).clamp(0, current.totalSeats);
    await saveLocalRide(current.copyWith(availableSeats: nextSeats));
  }

  Future<void> restoreLocalRideSeats(String rideId, int count) async {
    final rides = await loadLocalRides();
    final idx = rides.indexWhere((r) => r.id == rideId);
    if (idx < 0) return;
    final current = rides[idx];
    final nextSeats = (current.availableSeats + count).clamp(0, current.totalSeats);
    await saveLocalRide(current.copyWith(availableSeats: nextSeats));
  }

  // ─── Local / Demo Bookings ─────────────────────────────────────────────────
  Future<List<BookingModel>> loadLocalBookings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_bookingsKey);
      if (raw == null || raw.isEmpty) return [];
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => BookingModel.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveLocalBooking(BookingModel booking) async {
    try {
      final existing = await loadLocalBookings();
      final updated = [
        booking,
        ...existing.where((b) => b.id != booking.id),
      ];
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _bookingsKey,
        jsonEncode(updated.map((b) => b.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> saveCachedHelpPlaces(List<Map<String, dynamic>> places) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_helpPlacesKey, jsonEncode(places));
    } catch (_) {}
  }

  Future<List<Map<String, dynamic>>> loadCachedHelpPlaces() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_helpPlacesKey);
      if (raw == null || raw.isEmpty) return [];
      final list = jsonDecode(raw) as List;
      return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      return [];
    }
  }

  // ─── Private Ride History & Impact Stats (per userId) ─────────────────────
  Future<List<Map<String, dynamic>>> loadRideHistory(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_historyKeyPrefix$userId');
      if (raw == null || raw.isEmpty) return [];
      final list = jsonDecode(raw) as List;
      return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> addRideHistoryEntry({
    required String userId,
    required String role, // 'passenger' or 'driver'
    required String originAddress,
    required String destinationAddress,
    required double distanceKm,
    required double fuelSavedInr,
    required String partnerName,
    int? ratingGiven,
    String? feedback,
    String? institutionName,
  }) async {
    try {
      final existing = await loadRideHistory(userId);
      final entry = <String, dynamic>{
        'id': 'hist_${DateTime.now().millisecondsSinceEpoch}',
        'user_id': userId,
        'role': role,
        'origin_address': originAddress,
        'destination_address': destinationAddress,
        'distance_km': distanceKm,
        'fuel_saved_inr': fuelSavedInr,
        'partner_name': partnerName,
        'rating_given': ratingGiven,
        'feedback': feedback,
        'institution_name': institutionName,
        'completed_at': DateTime.now().toIso8601String(),
      };
      final updated = [entry, ...existing];
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$_historyKeyPrefix$userId', jsonEncode(updated));
    } catch (_) {}
  }

  /// Seeded Jaipur demo rides (mix of open all-gender & Aadhaar-verified women-only rides).
  List<RideModel> seededJaipurRides({DateTime? anchorTime}) {
    final now = anchorTime ?? DateTime.now();
    final morning830 = DateTime(now.year, now.month, now.day, 8, 30);

    final vaishaliToMnit = [
      const LatLng(26.9124, 75.7438), // Vaishali Nagar
      const LatLng(26.9022, 75.7749), // Sodala
      const LatLng(26.8898, 75.7920), // Tonk Phatak
      const LatLng(26.8639, 75.8108), // MNIT Jaipur
    ];
    final malviyaToSitapura = [
      const LatLng(26.8549, 75.8243), // Malviya Nagar
      const LatLng(26.8371, 75.8054), // Durgapura
      const LatLng(26.8092, 75.8090), // Sanganer / Pratap Nagar
      const LatLng(26.7815, 75.8286), // Sitapura IT Park
    ];
    final mansarovarToJecrc = [
      const LatLng(26.8758, 75.7528), // Mansarovar
      const LatLng(26.8390, 75.7755), // Gopalpura Bypass
      const LatLng(26.7985, 75.8235), // Sitapura / JECRC
      const LatLng(26.7758, 75.8772), // JECRC University
    ];
    final sitapuraToAirport = [
      const LatLng(26.7758, 75.8772), // JECRC / Mahal Rd
      const LatLng(26.7815, 75.8286), // Sitapura
      const LatLng(26.8242, 75.8122), // Jaipur Airport / Tonk Rd
      const LatLng(26.8549, 75.8049), // WTP / Malviya Nagar
    ];

    return [
      RideModel(
        id: 'demo_ride_mnit_1',
        driverId: 'demo_driver_1',
        originAddress: 'Vaishali Nagar, Jaipur',
        destinationAddress: 'MNIT Jaipur, JLN Marg',
        originLat: vaishaliToMnit.first.latitude,
        originLng: vaishaliToMnit.first.longitude,
        destinationLat: vaishaliToMnit.last.latitude,
        destinationLng: vaishaliToMnit.last.longitude,
        routePolyline: RouteOption.encodePolyline(vaishaliToMnit),
        availableSeats: 3,
        totalSeats: 3,
        departureTime: now.add(const Duration(minutes: 5)),
        status: 'pending',
        pricePerSeat: 25,
        vehicleType: 'car',
        isRecurring: true,
        recurringDays: const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri'],
        isWomenOnly: true,
        driver: ProfileModel(
          id: 'demo_driver_1',
          fullName: 'Ananya Verma',
          phone: '••••••0102',
          vehicleNumber: 'RJ 14 CW 4821',
          vehicleModel: 'Maruti Swift',
          vehicleColor: 'White',
          isDriver: true,
          rating: 4.9,
          totalRides: 42,
          gender: 'Female',
          isAadhaarVerified: true,
          isWomenVerified: true,
          createdAt: now,
        ),
        createdAt: now,
      ),
      RideModel(
        id: 'demo_ride_sitapura_2',
        driverId: 'demo_driver_2',
        originAddress: 'Malviya Nagar, Jaipur',
        destinationAddress: 'Sitapura IT Park, Jaipur',
        originLat: malviyaToSitapura.first.latitude,
        originLng: malviyaToSitapura.first.longitude,
        destinationLat: malviyaToSitapura.last.latitude,
        destinationLng: malviyaToSitapura.last.longitude,
        routePolyline: RouteOption.encodePolyline(malviyaToSitapura),
        availableSeats: 2,
        totalSeats: 3,
        departureTime: morning830,
        status: 'pending',
        pricePerSeat: 30,
        vehicleType: 'car',
        isRecurring: true,
        recurringDays: const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri'],
        isWomenOnly: false,
        driver: ProfileModel(
          id: 'demo_driver_2',
          fullName: 'Vikram Choudhary',
          phone: '••••••0204',
          vehicleNumber: 'RJ 14 TE 7730',
          vehicleModel: 'Hyundai i20',
          vehicleColor: 'Silver',
          isDriver: true,
          rating: 4.8,
          totalRides: 28,
          gender: 'Male',
          isAadhaarVerified: true,
          isWomenVerified: false,
          createdAt: now,
        ),
        createdAt: now,
      ),
      RideModel(
        id: 'demo_ride_jecrc_3',
        driverId: 'demo_driver_3',
        originAddress: 'Mansarovar Metro, Jaipur',
        destinationAddress: 'JECRC University, Mahal Rd',
        originLat: mansarovarToJecrc.first.latitude,
        originLng: mansarovarToJecrc.first.longitude,
        destinationLat: mansarovarToJecrc.last.latitude,
        destinationLng: mansarovarToJecrc.last.longitude,
        routePolyline: RouteOption.encodePolyline(mansarovarToJecrc),
        availableSeats: 1,
        totalSeats: 1,
        departureTime: now.add(const Duration(minutes: 10)),
        status: 'pending',
        pricePerSeat: 20,
        vehicleType: 'bike',
        isRecurring: true,
        recurringDays: const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri'],
        isWomenOnly: true,
        driver: ProfileModel(
          id: 'demo_driver_3',
          fullName: 'Kavya Agarwal',
          phone: '••••••0309',
          vehicleNumber: 'RJ 14 SC 2190',
          vehicleModel: 'Honda Activa 6G',
          vehicleColor: 'Pearl White',
          isDriver: true,
          rating: 5.0,
          totalRides: 19,
          gender: 'Female',
          isAadhaarVerified: true,
          isWomenVerified: true,
          createdAt: now,
        ),
        createdAt: now,
      ),
      RideModel(
        id: 'demo_ride_mahal_4',
        driverId: 'demo_driver_4',
        originAddress: 'Mahal Road, Sitapura',
        destinationAddress: 'World Trade Park, Malviya Nagar',
        originLat: sitapuraToAirport.first.latitude,
        originLng: sitapuraToAirport.first.longitude,
        destinationLat: sitapuraToAirport.last.latitude,
        destinationLng: sitapuraToAirport.last.longitude,
        routePolyline: RouteOption.encodePolyline(sitapuraToAirport),
        availableSeats: 3,
        totalSeats: 3,
        departureTime: now.add(const Duration(minutes: 8)),
        status: 'pending',
        pricePerSeat: 25,
        vehicleType: 'car',
        isWomenOnly: false,
        driver: ProfileModel(
          id: 'demo_driver_4',
          fullName: 'Aarav Mehta',
          phone: '••••••0411',
          vehicleNumber: 'RJ 14 KX 5512',
          vehicleModel: 'Maruti Baleno',
          vehicleColor: 'Blue',
          isDriver: true,
          rating: 4.9,
          totalRides: 35,
          gender: 'Male',
          isAadhaarVerified: true,
          isWomenVerified: false,
          createdAt: now,
        ),
        createdAt: now,
      ),
      RideModel(
        id: 'demo_ride_mahal_women_5',
        driverId: 'demo_driver_5',
        originAddress: 'Mahal Road, Sitapura',
        destinationAddress: 'World Trade Park, Malviya Nagar',
        originLat: sitapuraToAirport.first.latitude,
        originLng: sitapuraToAirport.first.longitude,
        destinationLat: sitapuraToAirport.last.latitude,
        destinationLng: sitapuraToAirport.last.longitude,
        routePolyline: RouteOption.encodePolyline(sitapuraToAirport),
        availableSeats: 2,
        totalSeats: 3,
        departureTime: now.add(const Duration(minutes: 10)),
        status: 'pending',
        pricePerSeat: 25,
        vehicleType: 'car',
        isWomenOnly: true,
        driver: ProfileModel(
          id: 'demo_driver_5',
          fullName: 'Neha Rathore',
          phone: '••••••0522',
          vehicleNumber: 'RJ 14 WN 3390',
          vehicleModel: 'Tata Tiago',
          vehicleColor: 'Red',
          isDriver: true,
          rating: 4.9,
          totalRides: 31,
          gender: 'Female',
          isAadhaarVerified: true,
          isWomenVerified: true,
          createdAt: now,
        ),
        createdAt: now,
      ),
    ];
  }
}
