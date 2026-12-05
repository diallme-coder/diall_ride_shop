import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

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
/// When Google Maps is not configured (MAPS_ENABLED=false) it draws a simple schematic instead.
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
    if (!AppConfig.mapsEnabled) return _SchematicMap(pins: widget.pins, showCenterPin: widget.showCenterPin);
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

/// Lightweight stand-in when Google Maps is not configured: pins placed proportionally on a grid.
class _SchematicMap extends StatelessWidget {
  const _SchematicMap({required this.pins, required this.showCenterPin});
  final List<MapPin> pins;
  final bool showCenterPin;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (context, c) {
      final lats = pins.map((p) => p.point.lat).toList();
      final lngs = pins.map((p) => p.point.lng).toList();
      double norm(double v, List<double> all) {
        if (all.length < 2) return 0.5;
        final lo = all.reduce(math.min), hi = all.reduce(math.max);
        return hi - lo < 1e-9 ? 0.5 : (v - lo) / (hi - lo);
      }

      return Container(
        color: scheme.surfaceContainerHighest.withAlpha(120),
        child: Stack(children: [
          Positioned.fill(child: CustomPaint(painter: _GridPainter(scheme.outlineVariant))),
          for (final p in pins)
            Positioned(
              left: 24 + norm(p.point.lng, lngs) * (c.maxWidth - 72),
              top: 24 + (1 - norm(p.point.lat, lats)) * (c.maxHeight - 88),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(
                  p.kind == PinKind.driver ? Icons.directions_car_filled : Icons.location_on,
                  size: 32,
                  color: switch (p.kind) {
                    PinKind.pickup => SwiftColors.success,
                    PinKind.dropoff => SwiftColors.danger,
                    PinKind.driver => SwiftColors.info,
                    PinKind.store => SwiftColors.accent,
                    PinKind.other => scheme.primary,
                  },
                ),
                if (p.title != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: scheme.surface, borderRadius: BorderRadius.circular(6)),
                    child: Text(p.title!, style: Theme.of(context).textTheme.labelSmall),
                  ),
              ]),
            ),
          Positioned(
            right: 8,
            bottom: 8,
            child: Text('Map preview — add a Google Maps key for live maps', style: Theme.of(context).textTheme.labelSmall),
          ),
          if (showCenterPin) const Center(child: Icon(Icons.location_on, size: 44, color: SwiftColors.danger)),
        ]),
      );
    });
  }
}

class _GridPainter extends CustomPainter {
  _GridPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 40) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y < size.height; y += 40) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(_GridPainter oldDelegate) => oldDelegate.color != color;
}
