import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

class MerchantsScreen extends StatefulWidget {
  const MerchantsScreen({super.key});

  @override
  State<MerchantsScreen> createState() => _MerchantsScreenState();
}

class _MerchantsScreenState extends State<MerchantsScreen> {
  String? _status = 'pending';
  String _q = '';
  int _version = 0;

  Future<void> _decide(Merchant m, String decision) async {
    final scope = SwiftScope.of(context);
    String? reason;
    double? commission;
    if (decision == 'approve') {
      final input = await promptText(context,
          title: 'Approve ${m.name}', label: 'Commission % (blank keeps ${(m.commissionRate * 100).toStringAsFixed(0)}%)', minLength: 0, confirmLabel: 'Approve');
      if (input == null) return;
      if (input.isNotEmpty) {
        final pct = double.tryParse(input);
        if (pct == null || pct < 0 || pct > 50) {
          if (mounted) showMessage(context, 'Commission must be between 0 and 50%');
          return;
        }
        commission = pct / 100;
      }
    } else {
      reason = await promptText(context, title: '${titleCase(decision)} ${m.name}', label: 'Reason (sent to the merchant)', minLength: 2, confirmLabel: titleCase(decision));
      if (reason == null) return;
    }
    try {
      await scope.api.post('/admin/merchants/${m.id}/decision', {
        'decision': decision,
        if (reason != null) 'reason': reason,
        if (commission != null) 'commissionRate': commission,
      });
      setState(() => _version++);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = SwiftScope.of(context);
    final canManage = scope.session.can('merchants.manage');
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final s in const [null, 'pending', 'approved', 'rejected', 'suspended'])
            ChoiceChip(label: Text(s == null ? 'All' : titleCase(s)), selected: _status == s, onSelected: (_) => setState(() => _status = s)),
          SizedBox(
            width: 240,
            child: TextField(
              decoration: const InputDecoration(isDense: true, hintText: 'Search by name', prefixIcon: Icon(Icons.search), border: OutlineInputBorder()),
              onSubmitted: (v) => setState(() => _q = v.trim()),
            ),
          ),
        ]),
      ),
      Expanded(
        child: Loader<List<Map<String, dynamic>>>(
          key: ValueKey('$_status|$_q|$_version'),
          load: () async => asMapList(asMap(await scope.api.get('/admin/merchants', query: {'status': _status, 'q': _q, 'limit': 100}))['items']),
          builder: (context, rows, reload) {
            if (rows.isEmpty) return const EmptyState(icon: Icons.storefront_outlined, title: 'No merchants here');
            return ListView(padding: const EdgeInsets.all(16), children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(columns: const [
                  DataColumn(label: Text('Store')),
                  DataColumn(label: Text('Owner')),
                  DataColumn(label: Text('Address')),
                  DataColumn(label: Text('Status')),
                  DataColumn(label: Text('Rating'), numeric: true),
                  DataColumn(label: Text('Commission'), numeric: true),
                  DataColumn(label: Text('')),
                ], rows: [
                  for (final raw in rows)
                    () {
                      final m = Merchant(raw);
                      final owner = asMap(raw['owner']);
                      return DataRow(cells: [
                        DataCell(Text(m.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                        DataCell(Text('${owner['name'] ?? ''}\n${owner['email'] ?? ''}')),
                        DataCell(SizedBox(width: 220, child: Text(m.address, maxLines: 2, overflow: TextOverflow.ellipsis))),
                        DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                          StatusChip.status(m.status),
                          if (m.status == 'approved') ...[const SizedBox(width: 6), StatusChip(label: m.isOpen ? 'Open' : 'Closed', color: m.isOpen ? SwiftColors.success : SwiftColors.info)],
                        ])),
                        DataCell(Text(m.ratingCount == 0 ? '—' : m.rating.toStringAsFixed(1))),
                        DataCell(Text('${(m.commissionRate * 100).toStringAsFixed(0)}%')),
                        DataCell(!canManage
                            ? const SizedBox.shrink()
                            : PopupMenuButton<String>(
                                tooltip: 'Actions',
                                onSelected: (d) => _decide(m, d),
                                itemBuilder: (_) => [
                                  if (m.status != 'approved') const PopupMenuItem(value: 'approve', child: Text('Approve')),
                                  if (m.status == 'pending') const PopupMenuItem(value: 'reject', child: Text('Reject')),
                                  if (m.status == 'approved') const PopupMenuItem(value: 'suspend', child: Text('Suspend')),
                                  if (m.status == 'approved') const PopupMenuItem(value: 'approve', child: Text('Change commission')),
                                ],
                              )),
                      ]);
                    }(),
                ]),
              ),
            ]);
          },
        ),
      ),
    ]);
  }
}
