import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

/// Driver verification queue and driver records.
class DriversScreen extends StatefulWidget {
  const DriversScreen({super.key});

  @override
  State<DriversScreen> createState() => _DriversScreenState();
}

class _DriversScreenState extends State<DriversScreen> {
  String _status = 'pending';
  int _version = 0;

  @override
  Widget build(BuildContext context) {
    final api = SwiftScope.of(context).api;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Align(
          alignment: Alignment.centerLeft,
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'pending', label: Text('To review'), icon: Icon(Icons.pending_actions_outlined)),
              ButtonSegment(value: 'approved', label: Text('Approved')),
              ButtonSegment(value: 'rejected', label: Text('Rejected')),
              ButtonSegment(value: 'suspended', label: Text('Suspended')),
            ],
            selected: {_status},
            onSelectionChanged: (s) => setState(() => _status = s.first),
          ),
        ),
      ),
      Expanded(
        child: Loader<List<Map<String, dynamic>>>(
          key: ValueKey('$_status-$_version'),
          load: () async => asMapList(asMap(await api.get('/admin/drivers', query: {'status': _status, 'limit': 100}))['items']),
          builder: (context, drivers, reload) {
            if (drivers.isEmpty) {
              return EmptyState(icon: Icons.verified_user_outlined, title: _status == 'pending' ? 'All caught up' : 'No ${_status} drivers');
            }
            return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: drivers.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final d = drivers[i];
                final v = asMap(d['vehicle']);
                return ListTile(
                  leading: CircleAvatar(child: Text('${d['fullName']}'.isEmpty ? '?' : '${d['fullName']}'[0])),
                  title: Text('${d['fullName']}'),
                  subtitle: Text([
                    '${d['email'] ?? d['phone'] ?? ''}',
                    v.isEmpty ? 'No vehicle yet' : '${vehicleLabel('${v['vehicleClass']}')} · ${v['make']} ${v['model']} · ${v['plateNumber']}',
                    if (asInt(d['pendingDocuments']) > 0) '${d['pendingDocuments']} document(s) to review',
                  ].join('\n')),
                  isThreeLine: true,
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (d['isOnline'] == true) const StatusChip(label: 'Online', color: SwiftColors.success),
                    const SizedBox(width: 8),
                    StatusChip.status('${d['verificationStatus']}'),
                  ]),
                  onTap: () async {
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => DriverDetailScreen(driverId: '${d['id']}')));
                    setState(() => _version++);
                  },
                );
              },
            );
          },
        ),
      ),
    ]);
  }
}

class DriverDetailScreen extends StatelessWidget {
  const DriverDetailScreen({super.key, required this.driverId});
  final String driverId;

