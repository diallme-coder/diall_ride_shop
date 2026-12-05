import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

/// Super Admin Panel: roles & permissions, staff accounts, service zones, platform settings.
class SuperAdminScreen extends StatelessWidget {
  const SuperAdminScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final session = SwiftScope.of(context).session;
    final tabs = [
      if (session.can('roles.manage')) ('Roles & permissions', Icons.admin_panel_settings_outlined, const _RolesTab()),
      if (session.can('staff.manage')) ('Staff', Icons.groups_outlined, const _StaffTab()),
      if (session.can('zones.manage')) ('Service zones', Icons.map_outlined, const _ZonesTab()),
      if (session.can('settings.manage')) ('Platform settings', Icons.tune, const _SettingsTab()),
    ];
    return DefaultTabController(
      length: tabs.length,
      child: Column(children: [
        TabBar(isScrollable: true, tabs: [for (final t in tabs) Tab(text: t.$1, icon: Icon(t.$2))]),
        Expanded(child: TabBarView(children: [for (final t in tabs) t.$3])),
      ]),
    );
  }
}

// ----- Roles & permissions matrix ---------------------------------------------------
class _RolesTab extends StatefulWidget {
  const _RolesTab();

  @override
  State<_RolesTab> createState() => _RolesTabState();
}

class _RolesTabState extends State<_RolesTab> {
  List<Map<String, dynamic>> _permissions = const [];
  List<Map<String, dynamic>> _roles = const [];
  final Map<String, Set<String>> _edits = {};
  bool _loading = true;
  String? _saving;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final api = SwiftScope.of(context).api;
    try {
      final results = await Future.wait([api.get('/super/permissions'), api.get('/super/roles')]);
      setState(() {
        _permissions = asMapList(asMap(results[0])['items']);
        _roles = asMapList(asMap(results[1])['items']);
        _edits
          ..clear()
          ..addAll({for (final r in _roles) '${r['key']}': (r['permissions'] as List).map((e) => '$e').toSet()});
        _loading = false;
      });
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  bool _has(String role, String perm) {
    final g = _edits[role] ?? {};
    return g.contains('*') || g.contains(perm) || g.any((x) => x.endsWith('.*') && perm.startsWith(x.substring(0, x.length - 1)));
  }

  bool _dirty(Map<String, dynamic> role) {
    final original = (role['permissions'] as List).map((e) => '$e').toSet();
    final now = _edits['${role['key']}'] ?? {};
    return original.length != now.length || !original.containsAll(now);
  }

  Future<void> _save(Map<String, dynamic> role) async {
    final key = '${role['key']}';
    setState(() => _saving = key);
    try {
      await SwiftScope.of(context).api.put('/super/roles/$key/permissions', {'permissions': _edits[key]!.toList()});
      if (mounted) showMessage(context, '${role['name']} updated');
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = null);
    }
  }

