import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/constants/app_theme.dart';
import '../../../data/models/map_models.dart';
import '../../providers/app_providers.dart';
import '../../widgets/map_widget.dart';

class PickedLocation {
  final LatLng latLng;
  final String address;

  const PickedLocation({required this.latLng, required this.address});
}

class MapPickerScreen extends ConsumerStatefulWidget {
  final String title;
  final LatLng? initialPosition;
  final String? initialAddress;
  final Color pinColor;

  const MapPickerScreen({
    super.key,
    this.title = 'Pinpoint Location',
    this.initialPosition,
    this.initialAddress,
    this.pinColor = AppTheme.primary,
  });

  @override
  ConsumerState<MapPickerScreen> createState() => _MapPickerScreenState();
}

class _MapPickerScreenState extends ConsumerState<MapPickerScreen> {
  final _searchCtrl = TextEditingController();
  AppMapController? _mapCtrl;
  Timer? _searchDebounce;
  Timer? _reverseDebounce;

  late LatLng _pinnedLatLng;
  String _pinnedAddress = 'Move map or tap to pinpoint';
  bool _isResolvingAddress = false;
  bool _isSearching = false;
  List<PlaceSuggestion> _suggestions = [];
  bool _ignoreNextMove = false;

  @override
  void initState() {
    super.initState();
    final current = ref.read(currentLatLngProvider);
    _pinnedLatLng = widget.initialPosition ??
        current ??
        const LatLng(AppConstants.defaultLat, AppConstants.defaultLng);

    if (widget.initialAddress != null &&
        widget.initialAddress!.isNotEmpty &&
        widget.initialAddress != 'Current Location' &&
        !widget.initialAddress!.startsWith('Detecting') &&
        !widget.initialAddress!.startsWith('Finding')) {
      _pinnedAddress = widget.initialAddress!;
      _searchCtrl.text = widget.initialAddress!;
    } else {
      _resolveAddress(_pinnedLatLng);
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchDebounce?.cancel();
    _reverseDebounce?.cancel();
    super.dispose();
  }

  Future<void> _resolveAddress(LatLng point) async {
    setState(() => _isResolvingAddress = true);
    final maps = ref.read(mapsServiceProvider);
    final addr = await maps.reverseGeocode(point.latitude, point.longitude);
    if (!mounted) return;
    setState(() {
      _pinnedAddress = addr;
      _isResolvingAddress = false;
    });
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    if (value.trim().length < 2) {
      setState(() {
        _suggestions = [];
        _isSearching = false;
      });
      return;
    }

    _searchDebounce = Timer(const Duration(milliseconds: 350), () async {
      setState(() => _isSearching = true);
      final maps = ref.read(mapsServiceProvider);
      final results = await maps.getPlaceSuggestions(
        input: value,
        biasLocation: _pinnedLatLng,
      );
      if (!mounted) return;
      setState(() {
        _suggestions = results;
        _isSearching = false;
      });
    });
  }

  Future<void> _selectSuggestion(PlaceSuggestion suggestion) async {
    FocusScope.of(context).unfocus();
    setState(() => _isSearching = true);
    final maps = ref.read(mapsServiceProvider);
    final latLng = suggestion.location ??
        await maps.getPlaceLatLng(suggestion.placeId, suggestion: suggestion);
    if (!mounted) return;
    setState(() => _isSearching = false);
    if (latLng == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not locate that address. Try another or drag map pin.'),
        ),
      );
      return;
    }

