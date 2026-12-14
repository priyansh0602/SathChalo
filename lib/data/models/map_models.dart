import 'package:latlong2/latlong.dart';

class PlaceSuggestion {
  final String placeId;
  final String mainText;
  final String secondaryText;
  final LatLng? location;

  PlaceSuggestion({
    required this.placeId,
    required this.mainText,
    required this.secondaryText,
    this.location,
  });

  String get fullText =>
      secondaryText.isNotEmpty ? '$mainText, $secondaryText' : mainText;

  factory PlaceSuggestion.fromJson(Map<String, dynamic> json) {
    return PlaceSuggestion(
      placeId: json['place_id']?.toString() ?? '',
      mainText: json['structured_formatting']?['main_text']?.toString() ?? '',
      secondaryText:
          json['structured_formatting']?['secondary_text']?.toString() ?? '',
    );
  }

  factory PlaceSuggestion.fromPhotonFeature(Map<String, dynamic> feature) {
    final props = (feature['properties'] as Map<String, dynamic>?) ?? {};
    final coords =
        (feature['geometry'] as Map<String, dynamic>?)?['coordinates'] as List?;

    LatLng? loc;
    if (coords != null && coords.length >= 2) {
      final lng = (coords[0] as num?)?.toDouble();
      final lat = (coords[1] as num?)?.toDouble();
      if (lat != null && lng != null) {
        loc = LatLng(lat, lng);
      }
    }

    final streetParts = [
      props['housenumber']?.toString(),
      props['street']?.toString(),
    ].where((e) => e != null && e.trim().isNotEmpty).join(' ');

    final name = props['name']?.toString().trim() ?? '';
    final main = name.isNotEmpty
        ? name
        : (streetParts.isNotEmpty
            ? streetParts
            : (props['suburb'] ??
                    props['district'] ??
                    props['city'] ??
                    props['town'] ??
                    props['village'] ??
                    'Pinned Location')
                .toString());

    final secondaryParts = <String>[];
    for (final key in [
      'street',
      'suburb',
      'district',
      'city',
      'town',
      'village',
      'state',
      'country',
    ]) {
      final val = props[key]?.toString().trim();
      if (val != null &&
          val.isNotEmpty &&
          val != main &&
          !secondaryParts.contains(val)) {
        secondaryParts.add(val);
      }
    }

    final osmId = props['osm_id']?.toString() ?? '';
    final osmType = props['osm_type']?.toString() ?? '';

    return PlaceSuggestion(
      placeId: osmId.isNotEmpty ? '${osmType}_$osmId' : main,
      mainText: main,
      secondaryText: secondaryParts.take(3).join(', '),
      location: loc,
    );
  }

  factory PlaceSuggestion.fromNominatim(Map<String, dynamic> json) {
    final lat = double.tryParse(json['lat']?.toString() ?? '');
    final lng = double.tryParse(json['lon']?.toString() ?? '');
    final display = json['display_name']?.toString() ?? '';
    final parts = display
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    final main = parts.isNotEmpty
        ? parts.first
        : (json['name']?.toString() ?? 'Location');
    final secondary = parts.length > 1 ? parts.skip(1).take(3).join(', ') : '';

    return PlaceSuggestion(
      placeId: json['place_id']?.toString() ?? main,
      mainText: main,
      secondaryText: secondary,
      location: (lat != null && lng != null) ? LatLng(lat, lng) : null,
    );
  }

  factory PlaceSuggestion.fromGooglePrediction(Map<String, dynamic> json) {
    final pred =
        (json['placePrediction'] as Map<String, dynamic>?) ?? json;
    final placeId = pred['placeId']?.toString() ?? '';
    final structured =
        pred['structuredFormat'] as Map<String, dynamic>?;
    final mainText =
        structured?['mainText']?['text']?.toString().trim() ??
            pred['text']?['text']?.toString().split(',').first.trim() ??
            'Location';
    final secondaryText =
        structured?['secondaryText']?['text']?.toString().trim() ?? '';

    return PlaceSuggestion(
      placeId: placeId.isNotEmpty ? 'gplace:$placeId' : mainText,
      mainText: mainText,
      secondaryText: secondaryText,
    );
  }
}

class RouteStep {
  final String instruction;
  final String maneuver;
  final int distanceMeters;
  final LatLng? startLocation;
  final LatLng? endLocation;

  const RouteStep({
    required this.instruction,
    this.maneuver = '',
    this.distanceMeters = 0,
    this.startLocation,
    this.endLocation,
  });

