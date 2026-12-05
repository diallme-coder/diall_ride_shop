import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

class EarningsScreen extends StatefulWidget {
  const EarningsScreen({super.key});

  @override
  State<EarningsScreen> createState() => _EarningsScreenState();
}

class _EarningsScreenState extends State<EarningsScreen> {
  int _days = 7;

  @override
  Widget build(BuildContext context) {
    final api = SwiftScope.of(context).api;
    return Loader<(Map<String, dynamic>, List<Job>)>(
      key: ValueKey(_days),
      load: () async {
        final earnings = asMap(await api.get('/driver/earnings', query: {'days': _days}));
        final jobs = asMapList(asMap(await api.get('/driver/jobs', query: {'limit': 20}))['items']).map(Job.new).toList();
        return (earnings, jobs);
      },
      builder: (context, data, reload) {
        final (earnings, jobs) = data;
        final totals = asMap(earnings['totals']);
        final daily = asMapList(earnings['daily']);
        return RefreshIndicator(
          onRefresh: reload,
          child: ResponsiveCenter(
            maxWidth: 900,
            child: ListView(children: [
              SegmentedButton<int>(
                segments: const [ButtonSegment(value: 7, label: Text('7 days')), ButtonSegment(value: 30, label: Text('30 days'))],
                selected: {_days},
                onSelectionChanged: (s) => setState(() => _days = s.first),
              ),
              const SizedBox(height: 16),
              Wrap(spacing: 12, runSpacing: 12, children: [
                SizedBox(width: 260, child: StatCard(label: 'You earned', value: money(asInt(totals['netCents'])), icon: Icons.savings_outlined, color: SwiftColors.success)),
                SizedBox(width: 260, child: StatCard(label: 'Jobs', value: '${asInt(totals['jobs'])}', icon: Icons.task_alt)),
                SizedBox(width: 260, child: StatCard(label: 'Fares collected', value: money(asInt(totals['grossCents'])), icon: Icons.receipt_long_outlined)),
              ]),
              const SizedBox(height: 16),
              SectionCard(
                title: 'Daily earnings',
                child: BarChart(
                  values: [for (final d in daily) asInt(d['netCents']) / 100],
                  labels: [for (final d in daily) '${d['day']}'.substring(5, 10)],
                  format: (v) => money((v * 100).round()),
                  color: SwiftColors.success,
                ),
              ),
              const SizedBox(height: 16),
              SectionCard(
                title: 'Recent jobs',
                child: Column(children: [
                  if (jobs.isEmpty) const Text('Your completed jobs will appear here.'),
                  for (final j in jobs)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(jobTypeIcon(j.type)),
                      title: Text(j.dropoff.address, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text('${dateLabel(j.requestedAt)} · ${j.code}'),
                      trailing: StatusChip.status(j.status),
                    ),
                ]),
              ),
            ]),
          ),
        );
      },
    );
  }
}
