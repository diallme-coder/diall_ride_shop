import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' as fm;
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:latlong2/latlong.dart' as ll;

import '../config.dart';
import '../models.dart';
import '../theme.dart';

enum PinKind { pickup, dropoff, driver, store, other }

class MapPin {
  const MapPin({required this.id, required this.point, required this.kind, this.title, this.rotation = 0});
  final String id;
  final GeoPoint point;
  final PinKind kind;
  final String? title;
  final double rotation;
}

/// Google Map with pickup / drop-off / driver pins and an optional route.
/// When Google Maps is not configured (MAPS_ENABLED=false) it uses free OpenStreetMap tiles instead.
class SwiftMap extends StatefulWidget {
  const SwiftMap({super.key, this.pins = const [], this.route = const [], this.center, this.zoom = 13, this.onCenterChanged, this.showCenterPin = false});
  final List<MapPin> pins;
  final List<GeoPoint> route;
  final GeoPoint? center;
  final double zoom;

  /// Reports the camera centre after each pan (used to pick a place on the map).
  final ValueChanged<GeoPoint>? onCenterChanged;
  final bool showCenterPin;

  @override
  State<SwiftMap> createState() => _SwiftMapState();
}

class _SwiftMapState extends State<SwiftMap> {
  GoogleMapController? _controller;
  LatLng? _cameraTarget;
  String _pinIds = '';

  static double _hue(PinKind kind) => switch (kind) {
        PinKind.pickup => BitmapDescriptor.hueGreen,
        PinKind.dropoff => BitmapDescriptor.hueRed,
        PinKind.driver => BitmapDescriptor.hueAzure,
        PinKind.store => BitmapDescriptor.hueOrange,
        PinKind.other => BitmapDescriptor.hueViolet,
      };

  GeoPoint get _initialCenter =>
      widget.center ?? (widget.pins.isNotEmpty ? widget.pins.first.point : const GeoPoint(AppConfig.defaultLat, AppConfig.defaultLng));

  @override
  void didUpdateWidget(SwiftMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final ids = widget.pins.map((p) => p.id).join(',');
    if (ids != _pinIds) {
      _pinIds = ids;
      _fit();
    }
  }

  Future<void> _fit() async {
    final controller = _controller;
    if (controller == null || widget.pins.isEmpty || widget.onCenterChanged != null) return;
    try {
      if (widget.pins.length == 1) {
        final p = widget.pins.first.point;
        await controller.animateCamera(CameraUpdate.newLatLngZoom(LatLng(p.lat, p.lng), 15));
        return;
      }
      final lats = widget.pins.map((p) => p.point.lat);
      final lngs = widget.pins.map((p) => p.point.lng);
      final bounds = LatLngBounds(
        southwest: LatLng(lats.reduce(math.min), lngs.reduce(math.min)),
        northeast: LatLng(lats.reduce(math.max), lngs.reduce(math.max)),
      );
      await controller.animateCamera(CameraUpdate.newLatLngBounds(bounds, 64));
    } catch (_) {
      // The map may not have a size yet; the next update will fit it.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!AppConfig.mapsEnabled) {
      return _OsmMap(pins: widget.pins, route: widget.route, center: _initialCenter, zoom: widget.zoom, onCenterChanged: widget.onCenterChanged, showCenterPin: widget.showCenterPin);
    }
    final center = _initialCenter;
    return Stack(children: [
      GoogleMap(
        initialCameraPosition: CameraPosition(target: LatLng(center.lat, center.lng), zoom: widget.zoom),
        myLocationEnabled: false,
        myLocationButtonEnabled: false,
        zoomControlsEnabled: false,
        mapToolbarEnabled: false,
        markers: {
          for (final p in widget.pins)
            Marker(
              markerId: MarkerId(p.id),
              position: LatLng(p.point.lat, p.point.lng),
              infoWindow: InfoWindow(title: p.title),
              icon: BitmapDescriptor.defaultMarkerWithHue(_hue(p.kind)),
              rotation: p.rotation,
              flat: p.kind == PinKind.driver,
            ),
        },
        polylines: {
          if (widget.route.length > 1)
            Polyline(
              polylineId: const PolylineId('route'),
              points: [for (final p in widget.route) LatLng(p.lat, p.lng)],
              width: 5,
              color: SwiftColors.brand,
            ),
        },
        onMapCreated: (controller) {
          _controller = controller;
          _pinIds = widget.pins.map((p) => p.id).join(',');
          _fit();
        },
        onCameraMove: (position) => _cameraTarget = position.target,
        onCameraIdle: () {
          final t = _cameraTarget;
          if (t != null) widget.onCenterChanged?.call(GeoPoint(t.latitude, t.longitude));
        },
      ),
      if (widget.showCenterPin)
        const IgnorePointer(
          child: Center(
            child: Padding(padding: EdgeInsets.only(bottom: 36), child: Icon(Icons.location_on, size: 44, color: SwiftColors.danger)),
          ),
        ),
    ]);
  }
}

