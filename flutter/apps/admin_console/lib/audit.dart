import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

class AuditScreen extends StatefulWidget {
  const AuditScreen({super.key});

  @override
  State<AuditScreen> createState() => _AuditScreenState();
}

class _AuditScreenState extends State<AuditScreen> {
  String? _entity;
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final api = SwiftScope.of(context).api;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Wrap(spacing: 8, children: [
          for (final e in const [null, 'driver', 'driver_document', 'merchant', 'user', 'job', 'promo', 'pricing_rule', 'role', 'zone', 'setting'])
            ChoiceChip(label: Text(e == null ? 'Everything' : titleCase(e)), selected: _entity == e, onSelected: (_) => setState(() {
                  _entity = e;
                  _page = 0;
                })),
        ]),
      ),
      Expanded(
        child: Loader<List<Map<String, dynamic>>>(
          key: ValueKey('$_entity|$_page'),
          load: () async => asMapList(asMap(await api.get('/admin/audit-logs', query: {'entity': _entity, 'limit': 50, 'offset': _page * 50}))['items']),
          builder: (context, logs, _) => ListView(padding: const EdgeInsets.all(16), children: [
            if (logs.isEmpty) const EmptyState(icon: Icons.history, title: 'Nothing logged yet'),
            for (final l in logs)
              Card(
                child: ExpansionTile(
                  leading: const Icon(Icons.history_edu_outlined),
                  title: Text('${l['action']}'),
                  subtitle: Text('${l['actor'] ?? 'System'} · ${titleCase('${l['entity']}')} ${l['entity_id'] ?? ''} · ${dateLabel(asDate(l['created_at']))}'),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (l['before'] != null) SelectableText('Before: ${jsonEncode(l['before'])}'),
                    if (l['after'] != null) SelectableText('After: ${jsonEncode(l['after'])}'),
                  ],
                ),
              ),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              TextButton(onPressed: _page == 0 ? null : () => setState(() => _page--), child: const Text('Newer')),
              TextButton(onPressed: logs.length < 50 ? null : () => setState(() => _page++), child: const Text('Older')),
            ]),
          ]),
        ),
      ),
    ]);
  }
}
