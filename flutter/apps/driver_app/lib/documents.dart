import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

const _docTypes = {
  'profile_photo': ('Profile photo', true),
  'drivers_license': ('Driver’s license', true),
  'vehicle_registration': ('Vehicle registration', true),
  'insurance': ('Insurance', true),
  'tlc_license': ('TLC license (NYC)', false),
  'background_check': ('Background check', false),
};

/// Driver onboarding and profile: verification status, vehicle, documents, settings.
class DocumentsScreen extends StatelessWidget {
  const DocumentsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = SwiftScope.of(context);
    return Loader<Map<String, dynamic>>(
      load: () async => asMap(await scope.api.get('/driver/profile')),
      builder: (context, p, reload) {
        final status = '${p['verificationStatus']}';
        final docs = {for (final d in asMapList(p['documents'])) '${d['docType']}': d};
        final vehicle = p['vehicle'] == null ? null : asMap(p['vehicle']);
        return RefreshIndicator(
          onRefresh: reload,
          child: ResponsiveCenter(
            child: ListView(children: [
              SectionCard(
                child: Row(children: [
                  CircleAvatar(radius: 28, child: Text('${p['fullName']}'.isEmpty ? '?' : '${p['fullName']}'[0], style: const TextStyle(fontSize: 22))),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${p['fullName']}', style: Theme.of(context).textTheme.titleLarge),
                      Row(children: [
                        RatingStars(value: asDouble(p['rating']) ?? 5),
                        const SizedBox(width: 12),
                        Text('${asInt(p['completedJobs'])} jobs'),
                        if (p['acceptanceRate'] != null) ...[const SizedBox(width: 12), Text('${p['acceptanceRate']}% accepted')],
                      ]),
                    ]),
                  ),
                  StatusChip.status(status),
                ]),
              ),
              if (status == 'rejected' && p['rejectionReason'] != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: SectionCard(child: Text('Reviewer note: ${p['rejectionReason']}', style: TextStyle(color: Theme.of(context).colorScheme.error))),
                ),
              const SizedBox(height: 12),
              SectionCard(
                title: 'Vehicle',
                trailing: TextButton(onPressed: () => _editVehicle(context, vehicle, reload), child: Text(vehicle == null ? 'Add' : 'Change')),
                child: vehicle == null
                    ? const Text('Add the vehicle you will drive. Changing it later sends your profile back for a quick review.')
                    : Text('${vehicleLabel('${vehicle['vehicleClass']}')} · ${vehicle['color'] ?? ''} ${vehicle['make']} ${vehicle['model']} ${vehicle['year'] ?? ''} · ${vehicle['plateNumber']}'),
              ),
              const SizedBox(height: 12),
              SectionCard(
                title: 'Documents',
                child: Column(children: [
                  for (final e in _docTypes.entries)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(docs[e.key] == null ? Icons.upload_file : Icons.description_outlined),
                      title: Text(e.value.$1 + (e.value.$2 ? '' : ' (optional)')),
                      subtitle: Text(docs[e.key] == null
                          ? 'Not uploaded'
                          : [titleCase('${docs[e.key]!['status']}'), if (docs[e.key]!['notes'] != null) '${docs[e.key]!['notes']}'].join(' — ')),
                      trailing: TextButton(onPressed: () => _upload(context, e.key, e.value.$1, reload), child: Text(docs[e.key] == null ? 'Upload' : 'Replace')),
                    ),
                  const SizedBox(height: 4),
                  Text('Share each document as a link (Google Drive, Dropbox or iCloud). In-app photo upload is coming with file storage.',
                      style: Theme.of(context).textTheme.bodySmall),
                ]),
              ),
              const SizedBox(height: 12),
              SectionCard(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(children: [
                  ListTile(leading: Icon(scope.theme.icon), title: Text(scope.theme.label), onTap: scope.theme.cycle),
                  ListTile(leading: const Icon(Icons.key_outlined), title: const Text('Change password'), onTap: () => showChangePasswordDialog(context)),
                  ListTile(leading: const Icon(Icons.logout), title: const Text('Sign out'), onTap: scope.session.signOut),
                ]),
              ),
            ]),
          ),
        );
      },
    );
  }

  Future<void> _upload(BuildContext context, String type, String label, Future<void> Function() reload) async {
    final url = await promptText(context, title: label, label: 'Link to the document (https://…)', confirmLabel: 'Submit', minLength: 10);
    if (url == null || !context.mounted) return;
    if (!url.startsWith('http')) {
      showMessage(context, 'Please paste a full link starting with https://');
      return;
    }
    try {
      await SwiftScope.of(context).api.post('/driver/documents', {'docType': type, 'fileUrl': url});
      if (context.mounted) showMessage(context, '$label submitted for review');
      await reload();
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _editVehicle(BuildContext context, Map<String, dynamic>? current, Future<void> Function() reload) async {
    final saved = await showDialog<bool>(context: context, builder: (_) => _VehicleDialog(current: current));
    if (saved == true) await reload();
  }
}

class _VehicleDialog extends StatefulWidget {
  const _VehicleDialog({this.current});
  final Map<String, dynamic>? current;

  @override
  State<_VehicleDialog> createState() => _VehicleDialogState();
}

class _VehicleDialogState extends State<_VehicleDialog> {
  final _form = GlobalKey<FormState>();
  late String _class = '${widget.current?['vehicleClass'] ?? 'economy'}';
  late final _make = TextEditingController(text: widget.current?['make'] as String?);
  late final _model = TextEditingController(text: widget.current?['model'] as String?);
  late final _year = TextEditingController(text: widget.current?['year']?.toString());
  late final _color = TextEditingController(text: widget.current?['color'] as String?);
  late final _plate = TextEditingController(text: widget.current?['plateNumber'] as String?);
  bool _busy = false;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await SwiftScope.of(context).api.put('/driver/vehicle', {
        'vehicleClass': _class,
        'make': _make.text.trim(),
        'model': _model.text.trim(),
        if (int.tryParse(_year.text.trim()) != null) 'year': int.parse(_year.text.trim()),
        if (_color.text.trim().isNotEmpty) 'color': _color.text.trim(),
        'plateNumber': _plate.text.trim().toUpperCase(),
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
    String? required(String? v) => (v ?? '').trim().isEmpty ? 'Required' : null;
    return AlertDialog(
      title: const Text('Your vehicle'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Wrap(spacing: 8, children: [
                for (final c in const ['bike', 'economy', 'comfort', 'xl', 'van'])
                  ChoiceChip(label: Text(vehicleLabel(c)), selected: _class == c, onSelected: (_) => setState(() => _class = c)),
              ]),
              const SizedBox(height: 12),
              TextFormField(controller: _make, decoration: const InputDecoration(labelText: 'Make (e.g. Toyota)'), validator: required),
              TextFormField(controller: _model, decoration: const InputDecoration(labelText: 'Model (e.g. Camry)'), validator: required),
              TextFormField(
                controller: _year,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Year'),
                validator: (v) {
                  if ((v ?? '').trim().isEmpty) return null;
                  final y = int.tryParse(v!.trim());
                  return y == null || y < 1990 || y > DateTime.now().year + 1 ? 'Enter a valid year' : null;
                },
              ),
              TextFormField(controller: _color, decoration: const InputDecoration(labelText: 'Color')),
              TextFormField(controller: _plate, decoration: const InputDecoration(labelText: 'Plate number'), validator: required),
            ]),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: _busy ? null : _save, child: const Text('Save')),
      ],
    );
  }
}
