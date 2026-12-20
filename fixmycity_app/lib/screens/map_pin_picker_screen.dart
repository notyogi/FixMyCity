import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../services/location_service.dart';

/// Full-screen interactive OpenStreetMap picker allowing the citizen to pan/tap
/// to select the exact geographic coordinates of a civic issue.
///
/// Returns the selected [LatLng] when confirmed, or `null` if cancelled.
class MapPinPickerScreen extends StatefulWidget {
  final double? initialLatitude;
  final double? initialLongitude;
  final String title;

  const MapPinPickerScreen({
    super.key,
    this.initialLatitude,
    this.initialLongitude,
    this.title = 'Pin Issue Location',
  });

  @override
  State<MapPinPickerScreen> createState() => _MapPinPickerScreenState();
}

class _MapPinPickerScreenState extends State<MapPinPickerScreen> {
  // Default fallback center (New Delhi) if no initial coords or GPS available
  static const LatLng _defaultCenter = LatLng(28.6139, 77.2090);

  final MapController _mapController = MapController();
  late LatLng _selectedLocation;
  bool _isLocating = false;
  bool _isMapReady = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialLatitude != null && widget.initialLongitude != null) {
      _selectedLocation = LatLng(widget.initialLatitude!, widget.initialLongitude!);
    } else {
      _selectedLocation = _defaultCenter;
      _centerOnLastKnownOrCurrent();
    }
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  void _moveMap(LatLng target, double zoom) {
    if (_isMapReady) {
      _mapController.move(target, zoom);
    }
  }

  Future<void> _centerOnLastKnownOrCurrent() async {
    setState(() => _isLocating = true);
    try {
      final lastKnown = await Geolocator.getLastKnownPosition();
      if (lastKnown != null && mounted) {
        final target = LatLng(lastKnown.latitude, lastKnown.longitude);
        setState(() => _selectedLocation = target);
        _moveMap(target, 16);
      } else {
        final result = await LocationService().fetchCurrentLocation();
        if (result.isSuccess && result.position != null && mounted) {
          final target = LatLng(result.position!.latitude, result.position!.longitude);
          setState(() => _selectedLocation = target);
          _moveMap(target, 16);
        }
      }
    } catch (_) {
      // Keep default center if location lookup fails
    } finally {
      if (mounted) {
        setState(() => _isLocating = false);
      }
    }
  }

  Future<void> _goToCurrentLocation() async {
    setState(() => _isLocating = true);
    final result = await LocationService().fetchCurrentLocation();
    if (!mounted) return;
    setState(() => _isLocating = false);

    if (result.isSuccess && result.position != null) {
      final target = LatLng(result.position!.latitude, result.position!.longitude);
      setState(() => _selectedLocation = target);
      _moveMap(target, 17);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.errorMessage ?? 'Could not acquire current GPS location.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        centerTitle: true,
      ),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _selectedLocation,
              initialZoom: widget.initialLatitude != null ? 17 : 14,
              onMapReady: () {
                _isMapReady = true;
                _mapController.move(
                  _selectedLocation,
                  widget.initialLatitude != null ? 17 : 15,
                );
              },
              onPositionChanged: (camera, hasGesture) {
                if (hasGesture) {
                  setState(() {
                    _selectedLocation = camera.center;
                  });
                }
              },
              onTap: (_, latLng) {
                setState(() => _selectedLocation = latLng);
                _moveMap(latLng, _isMapReady ? _mapController.camera.zoom : 16);
              },
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.fixmycity.app',
              ),
            ],
          ),

          // Center fixed pin crosshair
          IgnorePointer(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 36),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.3),
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.location_on_rounded,
                        color: Colors.white,
                        size: 32,
                      ),
                    ),
                    Container(
                      width: 6,
                      height: 6,
                      margin: const EdgeInsets.only(top: 2),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.45),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Top instruction banner
          Positioned(
            top: 12,
            left: 16,
            right: 16,
            child: Material(
              elevation: 2,
              borderRadius: BorderRadius.circular(12),
              color: theme.colorScheme.surface.withValues(alpha: 0.95),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  children: [
                    Icon(
                      Icons.touch_app_rounded,
                      size: 18,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Move the map or tap to place the pin at the issue location',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // "My Location" button
          Positioned(
            right: 16,
            bottom: 165,
            child: FloatingActionButton.small(
              heroTag: 'map_picker_my_location',
              onPressed: _isLocating ? null : _goToCurrentLocation,
              tooltip: 'Use current GPS location',
              child: _isLocating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location_rounded),
            ),
          ),

          // Bottom confirmation sheet
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 12,
                    offset: const Offset(0, -2),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.pin_drop_rounded,
                          color: theme.colorScheme.primary,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${_selectedLocation.latitude.toStringAsFixed(5)}, '
                            '${_selectedLocation.longitude.toStringAsFixed(5)}',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: () => Navigator.of(context).pop(_selectedLocation),
                      icon: const Icon(Icons.check_rounded),
                      label: const Text(
                        'Confirm Location',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                      ),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
