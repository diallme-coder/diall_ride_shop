import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

import 'booking_widgets.dart';
import 'ride_booking.dart' show unawaitedRefresh;
import 'tracking.dart';

class PackageScreen extends StatefulWidget {
  const PackageScreen({super.key});

  @override
  State<PackageScreen> createState() => _PackageScreenState();
}

class _PackageScreenState extends State<PackageScreen> {
  final _form = GlobalKey<FormState>();
  final _recipientName = TextEditingController();
  final _recipientPhone = TextEditingController();
  final _description = TextEditingController();
  final _weight = TextEditingController();
  Place? _pickup;
  Place? _dropoff;
  String _size = 'small';
  Quote? _quote;
  String? _vehicleClass;
  String? _error;
  bool _busy = false;
  List<Place> _saved = const [];
  final _extras = BookingExtras();

  static const sizes = {
    'small': ('Small', 'Fits in a backpack', Icons.mail_outline),
    'medium': ('Medium', 'Fits on a car seat', Icons.inventory_2_outlined),
    'large': ('Large', 'Needs a trunk or van', Icons.local_shipping_outlined),
  };

  @override
  void initState() {
    super.initState();
    loadSavedPlaces(context).then((p) => _saved = p);
  }

  @override
  void dispose() {
    for (final c in [_recipientName, _recipientPhone, _description, _weight]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _choose(bool pickup) async {
    final place = await pickPlace(context, title: pickup ? 'Pickup address' : 'Delivery address', near: _pickup?.point, saved: _saved);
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
      _busy = true;
      _error = null;
    });
    try {
      final q = Quote(asMap(await SwiftScope.of(context).api.post('/quotes', {
        'type': 'package',
        'pickup': _pickup!.toJson(),
        'dropoff': _dropoff!.toJson(),
      })));
      setState(() {
        _quote = q;
        _vehicleClass = _suggestedClass(q);
      });
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _suggestedClass(Quote q) {
    final want = switch (_size) { 'large' => 'van', 'medium' => 'economy', _ => 'bike' };
    return q.options.any((o) => o.vehicleClass == want) ? want : q.options.firstOrNull?.vehicleClass;
  }

  Future<void> _send() async {
    if (!_form.currentState!.validate() || _vehicleClass == null) return;
    setState(() => _busy = true);
    final scope = SwiftScope.of(context);
    try {
      final job = Job(asMap(await scope.api.post('/jobs', {
        'type': 'package',
        'pickup': _pickup!.toJson(),
        'dropoff': _dropoff!.toJson(),
        'vehicleClass': _vehicleClass,
        'package': {
          'recipientName': _recipientName.text.trim(),
          'recipientPhone': _recipientPhone.text.trim(),
          'size': _size,
          if (double.tryParse(_weight.text) != null) 'weightKg': double.parse(_weight.text),
          if (_description.text.trim().isNotEmpty) 'description': _description.text.trim(),
        },
        ..._extras.toJson(asInt(scope.session.rewardsInfo['points'])),
      })));
      unawaitedRefresh(scope.session);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => TrackingScreen(jobId: job.id)));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quote = _quote;
    final selected = quote?.options.where((o) => o.vehicleClass == _vehicleClass).firstOrNull;
    return Scaffold(
      appBar: AppBar(title: const Text('Send a package')),
      body: Form(
        key: _form,
        child: ResponsiveCenter(
          child: ListView(children: [
            RouteFields(from: _pickup, to: _dropoff, onFrom: () => _choose(true), onTo: () => _choose(false), fromLabel: 'Pickup address', toLabel: 'Delivery address'),
            const SizedBox(height: 12),
            SectionCard(
              title: 'Package size',
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (final e in sizes.entries)
                  ChoiceChip(
                    avatar: Icon(e.value.$3, size: 18),
                    label: Text('${e.value.$1} — ${e.value.$2}'),
                    selected: _size == e.key,
                    onSelected: (_) => setState(() {
                      _size = e.key;
                      if (_quote != null) _vehicleClass = _suggestedClass(_quote!);
                    }),
                  ),
              ]),
            ),
            const SizedBox(height: 12),
            SectionCard(
              title: 'Recipient',
              child: Column(children: [
                TextFormField(
                  controller: _recipientName,
                  decoration: const InputDecoration(labelText: 'Name', border: OutlineInputBorder()),
                  validator: (v) => (v ?? '').trim().length < 2 ? 'Enter the recipient’s name' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _recipientPhone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Phone', border: OutlineInputBorder()),
                  validator: (v) => RegExp(r'^\+?[0-9 ()-]{7,20}$').hasMatch((v ?? '').trim()) ? null : 'Enter a valid phone number',
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _weight,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Weight in kg (optional)', border: OutlineInputBorder()),
                  validator: (v) {
                    if ((v ?? '').trim().isEmpty) return null;
                    final w = double.tryParse(v!.trim());
                    return w == null || w <= 0 || w > 50 ? 'Up to 50 kg' : null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _description,
                  decoration: const InputDecoration(labelText: 'What’s inside? (optional)', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                Text('The recipient gets a 4-digit PIN to give the courier on delivery.', style: theme.textTheme.bodySmall),
              ]),
            ),
            const SizedBox(height: 12),
            if (_busy && quote == null) const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator())),
            if (_error != null) SectionCard(child: Text(_error!, style: TextStyle(color: theme.colorScheme.error))),
            if (quote != null) ...[
              SectionCard(
                title: 'Courier',
                child: Column(children: [
                  for (final o in quote.options)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      selected: o.vehicleClass == _vehicleClass,
                      leading: Icon(o.vehicleClass == 'bike' ? Icons.pedal_bike : o.vehicleClass == 'van' ? Icons.local_shipping : Icons.directions_car),
                      title: Text(vehicleLabel(o.vehicleClass)),
                      subtitle: Text(vehicleBlurb(o.vehicleClass)),
                      trailing: Text(money(o.totalCents, quote.currency), style: const TextStyle(fontWeight: FontWeight.w700)),
                      onTap: () => setState(() => _vehicleClass = o.vehicleClass),
                    ),
                ]),
              ),
              const SizedBox(height: 12),
              BookingExtrasCard(extras: _extras, jobType: 'package', subtotalCents: selected?.totalCents ?? 0, onChanged: () => setState(() {})),
            ],
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(padding: const EdgeInsets.all(18)),
              onPressed: selected == null || _busy ? null : _send,
              child: Text(selected == null ? 'Add both addresses to see prices' : 'Send package · ${money(selected.totalCents - _extras.promoDiscountCents)}'),
            ),
          ]),
        ),
      ),
    );
  }
}