  factory RouteStep.fromGoogleStep(Map<String, dynamic> json) {
    final nav = json['navigationInstruction'] as Map<String, dynamic>? ?? {};
    final start =
        (json['startLocation'] as Map<String, dynamic>?)?['latLng']
            as Map<String, dynamic>?;
    final end =
        (json['endLocation'] as Map<String, dynamic>?)?['latLng']
            as Map<String, dynamic>?;
    return RouteStep(
      instruction: nav['instructions']?.toString().trim() ?? '',
      maneuver: nav['maneuver']?.toString().trim() ?? '',
      distanceMeters: (json['distanceMeters'] as num?)?.round() ?? 0,
      startLocation: (start != null &&
              start['latitude'] != null &&
              start['longitude'] != null)
          ? LatLng(
              (start['latitude'] as num).toDouble(),
              (start['longitude'] as num).toDouble(),
            )
          : null,
      endLocation: (end != null &&
              end['latitude'] != null &&
              end['longitude'] != null)
          ? LatLng(
              (end['latitude'] as num).toDouble(),
              (end['longitude'] as num).toDouble(),
            )
          : null,
    );
  }

  factory RouteStep.fromOsrmStep(Map<String, dynamic> json) {
    final man = json['maneuver'] as Map<String, dynamic>? ?? {};
    final type = man['type']?.toString() ?? '';
    final mod = man['modifier']?.toString() ?? '';
    final road = json['name']?.toString().trim() ?? '';
    final loc = man['location'] as List?;
    LatLng? start;
    if (loc != null && loc.length >= 2) {
      start = LatLng((loc[1] as num).toDouble(), (loc[0] as num).toDouble());
    }
    final action = type == 'arrive'
        ? 'Arrive at destination'
        : type == 'depart'
            ? 'Head ${mod.isNotEmpty ? mod : 'straight'}'
            : '${type.isNotEmpty ? '${type[0].toUpperCase()}${type.substring(1)}' : 'Continue'} $mod'.trim();
    final instr = road.isNotEmpty && type != 'arrive' ? '$action onto $road' : action;
    return RouteStep(
      instruction: instr,
      maneuver: mod.isNotEmpty ? mod.toUpperCase() : type.toUpperCase(),
      distanceMeters: (json['distance'] as num?)?.round() ?? 0,
      startLocation: start,
    );
  }
}

class RouteOption {
  final int index;
  final String summary;
  final String encodedPolyline;
  final List<LatLng> polylinePoints;
  final String distance;
  final String duration;
  final int distanceValue;
  final int durationValue;
  final List<RouteStep> steps;

  RouteOption({
    required this.index,
    required this.summary,
    required this.encodedPolyline,
    required this.polylinePoints,
    required this.distance,
    required this.duration,
    required this.distanceValue,
    required this.durationValue,
    this.steps = const [],
  });

  factory RouteOption.fromOsrmRoute(Map<String, dynamic> json, int index) {
    final polyline = json['geometry'] as String? ?? '';
    final distMeters = (json['distance'] as num?)?.round() ?? 0;
    final durSeconds = (json['duration'] as num?)?.round() ?? 0;

    final legs = json['legs'] as List?;
    String summary = '';
    final parsedSteps = <RouteStep>[];
    if (legs != null && legs.isNotEmpty) {
      final firstLeg = legs.first as Map<String, dynamic>;
      final legSummary = firstLeg['summary']?.toString() ?? '';
      summary = legSummary.trim();
      final rawSteps = firstLeg['steps'] as List? ?? [];
      for (final s in rawSteps) {
        if (s is Map<String, dynamic>) {
          final step = RouteStep.fromOsrmStep(s);
          if (step.instruction.isNotEmpty) parsedSteps.add(step);
        }
      }
    }
    if (summary.isEmpty) {
      summary = index == 0 ? 'Fastest route' : 'Alternate route ${index + 1}';
    }

    return RouteOption(
      index: index,
      summary: summary,
      encodedPolyline: polyline,
      polylinePoints: decodePolyline(polyline),
      distance: formatDistance(distMeters),
      duration: formatDuration(durSeconds),
      distanceValue: distMeters,
      durationValue: durSeconds,
      steps: parsedSteps,
    );
  }

  factory RouteOption.fromGoogleRoute(Map<String, dynamic> json, int index) {
    final polyline =
        (json['polyline'] as Map<String, dynamic>?)?['encodedPolyline']
                ?.toString() ??
            '';
    final distMeters = (json['distanceMeters'] as num?)?.round() ?? 0;
    final durRaw = json['duration']?.toString() ?? '0s';
    final durSeconds =
        double.tryParse(durRaw.replaceAll('s', ''))?.round() ?? 0;
    final rawDesc = json['description']?.toString().trim() ?? '';
    final summary = rawDesc.isNotEmpty
        ? rawDesc
        : (index == 0 ? 'Fastest route' : 'Alternate route ${index + 1}');

    final parsedSteps = <RouteStep>[];
    final legs = json['legs'] as List? ?? [];
    for (final leg in legs) {
      if (leg is! Map<String, dynamic>) continue;
      final rawSteps = leg['steps'] as List? ?? [];
      for (final s in rawSteps) {
        if (s is Map<String, dynamic>) {
          final step = RouteStep.fromGoogleStep(s);
          if (step.instruction.isNotEmpty) parsedSteps.add(step);
        }
      }
    }

    return RouteOption(
      index: index,
      summary: summary,
      encodedPolyline: polyline,
      polylinePoints: decodePolyline(polyline),
      distance: formatDistance(distMeters),
      duration: formatDuration(durSeconds),
      distanceValue: distMeters,
      durationValue: durSeconds,
      steps: parsedSteps,
    );
  }