  Future<void> _createRole() async {
    final name = await promptText(context, title: 'New role', label: 'Role name (e.g. Support Agent)', minLength: 2, confirmLabel: 'Create');
    if (name == null || !mounted) return;
    final key = name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
    try {
      await SwiftScope.of(context).api.post('/super/roles', {'key': key.isEmpty ? 'custom_role' : key, 'name': name, 'permissions': <String>[]});
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _deleteRole(Map<String, dynamic> role) async {
    if (!await confirm(context, title: 'Delete ${role['name']}?', message: 'Only roles with no users can be deleted.', confirmLabel: 'Delete', destructive: true)) return;
    if (!mounted) return;
    try {
      await SwiftScope.of(context).api.delete('/super/roles/${role['key']}');
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingView();
    final theme = Theme.of(context);
    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        const Expanded(child: Text('Tick what each role may do. Super Admin always has every permission. Changes apply within a minute.')),
        FilledButton.tonalIcon(onPressed: _createRole, icon: const Icon(Icons.add), label: const Text('New role')),
      ]),
      const SizedBox(height: 12),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columnSpacing: 18,
          columns: [
            const DataColumn(label: Text('Permission')),
            for (final r in _roles)
              DataColumn(
                label: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text('${r['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text('${r['userCount']} users', style: theme.textTheme.labelSmall),
                ]),
              ),
          ],
          rows: [
            for (final p in _permissions)
              DataRow(cells: [
                DataCell(Tooltip(message: '${p['description']}', child: Text('${p['key']}'))),
                for (final r in _roles)
                  DataCell(Checkbox(
                    value: _has('${r['key']}', '${p['key']}'),
                    onChanged: r['key'] == 'super_admin'
                        ? null
                        : (v) => setState(() {
                              final set = _edits['${r['key']}']!;
                              if (v == true) {
                                set.add('${p['key']}');
                              } else {
                                set.remove('${p['key']}');
                                // Turning one permission off expands a wildcard into its remaining members.
                                final prefix = '${p['key']}'.split('.').first;
                                if (set.remove('$prefix.*')) {
                                  set.addAll(_permissions.map((x) => '${x['key']}').where((k) => k.startsWith('$prefix.') && k != p['key']));
                                }
                              }
                            }),
                  )),
              ]),
            DataRow(cells: [
              const DataCell(Text('')),
              for (final r in _roles)
                DataCell(r['key'] == 'super_admin'
                    ? const Text('Locked')
                    : Row(mainAxisSize: MainAxisSize.min, children: [
                        FilledButton(
                          onPressed: _dirty(r) && _saving == null ? () => _save(r) : null,
                          child: _saving == r['key'] ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Save'),
                        ),
                        if (r['isSystem'] != true) IconButton(tooltip: 'Delete role', onPressed: () => _deleteRole(r), icon: const Icon(Icons.delete_outline)),
                      ])),
            ]),
          ],
        ),
      ),
    ]);
  }
}

// ----- Staff accounts ------------------------------------------------------------------
class _StaffTab extends StatelessWidget {
  const _StaffTab();

  @override
  Widget build(BuildContext context) {
    final scope = SwiftScope.of(context);
    return Loader<(List<Map<String, dynamic>>, List<String>)>(
      load: () async {
        final staff = asMapList(asMap(await scope.api.get('/super/staff'))['items']);
        var roles = const ['admin', 'manager'];
        if (scope.session.can('roles.manage')) {
          roles = asMapList(asMap(await scope.api.get('/super/roles'))['items'])
              .map((r) => '${r['key']}')
              .where((k) => !['customer', 'driver', 'merchant'].contains(k))
              .toList();
        }
        return (staff, roles);
      },
      builder: (context, data, reload) {
        final (staff, roles) = data;
        return Scaffold(
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () async {
              if (await showDialog<bool>(context: context, builder: (_) => _StaffDialog(roles: roles)) == true) await reload();
            },
            icon: const Icon(Icons.person_add_alt),
            label: const Text('Add staff'),
          ),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            for (final u in staff)
              Card(
                child: ListTile(
                  leading: CircleAvatar(child: Text('${u['fullName']}'.isEmpty ? '?' : '${u['fullName']}'[0])),
                  title: Text('${u['fullName']}'),
                  subtitle: Text('${u['email'] ?? ''} · last sign-in ${dateLabel(asDate(u['lastLoginAt'])).isEmpty ? 'never' : dateLabel(asDate(u['lastLoginAt']))}'),
                  trailing: u['id'] == scope.session.user?.id
                      ? Chip(label: Text('${titleCase('${u['role']}')} (you)'))
                      : PopupMenuButton<String>(
                          tooltip: 'Change role',
                          onSelected: (role) async {
                            try {
                              await scope.api.patch('/super/staff/${u['id']}', {'role': role});
                              await reload();
                            } catch (e) {
                              if (context.mounted) showError(context, e);
                            }
                          },
                          itemBuilder: (_) => [for (final r in roles) PopupMenuItem(value: r, child: Text('Make ${titleCase(r)}'))],
                          child: Chip(label: Text(titleCase('${u['role']}')), avatar: const Icon(Icons.arrow_drop_down)),
                        ),
                ),
              ),
            const SizedBox(height: 72),
          ]),
        );
      },
    );
  }
}

