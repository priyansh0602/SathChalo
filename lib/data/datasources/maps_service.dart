import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import '../../core/constants/app_constants.dart';
import '../models/map_models.dart';

class MapsService {
  static final MapsService _instance = MapsService._internal();
  factory MapsService() => _instance;
  MapsService._internal();

  static const Map<String, String> _osmHeaders = {
    'User-Agent': 'SathChaloApp/1.0 (hackathon-carpool)',
    'Accept': 'application/json',
  };

  /// Round coordinates to 3 decimals (~110m) before sending to third-party APIs.
  double _round3(double value) => double.parse(value.toStringAsFixed(3));

  // ─── Location Permission & Current Position ──────────────────────────────
  Future<bool> isLocationServiceEnabled() async {
    try {
      return await Geolocator.isLocationServiceEnabled();
    } catch (_) {
      return true;
    }
  }

  Future<LocationPermission> checkPermission() async {
    try {
      return await Geolocator.checkPermission();
    } catch (_) {
      return LocationPermission.denied;
    }
  }

  Future<bool> requestLocationPermission() async {
    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    return permission == LocationPermission.whileInUse ||
        permission == LocationPermission.always;
  }

  Future<Position?> getLastKnownPosition() async {
    try {
      final hasPermission = await requestLocationPermission();
      if (!hasPermission) return null;
      final last = await Geolocator.getLastKnownPosition();
      if (last == null) return null;
      // Ignore stale fixes older than 3 minutes or very coarse (> 150 m)
      final ageMinutes = DateTime.now().difference(last.timestamp).inMinutes;
      if (ageMinutes > 3 || last.accuracy > 150) return null;
      return last;
    } catch (_) {
      return null;
    }
  }