/// OpenStreetMap version of [SwiftMap] (no API key, no cost). Tiles © OpenStreetMap contributors.
class _OsmMap extends StatefulWidget {
  const _OsmMap({required this.pins, required this.route, required this.center, required this.zoom, this.onCenterChanged, required this.showCenterPin});
  final List<MapPin> pins;
  final List<GeoPoint> route;
  final GeoPoint center;
  final double zoom;
  final ValueChanged<GeoPoint>? onCenterChanged;
  final bool showCenterPin;

  @override
  State<_OsmMap> createState() => _OsmMapState();
}

class _OsmMapState extends State<_OsmMap> {
  final _controller = fm.MapController();
  bool _ready = false;
  String _pinIds = '';

  static Color _color(PinKind kind) => switch (kind) {
        PinKind.pickup => SwiftColors.success,
        PinKind.dropoff => SwiftColors.danger,
        PinKind.driver => SwiftColors.info,
        PinKind.store => SwiftColors.accent,
        PinKind.other => SwiftColors.brand,
      };

  @override
  void didUpdateWidget(_OsmMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final ids = widget.pins.map((p) => p.id).join(',');
    if (ids != _pinIds) {
      _pinIds = ids;
      _fit();
    }
  }

  void _fit() {
    if (!_ready || widget.pins.isEmpty || widget.onCenterChanged != null) return;
    try {
      if (widget.pins.length == 1) {
        final p = widget.pins.first.point;
        _controller.move(ll.LatLng(p.lat, p.lng), 15);
        return;
      }
      _controller.fitCamera(fm.CameraFit.bounds(
        bounds: fm.LatLngBounds.fromPoints([for (final p in widget.pins) ll.LatLng(p.point.lat, p.point.lng)]),
        padding: const EdgeInsets.all(64),
        maxZoom: 16,
      ));
    } catch (_) {
      // The map may not have a size yet; the next update will fit it.
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Stack(children: [
      fm.FlutterMap(
        mapController: _controller,
        options: fm.MapOptions(
          initialCenter: ll.LatLng(widget.center.lat, widget.center.lng),
          initialZoom: widget.zoom,
          onMapReady: () {
            _ready = true;
            _pinIds = widget.pins.map((p) => p.id).join(',');
            _fit();
          },
          onPositionChanged: (camera, hasGesture) => widget.onCenterChanged?.call(GeoPoint(camera.center.latitude, camera.center.longitude)),
        ),
        children: [
          fm.TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'app.swiftride'),
          if (widget.route.length > 1)
            fm.PolylineLayer(polylines: [
              fm.Polyline(points: [for (final p in widget.route) ll.LatLng(p.lat, p.lng)], strokeWidth: 5, color: SwiftColors.brand),
            ]),
          fm.MarkerLayer(markers: [
            for (final p in widget.pins)
              fm.Marker(
                point: ll.LatLng(p.point.lat, p.point.lng),
                width: 140,
                height: p.kind == PinKind.driver ? 36 : 64,
                alignment: p.kind == PinKind.driver ? Alignment.center : Alignment.topCenter,
                child: p.kind == PinKind.driver
                    ? Transform.rotate(
                        angle: p.rotation * 3.1415926535 / 180,
                        child: Container(
                          decoration: BoxDecoration(color: _color(p.kind), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
                          padding: const EdgeInsets.all(4),
                          child: const Icon(Icons.navigation, size: 20, color: Colors.white),
                        ),
                      )
                    : Column(mainAxisSize: MainAxisSize.min, children: [
                        if (p.title != null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(color: theme.colorScheme.surface, borderRadius: BorderRadius.circular(6), boxShadow: const [BoxShadow(blurRadius: 3, color: Colors.black26)]),
                            child: Text(p.title!, style: theme.textTheme.labelSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                        Icon(Icons.location_on, size: 36, color: _color(p.kind)),
                      ]),
              ),
          ]),
        ],
      ),
      Positioned(
        right: 4,
        bottom: 4,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          color: Colors.white.withAlpha(200),
          child: const Text('© OpenStreetMap contributors', style: TextStyle(fontSize: 10, color: Colors.black87)),
        ),
      ),
      if (widget.showCenterPin)
        const IgnorePointer(
          child: Center(child: Padding(padding: EdgeInsets.only(bottom: 36), child: Icon(Icons.location_on, size: 44, color: SwiftColors.danger))),
        ),
    ]);
  }
}
