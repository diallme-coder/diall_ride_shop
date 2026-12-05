import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

/// Create the store (first run) or edit its details.
class StoreForm extends StatefulWidget {
  const StoreForm({super.key, this.existing, required this.onSaved});
  final Merchant? existing;
  final ValueChanged<Merchant> onSaved;

  @override
  State<StoreForm> createState() => _StoreFormState();
}

class _StoreFormState extends State<StoreForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.name);
  late final _description = TextEditingController(text: widget.existing?.description);
  late final _cuisines = TextEditingController(text: widget.existing?.cuisines.join(', '));
  late final _phone = TextEditingController(text: '${widget.existing?.raw['phone'] ?? ''}');
  late final _prep = TextEditingController(text: '${widget.existing?.prepTimeMin ?? 20}');
  late final _logo = TextEditingController(text: widget.existing?.logoUrl);
  late Place? _address = widget.existing == null
      ? null
      : Place(address: widget.existing!.address, lat: widget.existing!.lat, lng: widget.existing!.lng);
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_name, _description, _cuisines, _phone, _prep, _logo]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickAddress() async {
    final place = await pickPlace(context, title: 'Store address', near: _address?.point);
    if (place != null) setState(() => _address = place);
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_address == null) {
      showMessage(context, 'Choose your store address');
      return;
    }
    setState(() => _busy = true);
    final body = {
      'name': _name.text.trim(),
      if (_description.text.trim().isNotEmpty) 'description': _description.text.trim(),
      'cuisines': _cuisines.text.split(',').map((c) => c.trim()).where((c) => c.isNotEmpty).toList(),
      if (_phone.text.trim().isNotEmpty) 'phone': _phone.text.trim(),
      'address': _address!.address,
      'lat': _address!.lat,
      'lng': _address!.lng,
      'prepTimeMin': int.tryParse(_prep.text.trim()) ?? 20,
      if (_logo.text.trim().isNotEmpty) 'logoUrl': _logo.text.trim(),
    };
    try {
      final api = SwiftScope.of(context).api;
      final data = widget.existing == null ? await api.post('/merchant/store', body) : await api.patch('/merchant/store', body);
      if (!mounted) return;
      showMessage(context, widget.existing == null ? 'Store created — SwiftRide will review it shortly.' : 'Store updated');
      widget.onSaved(Merchant(asMap(data)));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    return Form(
      key: _form,
      child: ResponsiveCenter(
        child: ListView(children: [
          if (existing != null)
            SectionCard(
              child: Row(children: [
                const Icon(Icons.verified_outlined),
                const SizedBox(width: 12),
                Expanded(child: Text('Status: ${titleCase(existing.status)} · Commission ${(existing.commissionRate * 100).toStringAsFixed(0)}%')),
                StatusChip.status(existing.status),
              ]),
            )
          else
            const SectionCard(child: Text('Tell customers about your store. Once SwiftRide approves it, you can open and start taking orders.')),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Store details',
            child: Column(children: [
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Store name', border: OutlineInputBorder()),
                validator: (v) => (v ?? '').trim().length < 2 ? 'Enter your store name' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(controller: _description, maxLines: 2, decoration: const InputDecoration(labelText: 'Short description', border: OutlineInputBorder())),
              const SizedBox(height: 12),
              TextFormField(controller: _cuisines, decoration: const InputDecoration(labelText: 'Cuisines (comma separated, e.g. Pizza, Italian)', border: OutlineInputBorder())),
              const SizedBox(height: 12),
              TextFormField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone', border: OutlineInputBorder())),
              const SizedBox(height: 12),
              TextFormField(
                controller: _prep,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Usual preparation time (minutes)', border: OutlineInputBorder()),
                validator: (v) {
                  final n = int.tryParse((v ?? '').trim());
                  return n == null || n < 1 || n > 180 ? 'Between 1 and 180 minutes' : null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(controller: _logo, decoration: const InputDecoration(labelText: 'Logo image link (optional)', border: OutlineInputBorder())),
            ]),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Address',
            trailing: TextButton.icon(onPressed: _pickAddress, icon: const Icon(Icons.edit_location_alt_outlined), label: Text(_address == null ? 'Choose' : 'Change')),
            child: Text(_address?.address ?? 'No address yet — couriers pick up orders here.'),
          ),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(padding: const EdgeInsets.all(18)),
            onPressed: _busy ? null : _save,
            child: Text(existing == null ? 'Create store' : 'Save changes'),
          ),
        ]),
      ),
    );
  }
}
