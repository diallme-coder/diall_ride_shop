import 'dart:async';

import 'package:flutter/material.dart';

import '../api_client.dart';
import '../config.dart';
import '../location.dart';
import '../models.dart';
import '../swift_app.dart';
import 'common.dart';
import 'swift_map.dart';

/// Full-screen address chooser: search (Places API via the backend), current location,
/// saved places or a pin dropped on the map.
Future<Place?> pickPlace(BuildContext context, {required String title, GeoPoint? near, List<Place> saved = const []}) {
  return Navigator.of(context).push<Place>(
    MaterialPageRoute(fullscreenDialog: true, builder: (_) => _PlacePickerScreen(title: title, near: near, saved: saved)),
  );
}

class _PlacePickerScreen extends StatefulWidget {
  const _PlacePickerScreen({required this.title, this.near, required this.saved});
  final String title;
  final GeoPoint? near;
  final List<Place> saved;

  @override
  State<_PlacePickerScreen> createState() => _PlacePickerScreenState();
}

class _PlacePickerScreenState extends State<_PlacePickerScreen> {
  final _query = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _suggestions = const [];
  bool _searching = false;
  bool _busy = false;
  String? _notice;
  bool _mapMode = false;
  GeoPoint? _mapCenter;

  ApiClient get _api => SwiftScope.of(context).api;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    if (text.trim().length < 2) {
      setState(() => _suggestions = const []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () => _search(text.trim()));
  }

  Future<void> _search(String q) async {
    setState(() => _searching = true);
    try {
      final data = await _api.get('/maps/autocomplete', query: {'q': q, 'lat': widget.near?.lat, 'lng': widget.near?.lng});
      if (!mounted || _query.text.trim() != q) return;
      setState(() {
        _suggestions = asMapList(asMap(data)['items']);
        _notice = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _notice = e.status == 503 ? "Address search isn't set up yet. Use your location or drop a pin on the map." : e.message);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _choose(Future<Place> Function() resolve) async {
    setState(() => _busy = true);
    try {
      final place = await resolve();
      if (mounted) Navigator.pop(context, place);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Place> _placeFromSuggestion(Map<String, dynamic> s) async {
    final data = asMap(await _api.get('/maps/place/${Uri.encodeComponent('${s['placeId']}')}'));
    return Place(address: '${data['address'] ?? s['description']}', lat: asDouble(data['lat']) ?? 0, lng: asDouble(data['lng']) ?? 0);
  }

  Future<Place> _placeFromPoint(GeoPoint p, String fallback) async {
    try {
      final data = asMap(await _api.get('/maps/reverse', query: {'lat': p.lat, 'lng': p.lng}));
      return Place(address: '${data['address']}', lat: p.lat, lng: p.lng);
    } catch (_) {
      return Place(address: fallback, lat: p.lat, lng: p.lng);
    }
  }

  Future<Place> _currentLocation() async {
    final p = await DeviceLocation.current();
    if (p == null) throw ApiException(0, 'Turn on location access to use your current location.');
    return _placeFromPoint(p, 'Current location');
  }

  @override
  Widget build(BuildContext context) {
    if (_mapMode) {
      final start = widget.near ?? const GeoPoint(AppConfig.defaultLat, AppConfig.defaultLng);
      return Scaffold(
        appBar: AppBar(title: const Text('Move the map to the spot')),
        body: Stack(children: [
          SwiftMap(center: start, zoom: 16, showCenterPin: true, onCenterChanged: (c) => _mapCenter = c),
          Positioned(
            left: 16,
            right: 16,
            bottom: 24,
            child: SafeArea(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(padding: const EdgeInsets.all(16)),
                onPressed: _busy
                    ? null
                    : () {
                        final p = _mapCenter ?? start;
                        _choose(() => _placeFromPoint(p, 'Pinned location (${p.lat.toStringAsFixed(5)}, ${p.lng.toStringAsFixed(5)})'));
                      },
                icon: const Icon(Icons.check),
                label: const Text('Use this spot'),
              ),
            ),
          ),
        ]),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ResponsiveCenter(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(children: [
          TextField(
            controller: _query,
            autofocus: true,
            onChanged: _onChanged,
            decoration: InputDecoration(
              hintText: 'Search for an address or place',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _searching ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))) : null,
              border: const OutlineInputBorder(),
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_notice != null)
            Padding(padding: const EdgeInsets.only(top: 12), child: Text(_notice!, style: Theme.of(context).textTheme.bodyMedium)),
          const SizedBox(height: 8),
          Expanded(
            child: ListView(children: [
              for (final s in _suggestions)
                ListTile(
                  leading: const Icon(Icons.place_outlined),
                  title: Text('${s['mainText'] ?? s['description']}'),
                  subtitle: Text('${s['secondaryText'] ?? ''}'),
                  onTap: _busy ? null : () => _choose(() => _placeFromSuggestion(s)),
                ),
              if (_suggestions.isEmpty) ...[
                ListTile(
                  leading: const Icon(Icons.my_location),
                  title: const Text('Use my current location'),
                  onTap: _busy ? null : () => _choose(_currentLocation),
                ),
                if (AppConfig.mapsEnabled)
                  ListTile(
                    leading: const Icon(Icons.push_pin_outlined),
                    title: const Text('Choose on the map'),
                    onTap: () => setState(() => _mapMode = true),
                  ),
                for (final p in widget.saved)
                  ListTile(
                    leading: Icon(p.label?.toLowerCase() == 'home' ? Icons.home_outlined : p.label?.toLowerCase() == 'work' ? Icons.work_outline : Icons.bookmark_outline),
                    title: Text(p.label ?? p.address),
                    subtitle: Text(p.address),
                    onTap: () => Navigator.pop(context, p),
                  ),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}