  Future<Position?> getCurrentPosition() async {
    try {
      final serviceEnabled = await isLocationServiceEnabled();
      if (!serviceEnabled) return null;

      final hasPermission = await requestLocationPermission();
      if (!hasPermission) return null;

      final highSettings = (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
          ? AndroidSettings(
              accuracy: LocationAccuracy.bestForNavigation,
              forceLocationManager: false,
              timeLimit: const Duration(seconds: 7),
            )
          : const LocationSettings(
              accuracy: LocationAccuracy.best,
              timeLimit: Duration(seconds: 7),
            );

      try {
        return await Geolocator.getCurrentPosition(
          locationSettings: highSettings,
        );
      } catch (_) {
        // Fallback: medium Fused accuracy or cached recent fix (common indoors)
        try {
          return await Geolocator.getCurrentPosition(
            locationSettings: (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
                ? AndroidSettings(
                    accuracy: LocationAccuracy.medium,
                    forceLocationManager: false,
                    timeLimit: const Duration(seconds: 4),
                  )
                : const LocationSettings(
                    accuracy: LocationAccuracy.medium,
                    timeLimit: Duration(seconds: 4),
                  ),
          );
        } catch (_) {
          return await Geolocator.getLastKnownPosition();
        }
      }
    } catch (_) {
      return null;
    }
  }

  Stream<Position> getLocationStream() {
    final settings = (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
        ? AndroidSettings(
            accuracy: LocationAccuracy.bestForNavigation,
            distanceFilter: 6,
            intervalDuration: const Duration(seconds: 2),
            forceLocationManager: false,
          )
        : const LocationSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 6,
          );
    return Geolocator.getPositionStream(locationSettings: settings);
  }

  static const MethodChannel _nativeGeocoderChannel =
      MethodChannel('com.sathchalo/geocoder');
  final Map<String, String> _reverseGeocodeCache = {};
  bool _googleGeocodeDisabled = false;
  bool _googlePlacesQuotaHit = false;

  static final RegExp _plusCodeTokenPattern = RegExp(
    r'\b[23456789CFGHJMPQRVWX]{4,8}\+[23456789CFGHJMPQRVWX]{2,4}\b,?\s*',
    caseSensitive: false,
  );
  static final RegExp _pinCodePattern = RegExp(r'^\d{5,6}$');

  /// Cleans Google formatted address by stripping Plus Codes, "Unnamed Road", pin codes, state, and "India".
  static String cleanGoogleAddress(String raw, {int maxParts = 3}) {
    final withoutPlusCodes = raw.replaceAll(_plusCodeTokenPattern, '');
    final parts = withoutPlusCodes
        .split(',')
        .map((e) => e.trim())
        .where((e) {
          final lower = e.toLowerCase();
          return e.isNotEmpty &&
              lower != 'india' &&
              lower != 'rajasthan' &&
              lower != 'unnamed road' &&
              lower != 'unnamed' &&
              !_pinCodePattern.hasMatch(e) &&
              !_plusCodeTokenPattern.hasMatch(e);
        })
        .toList();
    if (parts.isEmpty) return '';
    return parts.take(maxParts).join(', ');
  }

  /// Formats Google Geocoding results to match Google Maps' clean street/place label
  /// (prefers specific street/premise/POI entries and strips Plus Codes / "India").
  static String formatGoogleGeocodeResults(List<dynamic> results) {
    if (results.isEmpty) return '';
    Map<String, dynamic>? chosen;
    for (final item in results) {
      if (item is! Map<String, dynamic>) continue;
      final types =
          (item['types'] as List?)?.map((e) => e.toString()).toSet() ?? {};
      final isOnlyPlusCode =
          types.contains('plus_code') && types.length == 1;
      if (!isOnlyPlusCode) {
        chosen = item;
        break;
      }
    }
    chosen ??= results.first as Map<String, dynamic>;

    final formatted = chosen['formatted_address']?.toString() ?? '';
    return cleanGoogleAddress(formatted, maxParts: 3);
  }

  // ─── Reverse Geocoding (Native Google Play / Google Geocoding -> Places -> OSM) ──
  Future<String> reverseGeocode(double lat, double lng) async {
    final cacheKey = '${lat.toStringAsFixed(4)},${lng.toStringAsFixed(4)}';
    final cached = _reverseGeocodeCache[cacheKey];
    if (cached != null && cached.isNotEmpty) {
      return cached;
    }

    final googleKey = AppConstants.googleMapsApiKey;
    if (googleKey.isNotEmpty && !_googleGeocodeDisabled) {
      final geocode = await _googleGeocodeLabel(lat, lng, googleKey);
      if (geocode != null && geocode.isNotEmpty) {
        _reverseGeocodeCache[cacheKey] = geocode;
        return geocode;
      }
    }

    // Native Google Play Services Geocoder on Android (exact Google Maps labels, zero HTTP API quota)
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final nativeLabel = await _nativeAndroidReverseGeocode(lat, lng);
      if (nativeLabel != null && nativeLabel.isNotEmpty) {
        _reverseGeocodeCache[cacheKey] = nativeLabel;
        return nativeLabel;
      }
    }

    if (googleKey.isNotEmpty && !_googlePlacesQuotaHit) {
      final nearby = await _googleNearbyPlaceLabel(lat, lng, googleKey);
      if (nearby != null && nearby.isNotEmpty) {
        _reverseGeocodeCache[cacheKey] = nearby;
        return nearby;
      }
    }

    final rLat = _round3(lat);
    final rLng = _round3(lng);
    try {
      final url = Uri.parse(
        '${AppConstants.nominatimReverseUrl}'
        '?lat=$rLat&lon=$rLng&format=jsonv2&addressdetails=1&accept-language=en',
      );
      final response = await http
          .get(url, headers: _osmHeaders)
          .timeout(const Duration(seconds: 6));
      if (response.statusCode == 200) {
        final json = jsonDecode(response.body) as Map<String, dynamic>;
        final address = json['address'] as Map<String, dynamic>?;
        if (address != null) {
          final parts = <String>[];
          for (final key in [
            'amenity',
            'building',
            'road',
            'neighbourhood',
            'suburb',
            'city_district',
            'city',
            'town',
            'village',
            'state_district',
          ]) {
            final val = address[key]?.toString().trim();
            if (val != null && val.isNotEmpty && !parts.contains(val)) {
              parts.add(val);
            }
          }
          if (parts.isNotEmpty) {
            return parts.take(3).join(', ');
          }
        }
        final display = json['display_name']?.toString();
        if (display != null && display.isNotEmpty) {
          return display.split(',').take(3).map((e) => e.trim()).join(', ');
        }
      }
    } catch (_) {}

    // Photon reverse fallback
    try {
      final url = Uri.parse(
        '${AppConstants.photonReverseUrl}?lat=$rLat&lon=$rLng&lang=en',
      );
      final response = await http
          .get(url, headers: _osmHeaders)
          .timeout(const Duration(seconds: 6));
      if (response.statusCode == 200) {
        final json = jsonDecode(response.body) as Map<String, dynamic>;
        final features = json['features'] as List?;
        if (features != null && features.isNotEmpty) {
          final suggestion = PlaceSuggestion.fromPhotonFeature(
            features.first as Map<String, dynamic>,
          );
          if (suggestion.fullText.isNotEmpty) {
            return suggestion.fullText;
          }
        }
      }
    } catch (_) {}

    return '${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}';
  }

  // ─── Address Search / Autocomplete (Google Places New -> Photon/Nominatim) ──
  Future<List<PlaceSuggestion>> getPlaceSuggestions({
    required String input,
    LatLng? biasLocation,
    String components = 'country:in',
  }) async {
    final trimmed = input.trim();
    if (trimmed.length < 2) return [];

    final googleKey = AppConstants.googleMapsApiKey;
    if (googleKey.isNotEmpty) {
      try {
        final body = <String, dynamic>{
          'input': trimmed,
          'languageCode': 'en',
          if (components.contains('in')) 'includedRegionCodes': ['in'],
          'locationBias': {
            'circle': {
              'center': {
                'latitude': _round3(
                    biasLocation?.latitude ?? AppConstants.defaultLat),
                'longitude': _round3(
                    biasLocation?.longitude ?? AppConstants.defaultLng),
              },
              'radius': 30000.0,
            },
          },
        };
        final uri =
            Uri.parse('https://places.googleapis.com/v1/places:autocomplete');
        final response = await http
            .post(
              uri,
              headers: {
                'Content-Type': 'application/json',
                'X-Goog-Api-Key': googleKey,
              },
              body: jsonEncode(body),
            )
            .timeout(const Duration(seconds: 6));

        if (response.statusCode == 200) {
          final json = jsonDecode(response.body) as Map<String, dynamic>;
          final list = json['suggestions'] as List? ?? [];
          final gResults = list
              .where((item) =>
                  item is Map<String, dynamic> &&
                  item['placePrediction'] != null)
              .map((item) => PlaceSuggestion.fromGooglePrediction(
                  item as Map<String, dynamic>))
              .where((s) => s.mainText.isNotEmpty)
              .toList();
          if (gResults.isNotEmpty) return gResults;
        }
      } catch (_) {}
    }

    // Fallback: Photon API (fast OSM typeahead with coordinates included)
    final merged = <PlaceSuggestion>[];
    final seenNames = <String>{};

    void addUnique(List<PlaceSuggestion> items) {
      for (final s in items) {
        final key = '${s.mainText.toLowerCase()}|${s.secondaryText.toLowerCase()}';
        if (seenNames.add(key)) {
          merged.add(s);
        }
      }
    }

    try {
      final bias = biasLocation ??
          const LatLng(AppConstants.defaultLat, AppConstants.defaultLng);
      final minLng = _round3(bias.longitude - 0.35);
      final minLat = _round3(bias.latitude - 0.35);
      final maxLng = _round3(bias.longitude + 0.35);
      final maxLat = _round3(bias.latitude + 0.35);
      final queryParams = <String, String>{
        'q': trimmed,
        'limit': '8',
        'lang': 'en',
        'lat': _round3(bias.latitude).toString(),
        'lon': _round3(bias.longitude).toString(),
        if (components.contains('in')) 'bbox': '$minLng,$minLat,$maxLng,$maxLat',
      };
      final uri =
          Uri.parse(AppConstants.photonBaseUrl).replace(queryParameters: queryParams);
      final response = await http
          .get(uri, headers: _osmHeaders)
          .timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final json = jsonDecode(response.body) as Map<String, dynamic>;
        final features = json['features'] as List? ?? [];
        final results = features
            .where((f) {
              if (!components.contains('in')) return true;
              final cc = ((f as Map<String, dynamic>)['properties']
                      as Map<String, dynamic>?)?['countrycode']
                  ?.toString()
                  .toUpperCase();
              return cc == null || cc == 'IN';
            })
            .map((f) =>
                PlaceSuggestion.fromPhotonFeature(f as Map<String, dynamic>))
            .where((s) => s.location != null && s.mainText.isNotEmpty)
            .toList();
        results.sort((a, b) => calculateDistance(bias, a.location!)
            .compareTo(calculateDistance(bias, b.location!)));
        addUnique(results);
      }
    } catch (_) {}

    // 2. Nominatim Search fallback (handles Indian landmarks/markets well)
    if (merged.length < 3) {
      try {
        final queryParams = <String, String>{
          'q': trimmed,
          'format': 'jsonv2',
          'addressdetails': '1',
          'limit': '6',
          'accept-language': 'en',
          if (components.contains('in')) 'countrycodes': 'in',
        };
        final uri = Uri.parse(AppConstants.nominatimSearchUrl)
            .replace(queryParameters: queryParams);
        final response = await http
            .get(uri, headers: _osmHeaders)
            .timeout(const Duration(seconds: 5));

        if (response.statusCode == 200) {
          final list = jsonDecode(response.body) as List? ?? [];
          final nomResults = list
              .map((e) => PlaceSuggestion.fromNominatim(e as Map<String, dynamic>))
              .where((s) => s.location != null && s.mainText.isNotEmpty)
              .toList();
          addUnique(nomResults);
        }
      } catch (_) {}
    }

    return merged;
  }

