import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

class UsersScreen extends StatefulWidget {
  const UsersScreen({super.key});

  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> {
  String? _role;
  String _q = '';
  int _page = 0;
  int _version = 0;
  static const _pageSize = 50;

  Future<void> _setStatus(Map<String, dynamic> u, String status) async {
    final scope = SwiftScope.of(context);
    String? reason;
    if (status == 'suspended') {
      reason = await promptText(context, title: 'Suspend ${u['fullName']}', label: 'Reason (kept in the audit log)', minLength: 2, confirmLabel: 'Suspend');
      if (reason == null) return;
    }
    try {
      await scope.api.patch('/admin/users/${u['id']}/status', {'status': status, if (reason != null) 'reason': reason});
      setState(() => _version++);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = SwiftScope.of(context);
    final canManage = scope.session.can('users.manage');
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final r in const [null, 'customer', 'driver', 'merchant', 'manager', 'admin', 'super_admin'])
            ChoiceChip(label: Text(r == null ? 'Everyone' : titleCase(r)), selected: _role == r, onSelected: (_) => setState(() {
                  _role = r;
                  _page = 0;
                })),
          SizedBox(
            width: 260,
            child: TextField(
              decoration: const InputDecoration(isDense: true, hintText: 'Name, email or phone', prefixIcon: Icon(Icons.search), border: OutlineInputBorder()),
              onSubmitted: (v) => setState(() {
                _q = v.trim();
                _page = 0;
              }),
            ),
          ),
        ]),
      ),
      Expanded(
        child: Loader<Map<String, dynamic>>(
          key: ValueKey('$_role|$_q|$_page|$_version'),
          load: () async => asMap(await scope.api.get('/admin/users', query: {'role': _role, 'q': _q, 'limit': _pageSize, 'offset': _page * _pageSize})),
          builder: (context, data, reload) {
            final users = asMapList(data['items']);
            final total = asInt(data['total']);
            if (users.isEmpty) return const EmptyState(icon: Icons.person_search_outlined, title: 'No users found');
            return ListView(padding: const EdgeInsets.all(16), children: [
              Text('$total user(s)', style: Theme.of(context).textTheme.labelLarge),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(columns: const [
                  DataColumn(label: Text('Name')),
                  DataColumn(label: Text('Role')),
                  DataColumn(label: Text('Email / phone')),
                  DataColumn(label: Text('Joined')),
                  DataColumn(label: Text('Last sign-in')),
                  DataColumn(label: Text('Status')),
                  DataColumn(label: Text('')),
                ], rows: [
                  for (final u in users)
                    DataRow(cells: [
                      DataCell(Text('${u['fullName']}')),
                      DataCell(Text(titleCase('${u['role']}'))),
                      DataCell(Text([u['email'], u['phone']].whereType<String>().join('\n'))),
                      DataCell(Text(dateLabel(asDate(u['createdAt'])))),
                      DataCell(Text(dateLabel(asDate(u['lastLoginAt'])))),
                      DataCell(StatusChip.status('${u['status']}')),
                      DataCell(!canManage || u['id'] == scope.session.user?.id
                          ? const SizedBox.shrink()
                          : u['status'] == 'active'
                              ? TextButton(onPressed: () => _setStatus(u, 'suspended'), child: const Text('Suspend'))
                              : TextButton(onPressed: () => _setStatus(u, 'active'), child: const Text('Reactivate'))),
                    ]),
                ]),
              ),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                TextButton(onPressed: _page == 0 ? null : () => setState(() => _page--), child: const Text('Previous')),
                Text('Page ${_page + 1} of ${(total / _pageSize).ceil().clamp(1, 99999)}'),
                TextButton(onPressed: (_page + 1) * _pageSize >= total ? null : () => setState(() => _page++), child: const Text('Next')),
              ]),
            ]);
          },
        ),
      ),
    ]);
  }
}
