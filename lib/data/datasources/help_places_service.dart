import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'local_storage_service.dart';

enum HelpPlaceType { police, hospital, pharmacy }

enum HelpPlacesSource { liveOverpass, offlineCache, placeholderFallback }

class HelpPlace {
  final String id;
  final HelpPlaceType type;
  final String name;
  final String address;
  final String? phone;
  final double lat;
  final double lng;
  final bool is24x7;
  final double distanceMeters;

  const HelpPlace({
    required this.id,
    required this.type,
    required this.name,
    required this.address,
    this.phone,
    required this.lat,
    required this.lng,
    this.is24x7 = false,
    this.distanceMeters = 0,
  });

  LatLng get latLng => LatLng(lat, lng);

  String get distanceLabel {
    if (distanceMeters < 1000) return '${distanceMeters.round()} m';
    return '${(distanceMeters / 1000).toStringAsFixed(1)} km';
  }

  HelpPlace withDistanceFrom(double originLat, double originLng) {
    final dist = Geolocator.distanceBetween(originLat, originLng, lat, lng);
    return HelpPlace(
      id: id,
      type: type,
      name: name,
      address: address,
      phone: phone,
      lat: lat,
      lng: lng,
      is24x7: is24x7,
      distanceMeters: dist,
    );
  }

  factory HelpPlace.fromJson(Map<String, dynamic> json) {
    final typeStr = json['type']?.toString() ?? 'police';
    final type = typeStr == 'hospital'
        ? HelpPlaceType.hospital
        : (typeStr == 'pharmacy'
            ? HelpPlaceType.pharmacy
            : HelpPlaceType.police);
    return HelpPlace(
      id: json['id']?.toString() ?? '',
      type: type,
      name: json['name']?.toString() ?? 'Help Point',
      address: json['address']?.toString() ?? '',
      phone: json['phone']?.toString(),
      lat: (json['lat'] as num).toDouble(),
      lng: (json['lng'] as num).toDouble(),
      is24x7: json['is_24x7'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'name': name,
        'address': address,
        'phone': phone,
        'lat': lat,
        'lng': lng,
        'is_24x7': is24x7,
      };
}

class HelpPlacesResult {
  final List<HelpPlace> places;
  final HelpPlacesSource source;

  const HelpPlacesResult({required this.places, required this.source});

  HelpPlace? get nearestPolice {
    for (final p in places) {
      if (p.type == HelpPlaceType.police) return p;
    }
    return null;
  }
}

class HelpPlacesService {
  static const String _overpassUrl = 'https://overpass-api.de/api/interpreter';
  static const String _fallbackAsset = 'assets/data/fallback_help_places.json';

  final LocalStorageService _storage;

  HelpPlacesService(this._storage);

  /// Non-negotiable rule: round coordinates to 3 decimals before sending to Overpass.
  double _round3(double v) => double.parse(v.toStringAsFixed(3));

  Future<HelpPlacesResult> fetchNearbyHelpPlaces({
    required double lat,
    required double lng,
    int radiusMeters = 5000,
  }) async {
    final rLat = _round3(lat);
    final rLng = _round3(lng);

    // 1. Try live Overpass API
    try {
      final query = '''
[out:json][timeout:8];
(
  node["amenity"="police"](around:$radiusMeters,$rLat,$rLng);
  way["amenity"="police"](around:$radiusMeters,$rLat,$rLng);
  node["amenity"="hospital"](around:$radiusMeters,$rLat,$rLng);
  node["amenity"="pharmacy"](around:$radiusMeters,$rLat,$rLng);
);
out center 40;
''';

      final response = await http
          .post(
            Uri.parse(_overpassUrl),
            headers: {
              'User-Agent': 'SathChaloApp/1.0 (hackathon-carpool)',
              'Content-Type': 'application/x-www-form-urlencoded',
            },
            body: {'data': query},
          )
          .timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        final json = jsonDecode(response.body) as Map<String, dynamic>;
        final elements = json['elements'] as List? ?? [];
        final parsed = <HelpPlace>[];

        for (final raw in elements) {
          final el = raw as Map<String, dynamic>;
          final tags = (el['tags'] as Map<String, dynamic>?) ?? {};
          final center = el['center'] as Map<String, dynamic>?;
          final elLat = (el['lat'] ?? center?['lat']) as num?;
          final elLng = (el['lon'] ?? center?['lon']) as num?;
          if (elLat == null || elLng == null) continue;

          final amenity = tags['amenity']?.toString() ?? '';
          HelpPlaceType type;
          if (amenity == 'police') {
            type = HelpPlaceType.police;
          } else if (amenity == 'hospital') {
            type = HelpPlaceType.hospital;
          } else if (amenity == 'pharmacy') {
            type = HelpPlaceType.pharmacy;
          } else {
            continue;
          }

          final openingHours = tags['opening_hours']?.toString() ?? '';
          final is24x7 = type == HelpPlaceType.police ||
              type == HelpPlaceType.hospital ||
              openingHours.contains('24/7');

          final defaultName = type == HelpPlaceType.police
              ? 'Police Station'
              : (type == HelpPlaceType.hospital ? 'Hospital' : 'Pharmacy');
          final name = tags['name']?.toString().trim();
          final street = [
            tags['addr:street']?.toString(),
            tags['addr:suburb']?.toString(),
            tags['addr:city']?.toString(),
          ].where((e) => e != null && e.trim().isNotEmpty).join(', ');

          parsed.add(
            HelpPlace(
              id: 'osm_${el['id']}',
              type: type,
              name: (name != null && name.isNotEmpty) ? name : defaultName,
              address: street.isNotEmpty ? street : 'Jaipur area',
              phone: tags['phone']?.toString() ?? tags['contact:phone']?.toString(),
              lat: elLat.toDouble(),
              lng: elLng.toDouble(),
              is24x7: is24x7,
            ),
          );
        }

        if (parsed.isNotEmpty) {
          await _storage.saveCachedHelpPlaces(
            parsed.map((p) => p.toJson()).toList(),
          );
          final sorted = parsed
              .map((p) => p.withDistanceFrom(lat, lng))
              .toList()
            ..sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
          return HelpPlacesResult(
            places: sorted,
            source: HelpPlacesSource.liveOverpass,
          );
        }
      }
    } catch (_) {}

    // 2. Offline cache of last loaded stations
    try {
      final cached = await _storage.loadCachedHelpPlaces();
      if (cached.isNotEmpty) {
        final sorted = cached
            .map((e) => HelpPlace.fromJson(e).withDistanceFrom(lat, lng))
            .toList()
          ..sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
        return HelpPlacesResult(
          places: sorted,
          source: HelpPlacesSource.offlineCache,
        );
      }
    } catch (_) {}

    // 3. Bundled PLACEHOLDER fallback JSON
    final raw = await rootBundle.loadString(_fallbackAsset);
    final list = jsonDecode(raw) as List;
    final fallback = list
        .map((e) =>
            HelpPlace.fromJson(e as Map<String, dynamic>).withDistanceFrom(lat, lng))
        .toList()
      ..sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
    return HelpPlacesResult(
      places: fallback,
      source: HelpPlacesSource.placeholderFallback,
    );
  }
}