  /// Resolves the next human-readable in-app navigation instruction from [currentPos].
  static RouteStep resolveNextStep({
    required LatLng currentPos,
    required List<RouteStep> steps,
    required LatLng target,
    required String targetLabel,
  }) {
    const distanceCalc = Distance();
    if (steps.isNotEmpty) {
      int closestIdx = 0;
      double bestDist = double.infinity;
      for (int i = 0; i < steps.length; i++) {
        final anchor = steps[i].startLocation ?? steps[i].endLocation;
        if (anchor == null) continue;
        final d = distanceCalc.as(LengthUnit.Meter, currentPos, anchor);
        if (d < bestDist) {
          bestDist = d;
          closestIdx = i;
        }
      }
      final chosenIdx =
          (bestDist < 35 && closestIdx + 1 < steps.length) ? closestIdx + 1 : closestIdx;
      return steps[chosenIdx];
    }
    final rem = distanceCalc.as(LengthUnit.Meter, currentPos, target).round();
    return RouteStep(
      instruction: 'Follow highlighted route to $targetLabel',
      maneuver: 'STRAIGHT',
      distanceMeters: rem,
    );
  }

  factory RouteOption.directFallback({
    required LatLng origin,
    required LatLng destination,
    int index = 0,
  }) {
    final points = [origin, destination];
    const distanceCalc = Distance();
    final distMeters = distanceCalc.as(LengthUnit.Meter, origin, destination).round();
    final durSeconds = ((distMeters / 1000) / 30 * 3600).round().clamp(60, 86400);

    return RouteOption(
      index: index,
      summary: 'Direct route',
      encodedPolyline: encodePolyline(points),
      polylinePoints: points,
      distance: formatDistance(distMeters),
      duration: formatDuration(durSeconds),
      distanceValue: distMeters,
      durationValue: durSeconds,
    );
  }

  static String formatDistance(int meters) {
    if (meters < 1000) return '$meters m';
    return '${(meters / 1000).toStringAsFixed(1)} km';
  }

  static String formatDuration(int seconds) {
    final mins = (seconds / 60).round();
    if (mins < 60) return '$mins min';
    final hrs = mins ~/ 60;
    final rem = mins % 60;
    return rem == 0 ? '$hrs hr' : '$hrs hr $rem min';
  }

  static List<LatLng> decodePolyline(String encoded) {
    final List<LatLng> points = [];
    int index = 0;
    final int len = encoded.length;
    int lat = 0;
    int lng = 0;

    while (index < len) {
      int b, shift = 0, result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20 && index < len);
      final int dlat = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      lat += dlat;

      shift = 0;
      result = 0;
      if (index >= len) break;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20 && index < len);
      final int dlng = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      lng += dlng;

      points.add(LatLng(lat / 1E5, lng / 1E5));
    }
    return points;
  }

  static String encodePolyline(List<LatLng> points) {
    final buffer = StringBuffer();
    int prevLat = 0;
    int prevLng = 0;

    for (final p in points) {
      final lat = (p.latitude * 1E5).round();
      final lng = (p.longitude * 1E5).round();
      _encodeValue(lat - prevLat, buffer);
      _encodeValue(lng - prevLng, buffer);
      prevLat = lat;
      prevLng = lng;
    }
    return buffer.toString();
  }

  static void _encodeValue(int value, StringBuffer buffer) {
    var v = value < 0 ? ~(value << 1) : (value << 1);
    while (v >= 0x20) {
      buffer.writeCharCode((0x20 | (v & 0x1f)) + 63);
      v >>= 5;
    }
    buffer.writeCharCode(v + 63);
  }
}

/// Fuel cost-share calculator (never a commercial fare or profit).
class FuelCostShare {
  final double distanceKm;
  final double totalFuelCost;
  final double recommendedPerSeat;
  final double maxAllowedPerSeat;

  const FuelCostShare({
    required this.distanceKm,
    required this.totalFuelCost,
    required this.recommendedPerSeat,
    required this.maxAllowedPerSeat,
  });

  static FuelCostShare calculate({
    required int distanceMeters,
    required String vehicleType,
    required int offeredSeats,
  }) {
    final km = (distanceMeters / 1000.0).clamp(0.5, 500.0);
    // Approximate fuel-only rate in Jaipur (INR/km)
    final ratePerKm = vehicleType == 'bike' ? 2.5 : 7.0;
    final totalFuel = km * ratePerKm;
    final totalRiders = (offeredSeats <= 0 ? 1 : offeredSeats) + 1; // +driver
    final perSeat = (totalFuel / totalRiders).roundToDouble();
    final maxCap = (perSeat * 1.15).ceilToDouble();

    return FuelCostShare(
      distanceKm: km,
      totalFuelCost: totalFuel.roundToDouble(),
      recommendedPerSeat: perSeat,
      maxAllowedPerSeat: maxCap < 10 ? 10 : maxCap,
    );
  }
}

