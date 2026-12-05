import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

// ---------------------------------------------------------------------------
// Promotions
// ---------------------------------------------------------------------------
class PromotionsScreen extends StatelessWidget {
  const PromotionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = SwiftScope.of(context).api;
    return Loader<List<Map<String, dynamic>>>(
      load: () async => asMapList(asMap(await api.get('/admin/promos'))['items']),
      builder: (context, promos, reload) => Scaffold(
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () async {
            if (await showDialog<bool>(context: context, builder: (_) => const _PromoDialog()) == true) await reload();
          },
          icon: const Icon(Icons.add),
          label: const Text('New promo'),
        ),
        body: promos.isEmpty
            ? const EmptyState(icon: Icons.local_offer_outlined, title: 'No promo codes yet', message: 'Create a code like WELCOME20 to reward new customers.')
            : ListView(padding: const EdgeInsets.all(16), children: [
                for (final p in promos)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.local_offer_outlined),
                      title: Text('${p['code']}', style: const TextStyle(fontWeight: FontWeight.w700, letterSpacing: 1)),
                      subtitle: Text([
                        p['discountType'] == 'percent' ? '${p['discountValue']}% off' : '${money(asInt(p['discountValue']))} off',
                        if (p['maxDiscountCents'] != null) 'max ${money(asInt(p['maxDiscountCents']))}',
                        if (asInt(p['minOrderCents']) > 0) 'min ${money(asInt(p['minOrderCents']))}',
                        (p['jobTypes'] as List? ?? const []).map((t) => jobTypeLabel('$t')).join(', '),
                        'used ${p['timesUsed']}${p['usageLimit'] == null ? '' : ' / ${p['usageLimit']}'}',
                        if (p['validTo'] != null) 'until ${dateLabel(asDate(p['validTo']))}',
                        if (p['description'] != null) '${p['description']}',
                      ].join(' · ')),
                      trailing: Switch(
                        value: p['isActive'] == true,
                        onChanged: (v) async {
                          try {
                            await api.patch('/admin/promos/${p['id']}', {'isActive': v});
                            await reload();
                          } catch (e) {
                            if (context.mounted) showError(context, e);
                          }
                        },
                      ),
                    ),
                  ),
                const SizedBox(height: 72),
              ]),
      ),
    );
  }
}

class _PromoDialog extends StatefulWidget {
  const _PromoDialog();

  @override
  State<_PromoDialog> createState() => _PromoDialogState();
}

class _PromoDialogState extends State<_PromoDialog> {
  final _form = GlobalKey<FormState>();
  final _code = TextEditingController();
  final _description = TextEditingController();
  final _value = TextEditingController();
  final _max = TextEditingController();
  final _min = TextEditingController();
  final _limit = TextEditingController();
  final _perUser = TextEditingController(text: '1');
  final _days = TextEditingController();
  String _type = 'percent';
  final Set<String> _jobTypes = {'ride', 'food', 'package'};
  bool _busy = false;

  int? _cents(TextEditingController c) => double.tryParse(c.text.trim()) == null ? null : (double.parse(c.text.trim()) * 100).round();