    _ignoreNextMove = true;
    setState(() {
      _pinnedLatLng = latLng;
      _pinnedAddress = suggestion.fullText;
      _searchCtrl.text = suggestion.fullText;
      _suggestions = [];
    });
    _mapCtrl?.move(latLng, 16.5);
  }

  void _onMapTap(LatLng point) {
    FocusScope.of(context).unfocus();
    _ignoreNextMove = true;
    setState(() {
      _pinnedLatLng = point;
      _suggestions = [];
    });
    _mapCtrl?.move(point, _mapCtrl?.zoom ?? 16);
    _resolveAddress(point);
  }

  void _onCameraMove(LatLng center) {
    if (_ignoreNextMove) return;
    setState(() {
      _pinnedLatLng = center;
      _suggestions = [];
    });
  }

  void _onCameraIdle(LatLng center) {
    if (_ignoreNextMove) {
      _ignoreNextMove = false;
      return;
    }
    _pinnedLatLng = center;
    _reverseDebounce?.cancel();
    _reverseDebounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) _resolveAddress(_pinnedLatLng);
    });
  }

  Future<void> _goToMyLocation() async {
    final pos = await ref.read(locationProvider.notifier).refreshLocation();
    if (!mounted) return;
    if (pos == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not detect GPS location. Check Location settings.'),
        ),
      );
      return;
    }
    final latLng = LatLng(pos.latitude, pos.longitude);
    _ignoreNextMove = true;
    setState(() => _pinnedLatLng = latLng);
    _mapCtrl?.move(latLng, 16);
    await _resolveAddress(latLng);
  }

  @override
  Widget build(BuildContext context) {
    final userLoc = ref.watch(currentLatLngProvider);

    return Scaffold(
      body: Stack(
        children: [
          // ─── Google Map ──────────────────────────────────────────────────
          MapWidget(
            initialPosition: _pinnedLatLng,
            zoom: 16,
            userLocation: userLoc,
            onMapCreated: (ctrl) => _mapCtrl = ctrl,
            onTap: _onMapTap,
            onCameraMove: _onCameraMove,
            onCameraIdle: _onCameraIdle,
          ),

          // ─── Center Pinpoint Marker ─────────────────────────────────────
          IgnorePointer(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 36),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: widget.pinColor,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.28),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                        border: Border.all(color: Colors.white, width: 2.5),
                      ),
                      child: const Icon(
                        Icons.location_on_rounded,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                    Container(
                      width: 3,
                      height: 10,
                      decoration: BoxDecoration(
                        color: widget.pinColor,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // ─── Top Search Bar + Results ───────────────────────────────────
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: AppTheme.cardShadow,
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.arrow_back,
                              color: AppTheme.textPrimary),
                          onPressed: () => Navigator.pop(context),
                        ),
                        Expanded(
                          child: TextField(
                            controller: _searchCtrl,
                            onChanged: _onSearchChanged,
                            textInputAction: TextInputAction.search,
                            onSubmitted: (_) {
                              if (_suggestions.isNotEmpty) {
                                _selectSuggestion(_suggestions.first);
                              }
                            },
                            decoration: InputDecoration(
                              hintText: 'Search address to pinpoint...',
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              filled: false,
                              contentPadding:
                                  const EdgeInsets.symmetric(vertical: 14),
                              suffixIcon: _isSearching
                                  ? const Padding(
                                      padding: EdgeInsets.all(14),
                                      child: SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2),
                                      ),
                                    )
                                  : (_searchCtrl.text.isNotEmpty
                                      ? IconButton(
                                          icon: const Icon(Icons.close,
                                              size: 18),
                                          onPressed: () {
                                            _searchCtrl.clear();
                                            setState(() => _suggestions = []);
                                          },
                                        )
                                      : null),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_suggestions.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(top: 6),
                      constraints: const BoxConstraints(maxHeight: 260),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: AppTheme.cardShadow,
                      ),
                      child: ListView.separated(
                        shrinkWrap: true,
                        padding: EdgeInsets.zero,
                        itemCount: _suggestions.length,
                        separatorBuilder: (_, __) =>
                            const Divider(height: 1, indent: 48),
                        itemBuilder: (_, i) {
                          final s = _suggestions[i];
                          return ListTile(
                            dense: true,
                            leading: Icon(Icons.place_outlined,
                                color: widget.pinColor, size: 20),
                            title: Text(
                              s.mainText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600, fontSize: 13),
                            ),
                            subtitle: s.secondaryText.isNotEmpty
                                ? Text(
                                    s.secondaryText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 11),
                                  )
                                : null,
                            onTap: () => _selectSuggestion(s),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),

          // ─── My Location Button ─────────────────────────────────────────
          Positioned(
            right: 16,
            bottom: 195,
            child: FloatingActionButton.small(
              heroTag: 'picker_my_loc',
              backgroundColor: Colors.white,
              foregroundColor: AppTheme.textPrimary,
              onPressed: _goToMyLocation,
              child: const Icon(Icons.my_location_rounded, size: 20),
            ),
          ),

          // ─── Bottom Address Card + Confirm ──────────────────────────────
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(24)),
                boxShadow: AppTheme.bottomSheetShadow,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(Icons.push_pin_rounded,
                          size: 18, color: widget.pinColor),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _isResolvingAddress
                              ? 'Finding address...'
                              : _pinnedAddress,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${_pinnedLatLng.latitude.toStringAsFixed(5)}, ${_pinnedLatLng.longitude.toStringAsFixed(5)} • Drag or tap map to adjust',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: ElevatedButton(
                      onPressed: _isResolvingAddress
                          ? null
                          : () {
                              Navigator.pop(
                                context,
                                PickedLocation(
                                  latLng: _pinnedLatLng,
                                  address: _pinnedAddress,
                                ),
                              );
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text(
                        'Confirm Pinpoint',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

