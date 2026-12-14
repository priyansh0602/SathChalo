// lib/presentation/widgets/map_widget.dart
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmaps;
import 'package:latlong2/latlong.dart';

/// Native Google Maps camera controller wrapper compatible with LatLng from latlong2.
class AppMapController {
  gmaps.GoogleMapController? _googleCtrl;
  double _currentZoom = 15;

  double get zoom => _currentZoom;

  void _attach(gmaps.GoogleMapController controller, double initialZoom) {
    _googleCtrl = controller;
    _currentZoom = initialZoom;
  }

  void _updateZoom(double zoom) {
    _currentZoom = zoom;
  }

  Future<void> move(LatLng target, double zoom) async {
    _currentZoom = zoom;
    final ctrl = _googleCtrl;
    if (ctrl == null) return;
    try {
      await ctrl.animateCamera(
        gmaps.CameraUpdate.newCameraPosition(
          gmaps.CameraPosition(
            target: gmaps.LatLng(target.latitude, target.longitude),
            zoom: zoom,
          ),
        ),
      );
    } catch (_) {}
  }

  /// Smooth in-app turn-by-turn navigation camera (tilted & oriented along heading).
  Future<void> followNavigation(
    LatLng target, {
    double bearing = 0,
    double zoom = 17.0,
    double tilt = 42.0,
  }) async {
    _currentZoom = zoom;
    final ctrl = _googleCtrl;
    if (ctrl == null) return;
    try {
      await ctrl.animateCamera(
        gmaps.CameraUpdate.newCameraPosition(
          gmaps.CameraPosition(
            target: gmaps.LatLng(target.latitude, target.longitude),
            bearing: bearing,
            tilt: tilt,
            zoom: zoom,
          ),
        ),
      );
    } catch (_) {}
  }

  Future<void> fitPoints(
    List<LatLng> points, {
    double padding = 64,
  }) async {
    final ctrl = _googleCtrl;
    if (ctrl == null || points.isEmpty) return;
    if (points.length == 1) {
      await move(points.first, 15);
      return;
    }

    double south = points.first.latitude;
    double north = points.first.latitude;
    double west = points.first.longitude;
    double east = points.first.longitude;
    for (final p in points) {
      if (p.latitude < south) south = p.latitude;
      if (p.latitude > north) north = p.latitude;
      if (p.longitude < west) west = p.longitude;
      if (p.longitude > east) east = p.longitude;
    }

    // Ensure non-zero bounding box
    if ((north - south).abs() < 0.001) {
      south -= 0.002;
      north += 0.002;
    }
    if ((east - west).abs() < 0.001) {
      west -= 0.002;
      east += 0.002;
    }

    final bounds = gmaps.LatLngBounds(
      southwest: gmaps.LatLng(south, west),
      northeast: gmaps.LatLng(north, east),
    );
    try {
      await ctrl.animateCamera(
        gmaps.CameraUpdate.newLatLngBounds(bounds, padding),
      );
    } catch (_) {}
  }
}

class MapPinData {
  static const double hueRed = gmaps.BitmapDescriptor.hueRed;
  static const double hueGreen = gmaps.BitmapDescriptor.hueGreen;
  static const double hueBlue = gmaps.BitmapDescriptor.hueBlue;
  static const double hueAzure = gmaps.BitmapDescriptor.hueAzure;
  static const double hueViolet = gmaps.BitmapDescriptor.hueViolet;
  static const double hueOrange = gmaps.BitmapDescriptor.hueOrange;

  final String id;
  final LatLng point;
  final double hue;
  final String? title;
  final String? snippet;
  final double rotation;
  final VoidCallback? onTap;

  const MapPinData({
    required this.id,
    required this.point,
    this.hue = hueRed,
    this.title,
    this.snippet,
    this.rotation = 0,
    this.onTap,
  });
}

class MapPolylineData {
  final String id;
  final List<LatLng> points;
  final Color color;
  final int width;

  const MapPolylineData({
    required this.id,
    required this.points,
    this.color = Colors.black,
    this.width = 5,
  });
}

