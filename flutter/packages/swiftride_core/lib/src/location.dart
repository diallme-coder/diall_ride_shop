import 'package:geolocator/geolocator.dart';

import 'models.dart';

/// Device GPS with permission handling. Returns null (never throws) when location is unavailable.
class DeviceLocation {
  static Future<bool> ensurePermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) return false;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
    return permission == LocationPermission.always || permission == LocationPermission.whileInUse;
  }

  static Future<GeoPoint?> current() async {
    try {
      if (!await ensurePermission()) return null;
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 15)),
      );
      return GeoPoint(p.latitude, p.longitude);
    } catch (_) {
      return null;
    }
  }

  /// Continuous fixes for drivers: every 10 m of movement.
  static Stream<Position> stream() => Geolocator.getPositionStream(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 10),
      );
}

/// Decode a Google encoded polyline into points.
List<GeoPoint> decodePolyline(String encoded) {
  final points = <GeoPoint>[];
  var index = 0, lat = 0, lng = 0;
  while (index < encoded.length) {
    for (var coord = 0; coord < 2; coord++) {
      var shift = 0, result = 0, b = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20 && index < encoded.length);
      final delta = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      if (coord == 0) {
        lat += delta;
      } else {
        lng += delta;
      }
    }
    points.add(GeoPoint(lat / 1e5, lng / 1e5));
  }
  return points;
}
