import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/constants/app_theme.dart';
import '../../../data/datasources/help_places_service.dart';
import '../../providers/app_providers.dart';
import '../../providers/safety_provider.dart';
import '../../widgets/map_widget.dart';

class HelpMapScreen extends ConsumerStatefulWidget {
  const HelpMapScreen({super.key});

  @override
  ConsumerState<HelpMapScreen> createState() => _HelpMapScreenState();
}

class _HelpMapScreenState extends ConsumerState<HelpMapScreen> {
  AppMapController? _mapCtrl;
  HelpPlacesResult? _result;
  bool _isLoading = true;
  HelpPlaceType? _filter; // null = all

  @override
  void initState() {
    super.initState();
    _loadPlaces();
  }

  Future<void> _loadPlaces() async {
    setState(() => _isLoading = true);
    final current = ref.read(currentLatLngProvider);
    final lat = current?.latitude ?? AppConstants.defaultLat;
    final lng = current?.longitude ?? AppConstants.defaultLng;

    final result = await ref
        .read(helpPlacesServiceProvider)
        .fetchNearbyHelpPlaces(lat: lat, lng: lng);

    if (!mounted) return;
    setState(() {
      _result = result;
      _isLoading = false;
    });

    final nearest = result.nearestPolice;
    if (nearest != null) {
      ref.read(safetyProvider.notifier).updateNearestStationSummary(
            '${nearest.name} (${nearest.distanceLabel})',
          );
    }
  }

  Future<void> _navigateTo(HelpPlace place) async {
    final osmUrl = Uri.parse(
      'https://www.openstreetmap.org/directions?to=${place.lat},${place.lng}',
    );
    try {
      await launchUrl(osmUrl, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(
                'Navigate to ${place.name} (${place.lat.toStringAsFixed(4)}, ${place.lng.toStringAsFixed(4)})')),
      );
    }
  }

  Future<void> _dial(String number) async {
    try {
      await launchUrl(Uri(scheme: 'tel', path: number));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final userLoc = ref.watch(currentLatLngProvider) ??
        const LatLng(AppConstants.defaultLat, AppConstants.defaultLng);
    final nearestPolice = _result?.nearestPolice;
    final filtered = (_result?.places ?? []).where((p) {
      if (_filter == null) return true;
      if (_filter == HelpPlaceType.pharmacy) {
        return p.type == HelpPlaceType.pharmacy;
      }
      return p.type == _filter;
    }).toList();

    final markers = filtered.map((p) {
      final isNearest = nearestPolice != null && p.id == nearestPolice.id;
      final hue = p.type == HelpPlaceType.police
          ? (isNearest ? MapPinData.hueAzure : MapPinData.hueBlue)
          : (p.type == HelpPlaceType.hospital
              ? MapPinData.hueRed
              : MapPinData.hueGreen);

      return MapPinData(
        id: p.id,
        point: p.latLng,
        hue: hue,
        title: p.name,
        snippet: p.distanceLabel,
        onTap: () => _mapCtrl?.move(p.latLng, 15),
      );
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Police, Hospitals & Help'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loadPlaces,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          // ── Quick 112 / 1091 Bar + Source Indicator ──
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => _dial('112'),
                        icon: const Icon(Icons.call, size: 18),
                        label: const Text('Call 112 (Emergency)',
                            style: TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w800)),
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          backgroundColor: AppTheme.errorRed,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _dial('1091'),
                        icon: const Icon(Icons.support_agent, size: 18),
                        label: const Text('1091 Women',
                            style: TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w800)),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          foregroundColor: AppTheme.errorRed,
                          side: const BorderSide(color: AppTheme.errorRed),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _filterChip('All', null),
                      const SizedBox(width: 6),
                      _filterChip('Police Stations', HelpPlaceType.police),
                      const SizedBox(width: 6),
                      _filterChip('Hospitals', HelpPlaceType.hospital),
                      const SizedBox(width: 6),
                      _filterChip('24x7 Pharmacies', HelpPlaceType.pharmacy),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // ── Map ──
          SizedBox(
            height: 230,
            child: Stack(
              children: [
                MapWidget(
                  initialPosition: userLoc,
                  zoom: 13,
                  userLocation: userLoc,
                  markers: markers,
                  onMapCreated: (c) => _mapCtrl = c,
                ),
                if (_result != null)
                  Positioned(
                    top: 10,
                    right: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.75),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        _sourceLabel(_result!.source),
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // ── Nearest Police Station Highlight Card ──
          if (nearestPolice != null)
            Container(
              margin: const EdgeInsets.fromLTRB(14, 12, 14, 4),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.accentBlue.withOpacity(0.1),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.accentBlue),
              ),
              child: Row(
                children: [
                  const CircleAvatar(
                    backgroundColor: AppTheme.accentBlue,
                    child:
                        Icon(Icons.local_police_rounded, color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'NEAREST POLICE • ${nearestPolice.distanceLabel}',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.accentBlue,
                          ),
                        ),
                        Text(
                          nearestPolice.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        if (nearestPolice.address.isNotEmpty)
                          Text(
                            nearestPolice.address,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11, color: AppTheme.textSecondary),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: () => _navigateTo(nearestPolice),
                    icon: const Icon(Icons.directions, size: 16),
                    label: const Text('Navigate',
                        style: TextStyle(fontSize: 12)),
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(0, 42),
                      backgroundColor: AppTheme.accentBlue,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                  ),
                ],
              ),
            ),

          // ── Places List ──
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : ListView.separated(
                    padding: const EdgeInsets.all(14),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final p = filtered[i];
                      final color = p.type == HelpPlaceType.police
                          ? AppTheme.accentBlue
                          : (p.type == HelpPlaceType.hospital
                              ? AppTheme.errorRed
                              : AppTheme.accentGreen);
                      final icon = p.type == HelpPlaceType.police
                          ? Icons.local_police_rounded
                          : (p.type == HelpPlaceType.hospital
                              ? Icons.local_hospital_rounded
                              : Icons.local_pharmacy_rounded);
                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppTheme.divider),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: color.withOpacity(0.12),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(icon, color: color, size: 20),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          p.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      if (p.is24x7)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: AppTheme.accentGreen
                                                .withOpacity(0.12),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: const Text(
                                            '24x7',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w700,
                                              color: AppTheme.accentGreen,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  Text(
                                    '${p.distanceLabel} • ${p.address}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 12,
                                        color: AppTheme.textSecondary),
                                  ),
                                  if (p.phone != null && p.phone!.isNotEmpty)
                                    Text(
                                      p.phone!,
                                      style: const TextStyle(
                                          fontSize: 11,
                                          color: AppTheme.accentBlue,
                                          fontWeight: FontWeight.w600),
                                    ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Navigate',
                              icon: const Icon(Icons.directions_rounded,
                                  color: AppTheme.primary),
                              onPressed: () => _navigateTo(p),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(String label, HelpPlaceType? type) {
    final selected = _filter == type;
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      selected: selected,
      selectedColor: AppTheme.primary,
      labelStyle: TextStyle(
        color: selected ? Colors.white : AppTheme.textPrimary,
        fontWeight: FontWeight.w600,
      ),
      onSelected: (_) => setState(() => _filter = type),
    );
  }

  String _sourceLabel(HelpPlacesSource source) {
    switch (source) {
      case HelpPlacesSource.liveOverpass:
        return 'Live OSM Overpass';
      case HelpPlacesSource.offlineCache:
        return 'Cached Offline Stations';
      case HelpPlacesSource.placeholderFallback:
        return 'Offline PLACEHOLDER Data';
    }
  }
}

