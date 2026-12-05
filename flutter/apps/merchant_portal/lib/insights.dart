import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

class InsightsScreen extends StatefulWidget {
  const InsightsScreen({super.key});

  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  int _days = 30;

  @override
  Widget build(BuildContext context) {
    final api = SwiftScope.of(context).api;
    return Loader<Map<String, dynamic>>(
      key: ValueKey(_days),
      load: () async => asMap(await api.get('/merchant/insights', query: {'days': _days})),
      builder: (context, d, reload) {
        final daily = asMapList(d['daily']);
        final top = asMapList(d['topItems']);
        Widget stat(String label, String value, IconData icon, [Color? color]) =>
            SizedBox(width: 250, child: StatCard(label: label, value: value, icon: icon, color: color));
        return RefreshIndicator(
          onRefresh: reload,
          child: ResponsiveCenter(
            maxWidth: 1100,
            child: ListView(children: [
              Align(
                alignment: Alignment.centerLeft,
                child: SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 7, label: Text('7 days')),
                    ButtonSegment(value: 30, label: Text('30 days')),
                    ButtonSegment(value: 90, label: Text('90 days')),
                  ],
                  selected: {_days},
                  onSelectionChanged: (s) => setState(() => _days = s.first),
                ),
              ),
              const SizedBox(height: 16),
              Wrap(spacing: 12, runSpacing: 12, children: [
                stat('Sales', money(asInt(d['salesCents'])), Icons.point_of_sale, SwiftColors.success),
                stat('Your payout', money(asInt(d['payoutCents'])), Icons.account_balance_outlined),
                stat('Orders', '${asInt(d['orders'])}', Icons.receipt_long_outlined),
                stat('Cancelled', '${asInt(d['cancelled'])}', Icons.cancel_outlined, SwiftColors.danger),
                stat('Avg. prep time', d['avgPrepMin'] == null ? '—' : '${d['avgPrepMin']} min', Icons.timer_outlined),
                stat('Rating', '${asDouble(d['rating'])?.toStringAsFixed(1) ?? '—'} (${asInt(d['ratingCount'])})', Icons.star_outline, SwiftColors.accent),
              ]),
              const SizedBox(height: 16),
              SectionCard(
                title: 'Daily sales',
                child: BarChart(
                  values: [for (final x in daily) asInt(x['salesCents']) / 100],
                  labels: [for (final x in daily) '${x['day']}'.substring(5, 10)],
                  format: (v) => money((v * 100).round()),
                ),
              ),
              const SizedBox(height: 16),
              SectionCard(
                title: 'Top items',
                child: RankedBars(items: [
                  for (final t in top) ('${t['name']}', asInt(t['quantity']), '${asInt(t['quantity'])} sold · ${money(asInt(t['salesCents']))}'),
                ]),
              ),
            ]),
          ),
        );
      },
    );
  }
}