  // ─── Place Details / Geocode (Google Places New & Geocoding -> OSM) ───────
  Future<LatLng?> getPlaceLatLng(
    String queryOrId, {
    PlaceSuggestion? suggestion,
  }) async {
    if (suggestion?.location != null) {
      return suggestion!.location;
    }

    final googleKey = AppConstants.googleMapsApiKey;
    final rawId = suggestion?.placeId ?? queryOrId;
    if (googleKey.isNotEmpty && rawId.startsWith('gplace:')) {
      final placeId = rawId.substring('gplace:'.length).replaceFirst('places/', '');
      try {
        final uri = Uri.parse('https://places.googleapis.com/v1/places/$placeId');
        final response = await http.get(
          uri,
          headers: {
            'X-Goog-Api-Key': googleKey,
            'X-Goog-FieldMask': 'location,displayName,formattedAddress',
          },
        ).timeout(const Duration(seconds: 6));

        if (response.statusCode == 200) {
          final json = jsonDecode(response.body) as Map<String, dynamic>;
          final loc = json['location'] as Map<String, dynamic>?;
          final lat = (loc?['latitude'] as num?)?.toDouble();
          final lng = (loc?['longitude'] as num?)?.toDouble();
          if (lat != null && lng != null) {
            return LatLng(lat, lng);
          }
        }
      } catch (_) {}
    }

    final query = suggestion?.fullText ?? queryOrId;
    if (query.trim().isEmpty) return null;

    if (googleKey.isNotEmpty && !_googleGeocodeDisabled) {
      try {
        final uri = Uri.parse(
          'https://maps.googleapis.com/maps/api/geocode/json'
          '?address=${Uri.encodeQueryComponent(query)}&region=in&key=$googleKey',
        );
        final response = await http
            .get(uri)
            .timeout(const Duration(seconds: 6));
        if (response.statusCode == 200) {
          final json = jsonDecode(response.body) as Map<String, dynamic>;
          final status = json['status']?.toString() ?? '';
          if (status == 'REQUEST_DENIED') {
            _googleGeocodeDisabled = true;
          }
          final results = json['results'] as List?;
          if (status == 'OK' && results != null && results.isNotEmpty) {
            final loc = (results.first as Map<String, dynamic>)['geometry']
                ?['location'] as Map<String, dynamic>?;
            final lat = (loc?['lat'] as num?)?.toDouble();
            final lng = (loc?['lng'] as num?)?.toDouble();
            if (lat != null && lng != null) {
              return LatLng(lat, lng);
            }
          }
        }
      } catch (_) {}
    }

    // Native Android Google Play Services Geocoder (accurate & free)
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final nativeCoord = await _nativeAndroidGeocodeAddress(query);
      if (nativeCoord != null) return nativeCoord;
      if (suggestion != null && suggestion.mainText.trim().isNotEmpty) {
        final shortCoord = await _nativeAndroidGeocodeAddress(
          '${suggestion.mainText}, Jaipur, India',
        );
        if (shortCoord != null) return shortCoord;
      }
    }