class MapCircleData {
  final String id;
  final LatLng center;
  final double radiusMeters;
  final Color fillColor;
  final Color strokeColor;
  final int strokeWidth;

  const MapCircleData({
    required this.id,
    required this.center,
    required this.radiusMeters,
    this.fillColor = const Color(0x1400C853),
    this.strokeColor = const Color(0x4400C853),
    this.strokeWidth = 1,
  });
}

class MapWidget extends StatefulWidget {
  final LatLng initialPosition;
  final List<MapPinData> markers;
  final List<MapPolylineData> polylines;
  final List<MapCircleData> circles;
  final void Function(AppMapController)? onMapCreated;
  final void Function(LatLng)? onTap;
  final void Function(LatLng center)? onCameraMove;
  final void Function(LatLng center)? onCameraIdle;
  final LatLng? userLocation;
  final double zoom;
  final EdgeInsets padding;

  const MapWidget({
    super.key,
    required this.initialPosition,
    this.markers = const [],
    this.polylines = const [],
    this.circles = const [],
    this.onMapCreated,
    this.onTap,
    this.onCameraMove,
    this.onCameraIdle,
    this.userLocation,
    this.zoom = 15,
    this.padding = EdgeInsets.zero,
  });

  @override
  State<MapWidget> createState() => _MapWidgetState();
}

class _MapWidgetState extends State<MapWidget> {
  final AppMapController _controller = AppMapController();
  late LatLng _lastCenter;

  @override
  void initState() {
    super.initState();
    _lastCenter = widget.initialPosition;
  }

  @override
  Widget build(BuildContext context) {
    final gMarkers = widget.markers.map((m) {
      return gmaps.Marker(
        markerId: gmaps.MarkerId(m.id),
        position: gmaps.LatLng(m.point.latitude, m.point.longitude),
        icon: gmaps.BitmapDescriptor.defaultMarkerWithHue(m.hue),
        rotation: m.rotation,
        infoWindow: (m.title != null || m.snippet != null)
            ? gmaps.InfoWindow(title: m.title, snippet: m.snippet)
            : gmaps.InfoWindow.noText,
        onTap: m.onTap,
      );
    }).toSet();

    final gPolylines = widget.polylines.map((p) {
      return gmaps.Polyline(
        polylineId: gmaps.PolylineId(p.id),
        points:
            p.points.map((pt) => gmaps.LatLng(pt.latitude, pt.longitude)).toList(),
        color: p.color,
        width: p.width,
        jointType: gmaps.JointType.round,
        startCap: gmaps.Cap.roundCap,
        endCap: gmaps.Cap.roundCap,
      );
    }).toSet();

    final gCircles = widget.circles.map((c) {
      return gmaps.Circle(
        circleId: gmaps.CircleId(c.id),
        center: gmaps.LatLng(c.center.latitude, c.center.longitude),
        radius: c.radiusMeters,
        fillColor: c.fillColor,
        strokeColor: c.strokeColor,
        strokeWidth: c.strokeWidth,
      );
    }).toSet();

    return gmaps.GoogleMap(
      initialCameraPosition: gmaps.CameraPosition(
        target: gmaps.LatLng(
          widget.initialPosition.latitude,
          widget.initialPosition.longitude,
        ),
        zoom: widget.zoom,
      ),
      markers: gMarkers,
      polylines: gPolylines,
      circles: gCircles,
      myLocationEnabled: widget.userLocation != null,
      myLocationButtonEnabled: false,
      compassEnabled: false,
      mapToolbarEnabled: false,
      zoomControlsEnabled: false,
      padding: widget.padding,
      onMapCreated: (ctrl) {
        _controller._attach(ctrl, widget.zoom);
        widget.onMapCreated?.call(_controller);
      },
      onTap: widget.onTap != null
          ? (pt) => widget.onTap!(LatLng(pt.latitude, pt.longitude))
          : null,
      onCameraMove: (pos) {
        _controller._updateZoom(pos.zoom);
        _lastCenter = LatLng(pos.target.latitude, pos.target.longitude);
        widget.onCameraMove?.call(_lastCenter);
      },
      onCameraIdle: () => widget.onCameraIdle?.call(_lastCenter),
    );
  }
}