  Future<void> _save() async {
    if (!_form.currentState!.validate() || _jobTypes.isEmpty) return;
    setState(() => _busy = true);
    final days = int.tryParse(_days.text.trim());
    try {
      await SwiftScope.of(context).api.post('/admin/promos', {
        'code': _code.text.trim().toUpperCase(),
        if (_description.text.trim().isNotEmpty) 'description': _description.text.trim(),
        'discountType': _type,
        'discountValue': _type == 'percent' ? int.parse(_value.text.trim()) : _cents(_value),
        if (_cents(_max) != null) 'maxDiscountCents': _cents(_max),
        'minOrderCents': _cents(_min) ?? 0,
        'jobTypes': _jobTypes.toList(),
        if (int.tryParse(_limit.text.trim()) != null) 'usageLimit': int.parse(_limit.text.trim()),
        'perUserLimit': int.tryParse(_perUser.text.trim()) ?? 1,
        if (days != null) 'validTo': DateTime.now().add(Duration(days: days)).toUtc().toIso8601String(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    String? number(String? v, {bool required = false, bool integer = false}) {
      final t = (v ?? '').trim();
      if (t.isEmpty) return required ? 'Required' : null;
      final n = integer ? int.tryParse(t) : double.tryParse(t);
      return n == null || n <= 0 ? 'Enter a positive number' : null;
    }

    return AlertDialog(
      title: const Text('New promo code'),
      content: SizedBox(
        width: 460,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextFormField(
                controller: _code,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Code (letters, numbers, - and _)'),
                validator: (v) => RegExp(r'^[A-Za-z0-9_-]{3,40}$').hasMatch((v ?? '').trim()) ? null : '3–40 letters, numbers, - or _',
              ),
              TextFormField(controller: _description, decoration: const InputDecoration(labelText: 'Description customers see')),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [ButtonSegment(value: 'percent', label: Text('Percent off')), ButtonSegment(value: 'fixed', label: Text('Amount off'))],
                selected: {_type},
                onSelectionChanged: (s) => setState(() => _type = s.first),
              ),
              TextFormField(
                controller: _value,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: _type == 'percent' ? 'Percent (1–100)' : 'Amount in \$'),
                validator: (v) {
                  final err = number(v, required: true, integer: _type == 'percent');
                  if (err != null) return err;
                  return _type == 'percent' && int.parse(v!.trim()) > 100 ? 'At most 100' : null;
                },
              ),
              if (_type == 'percent')
                TextFormField(controller: _max, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Maximum discount in \$ (optional)'), validator: number),
              TextFormField(controller: _min, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Minimum order in \$ (optional)'), validator: number),
              TextFormField(controller: _limit, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Total uses allowed (optional)'), validator: (v) => number(v, integer: true)),
              TextFormField(controller: _perUser, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Uses per customer'), validator: (v) => number(v, required: true, integer: true)),
              TextFormField(controller: _days, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Expires after how many days? (optional)'), validator: (v) => number(v, integer: true)),
              const SizedBox(height: 12),
              const Text('Applies to'),
              Wrap(spacing: 8, children: [
                for (final t in const ['ride', 'food', 'package'])
                  FilterChip(label: Text(jobTypeLabel(t)), selected: _jobTypes.contains(t), onSelected: (on) => setState(() => on ? _jobTypes.add(t) : _jobTypes.remove(t))),
              ]),
            ]),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: _busy ? null : _save, child: const Text('Create')),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Pricing
// ---------------------------------------------------------------------------
class PricingScreen extends StatelessWidget {
  const PricingScreen({super.key});

  static const _fields = [
    ('baseFareCents', 'Base fare'),
    ('perKmCents', 'Per km'),
    ('perMinuteCents', 'Per minute'),
    ('minimumFareCents', 'Minimum'),
    ('bookingFeeCents', 'Booking fee'),
  ];

  @override
  Widget build(BuildContext context) {
    final api = SwiftScope.of(context).api;
    return Loader<List<Map<String, dynamic>>>(
      load: () async => asMapList(asMap(await api.get('/admin/pricing'))['items']),
      builder: (context, rules, reload) => ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Fares are calculated as base + distance + time, multiplied by surge (capped), never below the minimum, plus the booking fee. '
            'For food, this is the delivery fee; a service fee is added from platform settings.'),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(columns: [
            const DataColumn(label: Text('Service')),
            const DataColumn(label: Text('Vehicle')),
            for (final f in _fields) DataColumn(label: Text(f.$2), numeric: true),
            const DataColumn(label: Text('Surge cap'), numeric: true),
            const DataColumn(label: Text('Active')),
            const DataColumn(label: Text('')),
          ], rows: [
            for (final r in rules)
              DataRow(cells: [
                DataCell(Text(jobTypeLabel('${r['jobType']}'))),
                DataCell(Text(vehicleLabel('${r['vehicleClass']}'))),
                for (final f in _fields) DataCell(Text(money(asInt(r[f.$1])))),
                DataCell(Text('${r['surgeCap']}×')),
                DataCell(Icon(r['isActive'] == true ? Icons.check_circle : Icons.cancel_outlined, color: r['isActive'] == true ? SwiftColors.success : SwiftColors.danger)),
                DataCell(IconButton(
                  tooltip: 'Edit',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () async {
                    if (await showDialog<bool>(context: context, builder: (_) => _RuleDialog(rule: r)) == true) await reload();
                  },
                )),
              ]),
          ]),
        ),
      ]),
    );
  }
}

class _RuleDialog extends StatefulWidget {
  const _RuleDialog({required this.rule});
  final Map<String, dynamic> rule;

  @override
  State<_RuleDialog> createState() => _RuleDialogState();
}

class _RuleDialogState extends State<_RuleDialog> {
  final _form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _c = {
    for (final f in PricingScreen._fields) f.$1: TextEditingController(text: (asInt(widget.rule[f.$1]) / 100).toStringAsFixed(2)),
    'surgeCap': TextEditingController(text: '${widget.rule['surgeCap']}'),
  };
  late bool _active = widget.rule['isActive'] == true;
  bool _busy = false;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await SwiftScope.of(context).api.patch('/admin/pricing/${widget.rule['id']}', {
        for (final f in PricingScreen._fields) f.$1: (double.parse(_c[f.$1]!.text.trim()) * 100).round(),
        'surgeCap': double.parse(_c['surgeCap']!.text.trim()),
        'isActive': _active,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('${jobTypeLabel('${widget.rule['jobType']}')} · ${vehicleLabel('${widget.rule['vehicleClass']}')}'),
      content: SizedBox(
        width: 380,
        child: Form(
          key: _form,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final f in PricingScreen._fields)
              TextFormField(
                controller: _c[f.$1],
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: '${f.$2} (\$)'),
                validator: (v) {
                  final n = double.tryParse((v ?? '').trim());
                  return n == null || n < 0 || n > 1000 ? 'Between 0 and 1000' : null;
                },
              ),
            TextFormField(
              controller: _c['surgeCap'],
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Surge cap (×)'),
              validator: (v) {
                final n = double.tryParse((v ?? '').trim());
                return n == null || n < 1 || n > 9.9 ? 'Between 1.0 and 9.9' : null;
              },
            ),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Active'), value: _active, onChanged: (v) => setState(() => _active = v)),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: _busy ? null : _save, child: const Text('Save')),
      ],
    );
  }
}
