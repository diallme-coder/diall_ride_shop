import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

class JobsScreen extends StatefulWidget {
  const JobsScreen({super.key});

  @override
  State<JobsScreen> createState() => _JobsScreenState();
}

class _JobsScreenState extends State<JobsScreen> {
  String _status = 'active';
  String? _type;
  String _q = '';
  int _page = 0;
  static const _pageSize = 50;

  @override
  Widget build(BuildContext context) {
    final api = SwiftScope.of(context).api;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final s in const ['active', 'completed', 'cancelled', 'searching'])
            ChoiceChip(label: Text(titleCase(s)), selected: _status == s, onSelected: (_) => setState(() {
                  _status = s;
                  _page = 0;
                })),
          const SizedBox(width: 12),
          for (final t in const ['ride', 'food', 'package'])
            FilterChip(label: Text(jobTypeLabel(t)), selected: _type == t, onSelected: (on) => setState(() {
                  _type = on ? t : null;
                  _page = 0;
                })),
          SizedBox(
            width: 260,
            child: TextField(
              decoration: const InputDecoration(isDense: true, hintText: 'Search code or customer', prefixIcon: Icon(Icons.search), border: OutlineInputBorder()),
              onSubmitted: (v) => setState(() {
                _q = v.trim();
                _page = 0;
              }),
            ),
          ),
        ]),
      ),
      Expanded(
        child: Loader<List<Job>>(
          key: ValueKey('$_status|$_type|$_q|$_page'),
          load: () async => asMapList(asMap(await api.get('/admin/jobs', query: {
                'status': _status,
                'type': _type,
                'q': _q,
                'limit': _pageSize,
                'offset': _page * _pageSize,
              }))['items'])
              .map(Job.new)
              .toList(),
          builder: (context, jobs, reload) => jobs.isEmpty && _page == 0
              ? const EmptyState(icon: Icons.inbox_outlined, title: 'No jobs match')
              : ListView(padding: const EdgeInsets.all(16), children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      showCheckboxColumn: false,
                      columns: const [
                        DataColumn(label: Text('Code')),
                        DataColumn(label: Text('Type')),
                        DataColumn(label: Text('Status')),
                        DataColumn(label: Text('Customer')),
                        DataColumn(label: Text('Driver')),
                        DataColumn(label: Text('Requested')),
                        DataColumn(label: Text('Fare'), numeric: true),
                      ],
                      rows: [
                        for (final j in jobs)
                          DataRow(
                            onSelectChanged: (_) async {
                              await showJobDetail(context, j.id);
                              reload();
                            },
                            cells: [
                              DataCell(Text(j.code)),
                              DataCell(Row(children: [Icon(jobTypeIcon(j.type), size: 18), const SizedBox(width: 6), Text(jobTypeLabel(j.type))])),
                              DataCell(StatusChip.status(j.status)),
                              DataCell(Text(j.customerName)),
                              DataCell(Text(j.driver?.name ?? '—')),
                              DataCell(Text(dateLabel(j.requestedAt))),
                              DataCell(Text(money(j.payableCents, j.currency))),
                            ],
                          ),
                      ],
                    ),
                  ),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    TextButton(onPressed: _page == 0 ? null : () => setState(() => _page--), child: const Text('Previous')),
                    Text('Page ${_page + 1}'),
                    TextButton(onPressed: jobs.length < _pageSize ? null : () => setState(() => _page++), child: const Text('Next')),
                  ]),
                ]),
        ),
      ),
    ]);
  }
}

/// Full job record with its event timeline; staff with jobs.manage can cancel it.
Future<void> showJobDetail(BuildContext context, String jobId) {
  return showDialog<void>(context: context, builder: (_) => _JobDetailDialog(jobId: jobId));
}

class _JobDetailDialog extends StatelessWidget {
  const _JobDetailDialog({required this.jobId});
  final String jobId;

  @override
  Widget build(BuildContext context) {
    final scope = SwiftScope.of(context);
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 760),
        child: Loader<Map<String, dynamic>>(
          load: () async => asMap(await scope.api.get('/admin/jobs/$jobId')),
          builder: (context, raw, reload) {
            final job = Job(raw);
            return ListView(padding: const EdgeInsets.all(24), children: [
              Row(children: [
                Icon(jobTypeIcon(job.type)),
                const SizedBox(width: 8),
                Expanded(child: Text('${jobTypeLabel(job.type)} ${job.code}', style: Theme.of(context).textTheme.titleLarge)),
                StatusChip.status(job.status),
                IconButton(tooltip: 'Close', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
              ]),
              const SizedBox(height: 12),
              InfoRow(icon: Icons.person_outline, label: 'Customer', value: '${job.customerName} ${job.customerPhone ?? ''}'),
              if (job.driver != null) InfoRow(icon: Icons.badge_outlined, label: 'Driver', value: '${job.driver!.name} · ${job.driver!.vehicle ?? ''} ${job.driver!.plate ?? ''}'),
              if (job.merchantName != null) InfoRow(icon: Icons.storefront_outlined, label: 'Merchant', value: '${job.merchantName} · ${titleCase(job.merchantOrderStatus ?? '')}'),
              InfoRow(icon: Icons.trip_origin, label: 'Pickup', value: job.pickup.address),
              InfoRow(icon: Icons.location_on_outlined, label: 'Drop-off', value: job.dropoff.address),
              InfoRow(icon: Icons.straighten, label: 'Route', value: '${distanceLabel(job.distanceM)} · ${durationLabel(job.durationS)}'),
              InfoRow(icon: Icons.receipt_outlined, label: 'Fare', value: '${money(job.estimateCents)} estimate · ${money(job.discountCents)} discount · surge ${job.surge}×'),
              InfoRow(icon: Icons.payments_outlined, label: 'Payment', value: '${titleCase(job.paymentMethod)} · ${titleCase('${asMap(raw['payment'])['status']}')}'),
              if (job.cancelReason != null) InfoRow(icon: Icons.cancel_outlined, label: 'Cancelled', value: job.cancelReason!),
              const SizedBox(height: 16),
              Text('Timeline', style: Theme.of(context).textTheme.titleMedium),
              for (final e in asMapList(raw['events']))
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.circle, size: 10),
                  title: Text(titleCase('${e['status']}')),
                  subtitle: Text('${dateLabel(asDate(e['created_at']))}${e['actor'] == null ? '' : ' · ${e['actor']}'}'),
                ),
              if (job.isActive && scope.session.can('jobs.manage')) ...[
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                  icon: const Icon(Icons.cancel_outlined),
                  label: const Text('Cancel this job'),
                  onPressed: () async {
                    final reason = await promptText(context, title: 'Cancel ${job.code}', label: 'Reason (shown to the customer)', minLength: 2, confirmLabel: 'Cancel job');
                    if (reason == null) return;
                    try {
                      await scope.api.post('/admin/jobs/${job.id}/cancel', {'reason': reason});
                      await reload();
                    } catch (e) {
                      if (context.mounted) showError(context, e);
                    }
                  },
                ),
              ],
            ]);
          },
        ),
      ),
    );
  }
}