class _StaffDialog extends StatefulWidget {
  const _StaffDialog({required this.roles});
  final List<String> roles;

  @override
  State<_StaffDialog> createState() => _StaffDialogState();
}

class _StaffDialogState extends State<_StaffDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  late String _role = widget.roles.contains('manager') ? 'manager' : widget.roles.first;
  bool _busy = false;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await SwiftScope.of(context).api.post('/super/staff', {
        'fullName': _name.text.trim(),
        'email': _email.text.trim(),
        'password': _password.text,
        'role': _role,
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
      title: const Text('Add staff member'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _form,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextFormField(controller: _name, decoration: const InputDecoration(labelText: 'Full name'), validator: (v) => (v ?? '').trim().length < 2 ? 'Required' : null),
            TextFormField(
              controller: _email,
              decoration: const InputDecoration(labelText: 'Work email'),
              validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim()) ? null : 'Enter a valid email',
            ),
            TextFormField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Temporary password', helperText: 'At least 12 characters; share it securely'),
              validator: (v) => (v ?? '').length < 12 ? 'At least 12 characters' : null,
            ),
            const SizedBox(height: 16),
            const Text('Role'),
            Wrap(spacing: 8, children: [
              for (final r in widget.roles) ChoiceChip(label: Text(titleCase(r)), selected: _role == r, onSelected: (_) => setState(() => _role = r)),
            ]),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: _busy ? null : _save, child: const Text('Create account')),
      ],
    );
  }
}

// ----- Service zones -----------------------------------------------------------------
class _ZonesTab extends StatelessWidget {
  const _ZonesTab();

  @override
  Widget build(BuildContext context) {
    final api = SwiftScope.of(context).api;
    return Loader<List<Map<String, dynamic>>>(
      load: () async => asMapList(asMap(await api.get('/super/zones'))['items']),
      builder: (context, zones, reload) => Scaffold(
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () async {
            if (await showDialog<bool>(context: context, builder: (_) => const _ZoneDialog()) == true) await reload();
          },
          icon: const Icon(Icons.add_location_alt_outlined),
          label: const Text('New zone'),
        ),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          const Text('Customers can only book when pickup and drop-off are inside an active zone. '
              'After adding a zone, add its fares under Pricing.'),
          const SizedBox(height: 12),
          for (final z in zones)
            Card(
              child: SwitchListTile(
                secondary: const Icon(Icons.map_outlined),
                title: Text('${z['name']}'),
                subtitle: Text('${z['city']} · ${z['currency']} · ${z['timezone']}'),
                value: z['isActive'] == true,
                onChanged: (v) async {
                  try {
                    await api.patch('/super/zones/${z['id']}', {'isActive': v});
                    await reload();
                  } catch (e) {
                    if (context.mounted) showError(context, e);
                  }
                },
              ),
            ),
        ]),
      ),
    );
  }
}

class _ZoneDialog extends StatefulWidget {
  const _ZoneDialog();

  @override
  State<_ZoneDialog> createState() => _ZoneDialogState();
}

