import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int _days = 30;

  @override
  Widget build(BuildContext context) {
    final api = SwiftScope.of(context).api;
    return Loader<(Map<String, dynamic>, Map<String, dynamic>)>(
      key: ValueKey(_days),
      load: () async {
        final results = await Future.wait([api.get('/admin/overview'), api.get('/admin/analytics', query: {'days': _days})]);
        return (asMap(results[0]), asMap(results[1]));
      },
      builder: (context, data, reload) {
        final (o, a) = data;
        final daily = asMapList(a['daily']);
        final labels = [for (final d in daily) '${d['day']}'.substring(5, 10)];
        Widget card(String label, String value, IconData icon, [Color? color]) =>
            SizedBox(width: 240, child: StatCard(label: label, value: value, icon: icon, color: color));
        Widget pair(Widget left, Widget right) => LayoutBuilder(
              builder: (context, c) => c.maxWidth < 900
                  ? Column(children: [left, const SizedBox(height: 16), right])
                  : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: left), const SizedBox(width: 16), Expanded(child: right)]),
            );
        return RefreshIndicator(
          onRefresh: reload,
          child: ListView(padding: const EdgeInsets.all(20), children: [
            Row(children: [
              Text('Today', style: Theme.of(context).textTheme.titleLarge),
              const Spacer(),
              IconButton(tooltip: 'Refresh', onPressed: reload, icon: const Icon(Icons.refresh)),
            ]),
            const SizedBox(height: 8),
            Wrap(spacing: 12, runSpacing: 12, children: [
              card('Jobs today', '${o['jobsToday']}', Icons.receipt_long_outlined),
              card('Completed today', '${o['completedToday']}', Icons.task_alt, SwiftColors.success),
              card('Gross bookings today', money(asInt(o['gmvTodayCents'])), Icons.payments_outlined, SwiftColors.success),
              card('Active right now', '${o['activeJobs']}', Icons.directions_car_outlined, SwiftColors.info),
              card('Drivers online', '${o['onlineDrivers']}', Icons.wifi_tethering, SwiftColors.info),
              card('Drivers to review', '${o['pendingDrivers']}', Icons.pending_actions_outlined, SwiftColors.warning),
              card('Documents to review', '${o['pendingDocuments']}', Icons.description_outlined, SwiftColors.warning),
              card('Merchants to review', '${o['pendingMerchants']}', Icons.storefront_outlined, SwiftColors.warning),
              card('Customers', '${o['customers']}', Icons.people_outline),
              card('Drivers', '${o['drivers']}', Icons.badge_outlined),
              card('Live merchants', '${o['merchants']}', Icons.store_mall_directory_outlined),
              card('New users (7 days)', '${o['newUsers7d']}', Icons.person_add_alt),
              card('Gross bookings (30 days)', money(asInt(o['gmv30dCents'])), Icons.trending_up, SwiftColors.success),
              card('Avg. rating (30 days)', o['avgRating30d'] == null ? '—' : '${o['avgRating30d']}', Icons.star_outline, SwiftColors.accent),
            ]),
            const SizedBox(height: 24),
            Row(children: [
              Text('Trends', style: Theme.of(context).textTheme.titleLarge),
              const Spacer(),
              SegmentedButton<int>(
                segments: const [ButtonSegment(value: 7, label: Text('7d')), ButtonSegment(value: 30, label: Text('30d')), ButtonSegment(value: 90, label: Text('90d'))],
                selected: {_days},
                onSelectionChanged: (s) => setState(() => _days = s.first),
              ),
            ]),
            const SizedBox(height: 12),
            pair(
              SectionCard(title: 'Jobs per day', child: BarChart(values: [for (final d in daily) asInt(d['jobs'])], labels: labels)),
              SectionCard(
                title: 'Gross bookings per day',
                child: BarChart(
                  values: [for (final d in daily) asInt(d['gmvCents']) / 100],
                  labels: labels,
                  color: SwiftColors.success,
                  format: (v) => money((v * 100).round()),
                ),
              ),
            ),
            const SizedBox(height: 16),
            pair(
              SectionCard(
                title: 'By service',
                child: RankedBars(items: [
                  for (final t in asMapList(a['byType']))
                    (jobTypeLabel('${t['type']}'), asInt(t['jobs']),
                        '${asInt(t['jobs'])} jobs · ${money(asInt(t['gmvCents']))}${t['avgAssignSeconds'] == null ? '' : ' · ${t['avgAssignSeconds']}s to assign'}'),
                ]),
              ),
              SectionCard(
                title: 'Top merchants',
                child: RankedBars(color: SwiftColors.accent, items: [
                  for (final m in asMapList(a['topMerchants'])) ('${m['name']}', asInt(m['salesCents']), '${money(asInt(m['salesCents']))} · ${m['orders']} orders'),
                ]),
              ),
            ),
            const SizedBox(height: 16),
            pair(
              SectionCard(
                title: 'Demand by hour (UTC)',
                child: BarChart(
                  values: [for (var h = 0; h < 24; h++) asInt(asMapList(a['hourly']).where((x) => asInt(x['hour']) == h).firstOrNull?['jobs'])],
                  labels: [for (var h = 0; h < 24; h++) '$h'],
                  color: SwiftColors.info,
                ),
              ),
              SectionCard(
                title: 'Top cancellation reasons',
                child: RankedBars(color: SwiftColors.danger, items: [
                  for (final c in asMapList(a['cancelReasons'])) ('${c['reason']}', asInt(c['count']), '${c['count']}'),
                ]),
              ),
            ),
          ]),
        );
      },
    );
  }
}