    final cleanFallbackQuery = (suggestion?.mainText.trim().isNotEmpty == true)
        ? '${suggestion!.mainText.trim()}, Jaipur'
        : query;
    final results = await getPlaceSuggestions(input: cleanFallbackQuery);
    if (results.isNotEmpty && results.first.location != null) {
      return results.first.location;
    }
    return null;
  }

  // ─── Routing API (Google Routes v2 -> OSRM -> Direct fallback) ────────────
  Future<List<RouteOption>> getRouteOptions({
    required LatLng origin,
    required LatLng destination,
    int alternatives = 3,
  }) async {
    final oLat = _round3(origin.latitude);
    final oLng = _round3(origin.longitude);
    final dLat = _round3(destination.latitude);
    final dLng = _round3(destination.longitude);

    final googleKey = AppConstants.googleMapsApiKey;
    if (googleKey.isNotEmpty) {
      try {
        final uri = Uri.parse(
            'https://routes.googleapis.com/directions/v2:computeRoutes');
        final body = {
          'origin': {
            'location': {
              'latLng': {
                'latitude': origin.latitude,
                'longitude': origin.longitude,
              },
            },
          },
          'destination': {
            'location': {
              'latLng': {
                'latitude': destination.latitude,
                'longitude': destination.longitude,
              },
            },
          },
          'travelMode': 'DRIVE',
          'computeAlternativeRoutes': alternatives > 1,
          'languageCode': 'en-US',
          'units': 'METRIC',
        };
        final response = await http
            .post(
              uri,
              headers: {
                'Content-Type': 'application/json',
                'X-Goog-Api-Key': googleKey,
                'X-Goog-FieldMask':
                    'routes.distanceMeters,routes.duration,routes.description,routes.polyline.encodedPolyline,routes.legs.steps.distanceMeters,routes.legs.steps.navigationInstruction,routes.legs.steps.startLocation,routes.legs.steps.endLocation',
              },
              body: jsonEncode(body),
            )
            .timeout(const Duration(seconds: 8));

        if (response.statusCode == 200) {
          final json = jsonDecode(response.body) as Map<String, dynamic>;
          final routes = json['routes'] as List? ?? [];
          final parsed = routes
              .take(alternatives)
              .toList()
              .asMap()
              .entries
              .map((e) => RouteOption.fromGoogleRoute(
                  e.value as Map<String, dynamic>, e.key))
              .where((r) => r.polylinePoints.length >= 2)
              .toList();
          if (parsed.isNotEmpty) return parsed;
        }
      } catch (_) {}
    }

    try {
      final url = Uri.parse(
        '${AppConstants.osrmBaseUrl}/'
        '$oLng,$oLat;$dLng,$dLat'
        '?alternatives=${alternatives > 1 ? 'true' : 'false'}'
        '&steps=true'
        '&overview=full'
        '&geometries=polyline',
      );
      final response = await http
          .get(url, headers: _osmHeaders)
          .timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        final json = jsonDecode(response.body) as Map<String, dynamic>;
        final routes = json['routes'] as List? ?? [];
        if (routes.isNotEmpty) {
          return routes
              .take(alternatives)
              .toList()
              .asMap()
              .entries
              .map((e) => RouteOption.fromOsrmRoute(
                  e.value as Map<String, dynamic>, e.key))
              .toList();
        }
      }
    } catch (_) {}

    // Straight-line fallback so route selection never gets stuck
    return [RouteOption.directFallback(origin: origin, destination: destination)];
  }

  // ─── ETA / Distance Estimate (Google Routes v2 -> OSRM -> Haversine) ─────
  Future<Map<String, String>> getEstimatedPickupTime({
    required LatLng driverLocation,
    required LatLng passengerPickup,
  }) async {
    final dLat = _round3(driverLocation.latitude);
    final dLng = _round3(driverLocation.longitude);
    final pLat = _round3(passengerPickup.latitude);
    final pLng = _round3(passengerPickup.longitude);

    final googleKey = AppConstants.googleMapsApiKey;
    if (googleKey.isNotEmpty) {
      try {
        final uri = Uri.parse(
            'https://routes.googleapis.com/directions/v2:computeRoutes');
        final response = await http
            .post(
              uri,
              headers: {
                'Content-Type': 'application/json',
                'X-Goog-Api-Key': googleKey,
                'X-Goog-FieldMask': 'routes.distanceMeters,routes.duration',
              },
              body: jsonEncode({
                'origin': {
                  'location': {
                    'latLng': {'latitude': dLat, 'longitude': dLng},
                  },
                },
                'destination': {
                  'location': {
                    'latLng': {'latitude': pLat, 'longitude': pLng},
                  },
                },
                'travelMode': 'DRIVE',
                'computeAlternativeRoutes': false,
              }),
            )
            .timeout(const Duration(seconds: 6));

        if (response.statusCode == 200) {
          final json = jsonDecode(response.body) as Map<String, dynamic>;
          final routes = json['routes'] as List?;
          if (routes != null && routes.isNotEmpty) {
            final r = routes.first as Map<String, dynamic>;
            final distMeters = (r['distanceMeters'] as num?)?.round() ?? 0;
            final durRaw = r['duration']?.toString() ?? '0s';
            final durSeconds =
                double.tryParse(durRaw.replaceAll('s', ''))?.round() ?? 0;
            return {
              'duration': RouteOption.formatDuration(durSeconds),
              'distance': RouteOption.formatDistance(distMeters),
              'durationValue': durSeconds.toString(),
              'distanceValue': distMeters.toString(),
            };
          }
        }
      } catch (_) {}
    }

    try {
      final url = Uri.parse(
        '${AppConstants.osrmBaseUrl}/'
        '$dLng,$dLat;$pLng,$pLat'
        '?overview=false',
      );
      final response = await http
          .get(url, headers: _osmHeaders)
          .timeout(const Duration(seconds: 6));
      if (response.statusCode == 200) {
        final json = jsonDecode(response.body) as Map<String, dynamic>;
        final routes = json['routes'] as List?;
        if (routes != null && routes.isNotEmpty) {
          final r = routes.first as Map<String, dynamic>;
          final distMeters = (r['distance'] as num?)?.round() ?? 0;
          final durSeconds = (r['duration'] as num?)?.round() ?? 0;
          return {
            'duration': RouteOption.formatDuration(durSeconds),
            'distance': RouteOption.formatDistance(distMeters),
            'durationValue': durSeconds.toString(),
            'distanceValue': distMeters.toString(),
          };
        }
      }
    } catch (_) {}

    // Haversine fallback (~30 km/h city speed)
    final distMeters = calculateDistance(driverLocation, passengerPickup).round();
    final durSeconds = ((distMeters / 1000) / 30 * 3600).round().clamp(60, 86400);
    return {
      'duration': RouteOption.formatDuration(durSeconds),
      'distance': RouteOption.formatDistance(distMeters),
      'durationValue': durSeconds.toString(),
      'distanceValue': distMeters.toString(),
    };
  }

  // ─── Decode Polyline ──────────────────────────────────────────────────────
  List<LatLng> decodePolyline(String encoded) {
    return RouteOption.decodePolyline(encoded);
  }

  // ─── Distance Calculation ─────────────────────────────────────────────────
  double calculateDistance(LatLng from, LatLng to) {
    return Geolocator.distanceBetween(
      from.latitude,
      from.longitude,
      to.latitude,
      to.longitude,
    );
  }

  bool isWithinRadius(LatLng point, LatLng center, double radiusMeters) {
    return calculateDistance(point, center) <= radiusMeters;
  }

  // ─── 1.5 km Corridor + Same-Direction Check ────────────────────────────
  double minDistanceToRouteMeters({
    required LatLng point,
    required List<LatLng> polylinePoints,
  }) {
    if (polylinePoints.isEmpty) return double.infinity;
    if (polylinePoints.length == 1) {
      return calculateDistance(point, polylinePoints.first);
    }
    double best = double.infinity;
    for (int i = 0; i < polylinePoints.length - 1; i++) {
      final d = _distanceToSegment(
        point,
        polylinePoints[i],
        polylinePoints[i + 1],
      );
      if (d < best) best = d;
    }
    return best;
  }

  int? nearestSegmentIndex({
    required LatLng point,
    required List<LatLng> polylinePoints,
    double radiusMeters = AppConstants.matchRadiusMeters,
  }) {
    int? bestIdx;
    double bestDist = double.infinity;
    for (int i = 0; i < polylinePoints.length - 1; i++) {
      final dist = _distanceToSegment(
        point,
        polylinePoints[i],
        polylinePoints[i + 1],
      );
      if (dist <= radiusMeters && dist < bestDist) {
        bestDist = dist;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  bool isPointNearPolyline({
    required LatLng point,
    required List<LatLng> polylinePoints,
    double radiusMeters = AppConstants.matchRadiusMeters,
  }) {
    return nearestSegmentIndex(
          point: point,
          polylinePoints: polylinePoints,
          radiusMeters: radiusMeters,
        ) !=
        null;
  }

  /// Checks that both pickup and dropoff are within [radiusMeters] of any point
  /// on the path AND pickup occurs before dropoff along the route direction.
  bool isDirectionCompatible({
    required LatLng pickup,
    required LatLng dropoff,
    required List<LatLng> polylinePoints,
    double radiusMeters = AppConstants.matchRadiusMeters,
  }) {
    if (polylinePoints.length < 2) return false;
    final pickupIdx = nearestSegmentIndex(
      point: pickup,
      polylinePoints: polylinePoints,
      radiusMeters: radiusMeters,
    );
    final dropoffIdx = nearestSegmentIndex(
      point: dropoff,
      polylinePoints: polylinePoints,
      radiusMeters: radiusMeters,
    );
    if (pickupIdx == null || dropoffIdx == null) return false;
    if (pickupIdx < dropoffIdx) return true;
    if (pickupIdx == dropoffIdx) {
      final segStart = polylinePoints[pickupIdx];
      final segEnd = polylinePoints[pickupIdx + 1];
      return _projectFractionOnSegment(pickup, segStart, segEnd) <
          _projectFractionOnSegment(dropoff, segStart, segEnd);
    }
    return false;
  }

  double _projectFractionOnSegment(LatLng p, LatLng a, LatLng b) {
    final double lat1 = a.latitude * pi / 180;
    final double lat2 = b.latitude * pi / 180;
    final double latP = p.latitude * pi / 180;

    final double x1 = a.longitude * cos(lat1);
    final double y1 = a.latitude;
    final double x2 = b.longitude * cos(lat2);
    final double y2 = b.latitude;
    final double xP = p.longitude * cos(latP);
    final double yP = p.latitude;

    final double dx = x2 - x1;
    final double dy = y2 - y1;
    if (dx == 0 && dy == 0) return 0.0;
    return (((xP - x1) * dx + (yP - y1) * dy) / (dx * dx + dy * dy))
        .clamp(0.0, 1.0);
  }

  double _distanceToSegment(LatLng p, LatLng a, LatLng b) {
    final double lat1 = a.latitude * pi / 180;
    final double lat2 = b.latitude * pi / 180;
    final double latP = p.latitude * pi / 180;

    final double x1 = a.longitude * cos(lat1);
    final double y1 = a.latitude;
    final double x2 = b.longitude * cos(lat2);
    final double y2 = b.latitude;
    final double xP = p.longitude * cos(latP);
    final double yP = p.latitude;

    final double dx = x2 - x1;
    final double dy = y2 - y1;

    if (dx == 0 && dy == 0) {
      return Geolocator.distanceBetween(
          p.latitude, p.longitude, a.latitude, a.longitude);
    }

    double t = ((xP - x1) * dx + (yP - y1) * dy) / (dx * dx + dy * dy);
    t = t.clamp(0.0, 1.0);

    final double closestLng = a.longitude + t * (b.longitude - a.longitude);
    final double closestLat = a.latitude + t * (b.latitude - a.latitude);

    return Geolocator.distanceBetween(
        p.latitude, p.longitude, closestLat, closestLng);
  }

  Future<String?> _nativeAndroidReverseGeocode(double lat, double lng) async {
    try {
      final raw = await _nativeGeocoderChannel
          .invokeMethod<String>('reverseGeocode', {'lat': lat, 'lng': lng})
          .timeout(const Duration(seconds: 4));
      if (raw == null || raw.trim().isEmpty) return null;
      final cleaned = cleanGoogleAddress(raw, maxParts: 3);
      return cleaned.isNotEmpty ? cleaned : null;
    } catch (_) {
      return null;
    }
  }

  Future<LatLng?> _nativeAndroidGeocodeAddress(String query) async {
    try {
      final raw = await _nativeGeocoderChannel
          .invokeMapMethod<String, dynamic>('geocodeAddress', {'query': query})
          .timeout(const Duration(seconds: 4));
      final lat = (raw?['lat'] as num?)?.toDouble();
      final lng = (raw?['lng'] as num?)?.toDouble();
      if (lat != null && lng != null) return LatLng(lat, lng);
    } catch (_) {}
    return null;
  }

  Future<String?> _googleGeocodeLabel(
      double lat, double lng, String googleKey) async {
    try {
      final exactLat = lat.toStringAsFixed(6);
      final exactLng = lng.toStringAsFixed(6);
      final url = Uri.parse(
        'https://maps.googleapis.com/maps/api/geocode/json'
        '?latlng=$exactLat,$exactLng&language=en&key=$googleKey',
      );
      final response = await http.get(url).timeout(const Duration(seconds: 6));
      if (response.statusCode == 200) {
        final json = jsonDecode(response.body) as Map<String, dynamic>;
        final status = json['status']?.toString() ?? '';
        if (status == 'REQUEST_DENIED') {
          _googleGeocodeDisabled = true;
          debugPrint('Google Geocoding status: $status');
          return null;
        }
        if (status != 'OK') {
          debugPrint('Google Geocoding status: $status');
          return null;
        }
        final results = json['results'] as List?;
        if (results != null && results.isNotEmpty) {
          final clean = formatGoogleGeocodeResults(results);
          return clean.isNotEmpty ? clean : null;
        }
      } else {
        debugPrint('Google Geocoding HTTP ${response.statusCode}');
      }
    } catch (_) {}
    return null;
  }

  Future<String?> _googleNearbyPlaceLabel(
      double lat, double lng, String googleKey) async {
    try {
      final uri =
          Uri.parse('https://places.googleapis.com/v1/places:searchNearby');
      final response = await http
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'X-Goog-Api-Key': googleKey,
              'X-Goog-FieldMask':
                  'places.displayName,places.shortFormattedAddress',
            },
            body: jsonEncode({
              'maxResultCount': 1,
              'rankPreference': 'DISTANCE',
              'languageCode': 'en',
              'locationRestriction': {
                'circle': {
                  'center': {'latitude': lat, 'longitude': lng},
                  'radius': 65.0,
                },
              },
            }),
          )
          .timeout(const Duration(seconds: 5));

      if (response.statusCode == 429 || response.statusCode == 403) {
        _googlePlacesQuotaHit = true;
        return null;
      }
      if (response.statusCode == 200) {
        final json = jsonDecode(response.body) as Map<String, dynamic>;
        final places = json['places'] as List?;
        if (places != null && places.isNotEmpty) {
          final p = places.first as Map<String, dynamic>;
          final name =
              (p['displayName'] as Map<String, dynamic>?)?['text']?.toString().trim() ??
                  '';
          final shortAddr =
              p['shortFormattedAddress']?.toString().trim() ?? '';
          if (name.isNotEmpty) {
            final cleanArea = cleanGoogleAddress(shortAddr, maxParts: 2);
            if (cleanArea.isNotEmpty &&
                !cleanArea.toLowerCase().contains(name.toLowerCase())) {
              return '$name, $cleanArea';
            }
            return cleanArea.isNotEmpty ? cleanArea : name;
          }
        }
      }
    } catch (_) {}
    return null;
  }

  // ─── Bearing calculation ──────────────────────────────────────────────────
  double calculateBearing(LatLng from, LatLng to) {
    final lat1 = from.latitude * pi / 180;
    final lat2 = to.latitude * pi / 180;
    final dLng = (to.longitude - from.longitude) * pi / 180;

    final y = sin(dLng) * cos(lat2);
    final x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLng);
    final bearing = atan2(y, x) * 180 / pi;
    return (bearing + 360) % 360;
  }
}