class _ZoneDialogState extends State<_ZoneDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _city = TextEditingController();
  final _currency = TextEditingController(text: 'USD');
  final _timezone = TextEditingController(text: 'America/New_York');
  final _points = TextEditingController();
  bool _busy = false;

  /// One "lat, lng" per line; the ring is closed automatically. Returned as [lng, lat] pairs for the API.
  List<List<double>>? _ring() {
    final pts = <List<double>>[];
    for (final line in _points.text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty)) {
      final parts = line.split(RegExp(r'[,\s]+'));
      if (parts.length != 2) return null;
      final lat = double.tryParse(parts[0]);
      final lng = double.tryParse(parts[1]);
      if (lat == null || lng == null || lat.abs() > 90 || lng.abs() > 180) return null;
      pts.add([lng, lat]);
    }
    if (pts.length < 3) return null;
    if (pts.first[0] != pts.last[0] || pts.first[1] != pts.last[1]) pts.add(pts.first);
    return pts;
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await SwiftScope.of(context).api.post('/super/zones', {
        'name': _name.text.trim(),
        'city': _city.text.trim(),
        'currency': _currency.text.trim().toUpperCase(),
        'timezone': _timezone.text.trim(),
        'polygon': _ring(),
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
    String? required(String? v) => (v ?? '').trim().length < 2 ? 'Required' : null;
    return AlertDialog(
      title: const Text('New service zone'),
      content: SizedBox(
        width: 460,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextFormField(controller: _name, decoration: const InputDecoration(labelText: 'Zone name'), validator: required),
              TextFormField(controller: _city, decoration: const InputDecoration(labelText: 'City'), validator: required),
              TextFormField(controller: _currency, decoration: const InputDecoration(labelText: 'Currency (3 letters)'), validator: (v) => (v ?? '').trim().length == 3 ? null : '3 letters'),
              TextFormField(controller: _timezone, decoration: const InputDecoration(labelText: 'Time zone (IANA)'), validator: required),
              TextFormField(
                controller: _points,
                maxLines: 6,
                decoration: const InputDecoration(labelText: 'Boundary corners — one "lat, lng" per line', hintText: '40.49, -74.26\n40.49, -73.70\n40.92, -73.70\n40.92, -74.26'),
                validator: (_) => _ring() == null ? 'Enter at least 3 valid "lat, lng" lines' : null,
              ),
            ]),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: _busy ? null : _save, child: const Text('Create zone')),
      ],
    );
  }
}

// ----- Platform settings -------------------------------------------------------------
class _SettingsTab extends StatelessWidget {
  const _SettingsTab();

  static const _labels = {
    'commission': 'Commission (share kept by SwiftRide, 0–1)',
    'service_fee': 'Customer service fee on food orders',
    'dispatch': 'Dispatch',
    'rewards': 'Rewards',
    'support': 'Support contact',
  };

  @override
  Widget build(BuildContext context) {
    final api = SwiftScope.of(context).api;
    return Loader<Map<String, dynamic>>(
      load: () async => asMap(await api.get('/super/settings')),
      builder: (context, settings, reload) => ListView(padding: const EdgeInsets.all(16), children: [
        for (final entry in settings.entries) ...[
          _SettingCard(settingKey: entry.key, title: _labels[entry.key] ?? titleCase(entry.key), value: asMap(entry.value), onSaved: reload),
          const SizedBox(height: 12),
        ],
      ]),
    );
  }
}

class _SettingCard extends StatefulWidget {
  const _SettingCard({required this.settingKey, required this.title, required this.value, required this.onSaved});
  final String settingKey;
  final String title;
  final Map<String, dynamic> value;
  final Future<void> Function() onSaved;

  @override
  State<_SettingCard> createState() => _SettingCardState();
}

class _SettingCardState extends State<_SettingCard> {
  late final Map<String, TextEditingController> _c = {
    for (final e in widget.value.entries) e.key: TextEditingController(text: '${e.value}'),
  };
  bool _busy = false;

  Future<void> _save() async {
    final value = <String, Object>{};
    for (final e in _c.entries) {
      final original = widget.value[e.key];
      if (original is num) {
        final n = num.tryParse(e.value.text.trim());
        if (n == null) {
          showMessage(context, '${titleCase(e.key)} must be a number');
          return;
        }
        value[e.key] = n;
      } else {
        value[e.key] = e.value.text.trim();
      }
    }
    setState(() => _busy = true);
    try {
      await SwiftScope.of(context).api.put('/super/settings/${widget.settingKey}', {'value': value});
      if (mounted) showMessage(context, '${widget.title} saved');
      await widget.onSaved();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: widget.title,
      trailing: FilledButton.tonal(onPressed: _busy ? null : _save, child: const Text('Save')),
      child: Wrap(spacing: 12, runSpacing: 12, children: [
        for (final e in _c.entries)
          SizedBox(
            width: 220,
            child: TextField(controller: e.value, decoration: InputDecoration(labelText: titleCase(e.key), border: const OutlineInputBorder(), isDense: true)),
          ),
      ]),
    );
  }
}
