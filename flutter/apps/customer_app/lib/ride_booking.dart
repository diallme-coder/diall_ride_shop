import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

import 'booking_widgets.dart';
import 'tracking.dart';

class RideBookingScreen extends StatefulWidget {
  const RideBookingScreen({super.key});

  @override
  State<RideBookingScreen> createState() => _RideBookingScreenState();
}

class _RideBookingScreenState extends State<RideBookingScreen> {
  Place? _pickup;
  Place? _dropoff;
  Quote? _quote;
  String? _vehicleClass;
  bool _quoting = false;
  bool _requesting = false;
  String? _quoteError;
  List<Place> _saved = const [];
  final _extras = BookingExtras();

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    _saved = await loadSavedPlaces(context);
    final here = await DeviceLocation.current();
    if (here == null || !mounted || _pickup != null) return;
    try {
      final data = asMap(await SwiftScope.of(context).api.get('/maps/reverse', query: {'lat': here.lat, 'lng': here.lng}));
      setState(() => _pickup = Place(address: '${data['address']}', lat: here.lat, lng: here.lng));
    } catch (_) {
      setState(() => _pickup = Place(address: 'Current location', lat: here.lat, lng: here.lng));
    }
  }

  Future<void> _choose(bool pickup) async {
    final place = await pickPlace(context, title: pickup ? 'Pickup' : 'Where to?', near: _pickup?.point, saved: _saved);
    if (place == null) return;
    setState(() {
      if (pickup) {
        _pickup = place;
      } else {
        _dropoff = place;
      }
    });
    _requote();
  }

  Future<void> _requote() async {
    if (_pickup == null || _dropoff == null) return;
    setState(() {
      _quoting = true;
      _quoteError = null;
    });
    try {
      final q = Quote(asMap(await SwiftScope.of(context).api.post('/quotes', {
        'type': 'ride',
        'pickup': _pickup!.toJson(),
        'dropoff': _dropoff!.toJson(),
      })));
      setState(() {
        _quote = q;
        if (!q.options.any((o) => o.vehicleClass == _vehicleClass)) _vehicleClass = q.options.isEmpty ? null : q.options.first.vehicleClass;
      });
    } on ApiException catch (e) {
      setState(() {
        _quote = null;
        _quoteError = e.message;
      });
    } finally {
      if (mounted) setState(() => _quoting = false);
    }
  }

  QuoteOption? get _selected => _quote?.options.where((o) => o.vehicleClass == _vehicleClass).firstOrNull;

  Future<void> _request() async {
    final option = _selected;
    if (option == null) return;
    setState(() => _requesting = true);
    final scope = SwiftScope.of(context);
    try {
      final job = Job(asMap(await scope.api.post('/jobs', {
        'type': 'ride',
        'pickup': _pickup!.toJson(),
        'dropoff': _dropoff!.toJson(),
        'vehicleClass': option.vehicleClass,
        ..._extras.toJson(asInt(scope.session.rewardsInfo['points'])),
      })));
      unawaitedRefresh(scope.session);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => TrackingScreen(jobId: job.id)));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _requesting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quote = _quote;
    final route = quote?.polyline == null ? const <GeoPoint>[] : decodePolyline(quote!.polyline!);
    final selected = _selected;
    final payable = selected == null ? 0 : (selected.totalCents - _extras.promoDiscountCents).clamp(0, 1 << 31).toInt();

    return Scaffold(
      appBar: AppBar(title: const Text('Book a ride')),
      body: LayoutBuilder(builder: (context, c) {
        final map = SwiftMap(pins: [
          if (_pickup != null) MapPin(id: 'pickup', point: _pickup!.point, kind: PinKind.pickup, title: 'Pickup'),
          if (_dropoff != null) MapPin(id: 'dropoff', point: _dropoff!.point, kind: PinKind.dropoff, title: 'Drop-off'),
        ], route: route);
        final panel = ListView(padding: const EdgeInsets.all(16), children: [
          RouteFields(from: _pickup, to: _dropoff, onFrom: () => _choose(true), onTo: () => _choose(false)),
          const SizedBox(height: 12),
          if (_quoting) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
          if (_quoteError != null) SectionCard(child: Text(_quoteError!, style: TextStyle(color: theme.colorScheme.error))),
          if (quote != null && !_quoting) ...[
            Text('${distanceLabel(quote.distanceM)} · about ${durationLabel(quote.durationS)}', style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            for (final o in quote.options)
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: o.vehicleClass == _vehicleClass ? theme.colorScheme.primary : theme.colorScheme.outlineVariant, width: 2),
                ),
                child: ListTile(
                  onTap: () => setState(() => _vehicleClass = o.vehicleClass),
                  leading: Icon(o.vehicleClass == 'xl' ? Icons.airport_shuttle_outlined : Icons.directions_car_outlined, size: 32),
                  title: Text(vehicleLabel(o.vehicleClass), style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(vehicleBlurb(o.vehicleClass) + (o.surge > 1 ? ' · ${o.surge}× busy pricing' : '')),
                  trailing: Text(money(o.totalCents, quote.currency), style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                ),
              ),
            const SizedBox(height: 8),
            BookingExtrasCard(
              extras: _extras,
              jobType: 'ride',
              subtotalCents: selected?.totalCents ?? 0,
              onChanged: () => setState(() {}),
            ),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(padding: const EdgeInsets.all(18)),
              onPressed: selected == null || _requesting ? null : _request,
              child: _requesting
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text('Request ${vehicleLabel(selected?.vehicleClass ?? '')} · ${money(payable, quote.currency)}'),
            ),
          ],
          if (quote == null && !_quoting && _quoteError == null)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Choose where you are going to see prices.', textAlign: TextAlign.center),
            ),
        ]);
        if (c.maxWidth >= 900) {
          return Row(children: [SizedBox(width: 440, child: panel), Expanded(child: map)]);
        }
        return Column(children: [SizedBox(height: c.maxHeight * 0.38, child: map), Expanded(child: panel)]);
      }),
    );
  }
}

/// Refresh points / profile in the background after booking.
void unawaitedRefresh(Session session) {
  session.refreshMe().catchError((_) {});
}
