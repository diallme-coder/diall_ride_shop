import 'dart:async';

import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

/// Live kitchen board: New → Preparing → Ready → Out for delivery.
class OrdersBoard extends StatefulWidget {
  const OrdersBoard({super.key});

  @override
  State<OrdersBoard> createState() => _OrdersBoardState();
}

class _OrdersBoardState extends State<OrdersBoard> {
  List<Job>? _orders;
  Object? _error;
  StreamSubscription<Map<String, dynamic>>? _sub;
  Timer? _poll;
  final Set<String> _busy = {};

  static const columns = [
    ('New', ['placed'], Icons.fiber_new_outlined),
    ('Preparing', ['accepted', 'preparing'], Icons.soup_kitchen_outlined),
    ('Ready for pickup', ['ready'], Icons.shopping_bag_outlined),
    ('Out for delivery', ['picked_up'], Icons.delivery_dining_outlined),
  ];

  @override
  void initState() {
    super.initState();
    _load();
    _sub = SwiftScope.of(context).realtime.on('merchant:order').listen((data) {
      final job = Job(data);
      if (!mounted) return;
      final isNew = !(_orders ?? const []).any((o) => o.id == job.id);
      setState(() {
        final list = [...?_orders]..removeWhere((o) => o.id == job.id);
        if (job.isActive) list.insert(0, job);
        _orders = list;
      });
      if (isNew && job.merchantOrderStatus == 'placed') showMessage(context, 'New order ${job.code} from ${job.customerName}');
    });
    _poll = Timer.periodic(const Duration(seconds: 30), (_) => _load());
  }

  @override
  void dispose() {
    _sub?.cancel();
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = asMap(await SwiftScope.of(context).api.get('/merchant/orders', query: {'scope': 'active'}));
      if (mounted) {
        setState(() {
          _orders = asMapList(data['items']).map(Job.new).toList();
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _act(Job job, String action, [Map<String, dynamic> body = const {}]) async {
    setState(() => _busy.add(job.id));
    try {
      final updated = Job(asMap(await SwiftScope.of(context).api.post('/merchant/orders/${job.id}/$action', body)));
      setState(() {
        final list = [...?_orders]..removeWhere((o) => o.id == job.id);
        if (updated.isActive) list.insert(0, updated);
        _orders = list;
      });
    } catch (e) {
      if (mounted) showError(context, e);
      _load();
    } finally {
      if (mounted) setState(() => _busy.remove(job.id));
    }
  }

  Future<void> _accept(Job job) async {
    final eta = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Ready in about…'),
        children: [
          for (final m in const [10, 15, 20, 30, 45])
            SimpleDialogOption(onPressed: () => Navigator.pop(context, m), child: Text('$m minutes')),
        ],
      ),
    );
    if (eta != null) await _act(job, 'accept', {'prepEtaMin': eta});
  }

  Future<void> _reject(Job job) async {
    final reason = await promptText(context, title: 'Reject order ${job.code}', label: 'Reason the customer will see', minLength: 2, confirmLabel: 'Reject');
    if (reason != null) await _act(job, 'reject', {'reason': reason});
  }

  @override
  Widget build(BuildContext context) {
    final orders = _orders;
    if (orders == null) return _error != null ? ErrorView(error: _error!, onRetry: _load) : const LoadingView();
    List<Job> inColumn(List<String> statuses) => orders.where((o) => statuses.contains(o.merchantOrderStatus ?? 'placed')).toList();

    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < 900) {
        return DefaultTabController(
          length: columns.length,
          child: Column(children: [
            TabBar(isScrollable: true, tabs: [for (final col in columns) Tab(text: '${col.$1} (${inColumn(col.$2).length})')]),
            Expanded(child: TabBarView(children: [for (final col in columns) _column(inColumn(col.$2), col.$1)])),
          ]),
        );
      }
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final col in columns)
            Expanded(
              child: Card(
                elevation: 0,
                color: Theme.of(context).colorScheme.surfaceContainerHighest.withAlpha(90),
                child: Column(children: [
                  ListTile(leading: Icon(col.$3), title: Text(col.$1, style: const TextStyle(fontWeight: FontWeight.w700)), trailing: Text('${inColumn(col.$2).length}')),
                  Expanded(child: _column(inColumn(col.$2), col.$1)),
                ]),
              ),
            ),
        ]),
      );
    });
  }

  Widget _column(List<Job> jobs, String name) {
    if (jobs.isEmpty) return Center(child: Text('No orders', style: Theme.of(context).textTheme.bodyMedium));
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(8), children: [for (final j in jobs) _OrderCard(job: j, busy: _busy.contains(j.id), board: this)]),
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.job, required this.busy, required this.board});
  final Job job;
  final bool busy;
  final _OrdersBoardState board;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = job.merchantOrderStatus ?? 'placed';
    final minutesAgo = job.requestedAt == null ? 0 : DateTime.now().difference(job.requestedAt!).inMinutes;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Text(job.code, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(width: 8),
            Text('· ${minutesAgo < 1 ? 'just now' : '$minutesAgo min ago'}', style: theme.textTheme.bodySmall),
            const Spacer(),
            Text(money(job.subtotalCents, job.currency), style: const TextStyle(fontWeight: FontWeight.w600)),
          ]),
          Text(job.customerName, style: theme.textTheme.bodySmall),
          const Divider(),
          for (final i in job.foodItems) Text('${i.quantity} × ${i.name}', style: theme.textTheme.bodyLarge),
          if ((job.raw['notes'] ?? '').toString().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('Note: ${job.raw['notes']}', style: theme.textTheme.bodyMedium?.copyWith(fontStyle: FontStyle.italic)),
          ],
          if (job.driver != null) ...[
            const SizedBox(height: 6),
            Text('Courier: ${job.driver!.name} · ${statusLabel(job.status, job.type)}', style: theme.textTheme.bodySmall),
          ] else if (status != 'placed')
            Padding(padding: const EdgeInsets.only(top: 6), child: Text('Finding a courier…', style: theme.textTheme.bodySmall)),
          const SizedBox(height: 10),
          if (busy) const LinearProgressIndicator(),
          if (!busy && status == 'placed')
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: () => board._reject(job), child: const Text('Reject'))),
              const SizedBox(width: 8),
              Expanded(flex: 2, child: FilledButton(onPressed: () => board._accept(job), child: const Text('Accept'))),
            ]),
          if (!busy && status == 'accepted')
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: () => board._act(job, 'preparing'), child: const Text('Start preparing'))),
              const SizedBox(width: 8),
              Expanded(child: FilledButton(onPressed: () => board._act(job, 'ready'), child: const Text('Mark ready'))),
            ]),
          if (!busy && status == 'preparing') FilledButton(onPressed: () => board._act(job, 'ready'), child: const Text('Mark ready')),
          if (status == 'ready') const StatusChip(label: 'Waiting for courier pickup', color: SwiftColors.success, icon: Icons.check),
        ]),
      ),
    );
  }
}
