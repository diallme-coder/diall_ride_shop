/// Build-time configuration, set with --dart-define:
///   flutter run --dart-define=API_URL=https://swiftride-api.onrender.com
///   flutter build web --dart-define=MAPS_ENABLED=false   (no Google Maps key for web yet)
class AppConfig {
  static const String apiUrl = String.fromEnvironment('API_URL', defaultValue: 'http://localhost:4000');
  static const bool mapsEnabled = bool.fromEnvironment('MAPS_ENABLED', defaultValue: true);

  static String get apiBase => '$apiUrl/api/v1';

  /// Default map centre (Kaloum, Conakry) until the device location is known.
  static const double defaultLat = 9.5092; // Kaloum, Conakry
  static const double defaultLng = -13.7122;
}
