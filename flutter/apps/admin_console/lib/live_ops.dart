import 'dart:async';

import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

import 'jobs.dart';

/// Online drivers and active jobs on one map, updated live over the 'ops' socket room.
class LiveOpsScreen extends StatefulWidget {
  const LiveOpsScreen({super.key});

  @override
  State<LiveOpsScreen> createState() => _LiveOpsScreenState();
}

class _LiveOpsScreenState extends State<LiveOpsScreen> {
  final Map<String, Map<String, dynamic>> _drivers = {};
  final Map<String, Job> _jobs = {};
  final _subs = <StreamSubscription<Map<String, dynamic>>>[];
  bool _loading = true;
  bool _live = false;
  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    final rt = SwiftScope.of(context).realtime;
    _subs
      ..add(rt.on('driver:location').listen((l) {
        final id = '${l['driverId']}';
        setState(() => _drivers[id] = {...?_drivers[id], 'id': id, 'lat': l['lat'], 'lng': l['lng'], 'heading': l['heading'], 'busy': l['busy']});
      }))
      ..add(rt.on('job:updated').listen((j) {
        final job = Job(j);
        setState(() {
          if (job.isActive) {
            _jobs[job.id] = job;
          } else {
            _jobs.remove(job.id);
          }
        });
      }));
    _load();
    rt.subscribeOps().then((r) {
      if (mounted) setState(() => _live = r?['ok'] == true);
    });
    _refresh = Timer.periodic(const Duration(seconds: 60), (_) => _load());
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _refresh?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = asMap(await SwiftScope.of(context).api.get('/admin/live'));
      if (!mounted) return;
      setState(() {
        _drivers
          ..clear()
          ..addEntries(asMapList(data['drivers']).map((d) => MapEntry('${d['id']}', d)));
        _jobs
          ..clear()
          ..addEntries(asMapList(data['jobs']).map((j) => MapEntry('${j['id']}', Job(j))));
        _loading = false;
      });
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingView(message: 'Loading live operations…');
    final busy = _drivers.values.where((d) => d['busy'] == true).length;
    final pins = [
      for (final d in _drivers.values)
        MapPin(
          id: 'd-${d['id']}',
          point: GeoPoint(asDouble(d['lat']) ?? 0, asDouble(d['lng']) ?? 0),
          kind: PinKind.driver,
          title: '${d['name'] ?? 'Driver'}${d['busy'] == true ? ' (on job)' : ''}',
          rotation: asDouble(d['heading']) ?? 0,
        ),
      for (final j in _jobs.values.where((j) => j.status == 'searching' || j.status == 'pending_merchant'))
        MapPin(id: 'j-${j.id}', point: j.pickup.point, kind: PinKind.pickup, title: '${j.code} waiting'),
    ];
    final jobsList = _jobs.values.toList()..sort((a, b) => (b.requestedAt ?? DateTime(0)).compareTo(a.requestedAt ?? DateTime(0)));
    final side = ListView(padding: const EdgeInsets.all(12), children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        StatusChip(label: _live ? 'Live' : 'Refreshing every minute', color: _live ? SwiftColors.success : SwiftColors.warning, icon: Icons.circle),
        StatusChip(label: '${_drivers.length} online · $busy busy', color: SwiftColors.info),
        StatusChip(label: '${_jobs.length} active jobs', color: SwiftColors.brand),
      ]),
      const SizedBox(height: 12),
      if (jobsList.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('No active jobs right now.')),
      for (final j in jobsList)
        Card(
          child: ListTile(
            leading: Icon(jobTypeIcon(j.type)),
            title: Text('${j.code} · ${statusLabel(j.status, j.type)}'),
            subtitle: Text('${j.customerName} → ${j.dropoff.address}', maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: Text(timeLabel(j.requestedAt)),
            onTap: () => showJobDetail(context, j.id),
          ),
        ),
    ]);
    return LayoutBuilder(builder: (context, c) {
      final map = SwiftMap(pins: pins);
      if (c.maxWidth < 900) return Column(children: [SizedBox(height: c.maxHeight * 0.5, child: map), Expanded(child: side)]);
      return Row(children: [Expanded(child: map), SizedBox(width: 400, child: side)]);
    });
  }
}