  @override
  Widget build(BuildContext context) {
    final scope = SwiftScope.of(context);
    final canVerify = scope.session.can('drivers.verify');
    return Scaffold(
      appBar: AppBar(title: const Text('Driver')),
      body: Loader<Map<String, dynamic>>(
        load: () async => asMap(await scope.api.get('/admin/drivers/$driverId')),
        builder: (context, d, reload) {
          final status = '${d['verificationStatus']}';
          final missing = (d['missingDocuments'] as List? ?? const []).map((e) => titleCase('$e')).toList();
          final vehicle = asMap(d['vehicle']);

          Future<void> decide(String decision) async {
            String? reason;
            if (decision == 'reject' || decision == 'suspend') {
              reason = await promptText(context, title: '${titleCase(decision)} driver', label: 'Reason (sent to the driver)', minLength: 2, confirmLabel: titleCase(decision));
              if (reason == null) return;
            } else if (!await confirm(context, title: '${titleCase(decision)} ${d['fullName']}?', message: 'They will be able to go online right away.', confirmLabel: titleCase(decision))) {
              return;
            }
            try {
              await scope.api.post('/admin/drivers/$driverId/decision', {'decision': decision, if (reason != null) 'reason': reason});
              const done = {'approve': 'approved', 'reject': 'rejected', 'suspend': 'suspended', 'reinstate': 'reinstated'};
              if (context.mounted) showMessage(context, 'Driver ${done[decision]}');
              await reload();
            } catch (e) {
              if (context.mounted) showError(context, e);
            }
          }

          Future<void> reviewDoc(Map<String, dynamic> doc, String result) async {
            String? notes;
            if (result == 'rejected') {
              notes = await promptText(context, title: 'Reject ${titleCase('${doc['docType']}')}', label: 'What should the driver fix?', minLength: 2, confirmLabel: 'Reject');
              if (notes == null) return;
            }
            try {
              await scope.api.patch('/admin/documents/${doc['id']}', {'status': result, if (notes != null) 'notes': notes});
              await reload();
            } catch (e) {
              if (context.mounted) showError(context, e);
            }
          }

          return ResponsiveCenter(
            maxWidth: 900,
            child: ListView(children: [
              SectionCard(
                child: Row(children: [
                  CircleAvatar(radius: 30, child: Text('${d['fullName']}'.isEmpty ? '?' : '${d['fullName']}'[0], style: const TextStyle(fontSize: 24))),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${d['fullName']}', style: Theme.of(context).textTheme.titleLarge),
                      Text('${d['email'] ?? ''}  ${d['phone'] ?? ''}'),
                      Text('Joined ${dateLabel(asDate(d['joinedAt']))} · ${asInt(d['completedJobs'])} jobs · rating ${d['rating']}'),
                      if (d['reviewedBy'] != null) Text('Last reviewed by ${d['reviewedBy']} on ${dateLabel(asDate(d['reviewedAt']))}', style: Theme.of(context).textTheme.bodySmall),
                    ]),
                  ),
                  StatusChip.status(status),
                ]),
              ),
              if (d['rejectionReason'] != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Reason on file: ${d['rejectionReason']}')),
              const SizedBox(height: 12),
              SectionCard(
                title: 'Vehicle',
                child: Text(vehicle.isEmpty
                    ? 'No vehicle added'
                    : '${vehicleLabel('${vehicle['vehicleClass']}')} · ${vehicle['color'] ?? ''} ${vehicle['make']} ${vehicle['model']} ${vehicle['year'] ?? ''} · plate ${vehicle['plateNumber']}'),
              ),
              const SizedBox(height: 12),
              SectionCard(
                title: 'Documents',
                trailing: missing.isEmpty ? const StatusChip(label: 'All required approved', color: SwiftColors.success) : null,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (missing.isNotEmpty) Text('Still needed: ${missing.join(', ')}', style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  for (final doc in asMapList(d['documents']))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.description_outlined),
                      title: Text(titleCase('${doc['docType']}')),
                      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        SelectableText('${doc['fileUrl']}'),
                        Text('Uploaded ${dateLabel(asDate(doc['uploadedAt']))}${doc['expiresAt'] == null ? '' : ' · expires ${'${doc['expiresAt']}'.split('T').first}'}'
                            '${doc['notes'] == null ? '' : ' · ${doc['notes']}'}'),
                      ]),
                      trailing: canVerify && doc['status'] == 'pending'
                          ? Row(mainAxisSize: MainAxisSize.min, children: [
                              IconButton(tooltip: 'Reject', icon: const Icon(Icons.close, color: SwiftColors.danger), onPressed: () => reviewDoc(doc, 'rejected')),
                              IconButton(tooltip: 'Approve', icon: const Icon(Icons.check, color: SwiftColors.success), onPressed: () => reviewDoc(doc, 'approved')),
                            ])
                          : StatusChip.status('${doc['status']}'),
                    ),
                  if (asMapList(d['documents']).isEmpty) const Text('No documents uploaded yet.'),
                ]),
              ),
              const SizedBox(height: 16),
              if (canVerify)
                Wrap(spacing: 12, runSpacing: 12, children: [
                  if (status == 'pending' || status == 'rejected')
                    FilledButton.icon(onPressed: missing.isEmpty && vehicle.isNotEmpty ? () => decide('approve') : null, icon: const Icon(Icons.verified), label: const Text('Approve driver')),
                  if (status == 'pending') OutlinedButton.icon(onPressed: () => decide('reject'), icon: const Icon(Icons.block), label: const Text('Reject application')),
                  if (status == 'approved') OutlinedButton.icon(onPressed: () => decide('suspend'), icon: const Icon(Icons.pause_circle_outline), label: const Text('Suspend')),
                  if (status == 'suspended') FilledButton.icon(onPressed: () => decide('reinstate'), icon: const Icon(Icons.play_circle_outline), label: const Text('Reinstate')),
                ]),
            ]),
          );
        },
      ),
    );
  }
}
