import 'package:flutter_dotenv/flutter_dotenv.dart';

class AppConstants {
  // Supabase
  static String get supabaseUrl {
    try {
      if (!dotenv.isInitialized) return '';
      return dotenv.get('SUPABASE_URL', fallback: '').trim();
    } catch (_) {
      return '';
    }
  }

  static String get supabaseAnonKey {
    try {
      if (!dotenv.isInitialized) return '';
      return dotenv.get('SUPABASE_ANON_KEY', fallback: '').trim();
    } catch (_) {
      return '';
    }
  }

  // Optional Google Maps Platform key (Places New, Geocoding, Routes v2)
  static String get googleMapsApiKey {
    try {
      if (!dotenv.isInitialized) return '';
      return dotenv.get('GOOGLE_MAPS_API_KEY', fallback: '').trim();
    } catch (_) {
      return '';
    }
  }

  static bool get hasGoogleMapsKey => googleMapsApiKey.isNotEmpty;

  // App
  static const String appName = 'SathChalo';
  static const double matchRadiusMeters = 1500.0; // 1.5 km corridor along every route point
  static const int matchTimeWindowMinutes = 15; // +/- 15 minutes
  static const int otpLength = 4;
  static const int locationHeartbeatSeconds = 3;

  // Map defaults (Jaipur)
  static const double defaultLat = 26.9124;
  static const double defaultLng = 75.7873;
  static const double defaultZoom = 14.0;

  // Supabase table names
  static const String profilesTable = 'profiles';
  static const String ridesTable = 'rides';
  static const String bookingsTable = 'bookings';
  static const String liveLocationsTable = 'live_locations';

  // Supabase RPC functions
  static const String rpcFindMatchingRides = 'find_matching_rides';
  static const String rpcVerifyOtp = 'verify_booking_otp';
  static const String rpcGetPassengersOnRoute = 'get_passengers_on_route';

  // Ride status
  static const String statusPending = 'pending';
  static const String statusAccepted = 'accepted';
  static const String statusInProgress = 'in_progress';
  static const String statusCompleted = 'completed';
  static const String statusCancelled = 'cancelled';

  // Booking status
  static const String bookingPending = 'pending';
  static const String bookingAccepted = 'accepted';
  static const String bookingRejected = 'rejected';
  static const String bookingCompleted = 'completed';

  // Free OpenStreetMap / Photon / Nominatim / OSRM endpoints (no API key required)
  static const String packageName = 'com.sathchalo.sathchalo';
  static const String osmTileUrl =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const String photonBaseUrl = 'https://photon.komoot.io/api';
  static const String photonReverseUrl = 'https://photon.komoot.io/reverse';
  static const String nominatimSearchUrl =
      'https://nominatim.openstreetmap.org/search';
  static const String nominatimReverseUrl =
      'https://nominatim.openstreetmap.org/reverse';
  static const String osrmBaseUrl =
      'https://router.project-osrm.org/route/v1/driving';

  // Error messages
  static const String errorLocationPermission =
      'Location permission is required to use SathChalo.';
  static const String errorNoInternet =
      'No internet connection. Please check your network.';
  static const String errorGeneric =
      'Something went wrong. Please try again.';
}