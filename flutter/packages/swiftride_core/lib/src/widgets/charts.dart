import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Dependency-free vertical bar chart (daily jobs, earnings, sales).
class BarChart extends StatelessWidget {
  const BarChart({super.key, required this.values, required this.labels, this.height = 180, this.color, this.format});
  final List<num> values;
  final List<String> labels;
  final double height;
  final Color? color;
  final String Function(num value)? format;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (values.isEmpty) {
      return SizedBox(height: height, child: Center(child: Text('No data yet', style: theme.textTheme.bodyMedium)));
    }
    final maxValue = values.fold<num>(0, (m, v) => math.max(m, v));
    final barColor = color ?? theme.colorScheme.primary;
    final showEvery = (labels.length / 8).ceil().clamp(1, 1000).toInt();
    return SizedBox(
      height: height,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var i = 0; i < values.length; i++)
          Expanded(
            child: Tooltip(
              message: '${labels[i]}: ${format?.call(values[i]) ?? values[i]}',
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                  Flexible(
                    child: FractionallySizedBox(
                      heightFactor: maxValue == 0 ? 0.02 : math.max(0.02, values[i] / maxValue),
                      child: Container(
                        decoration: BoxDecoration(color: barColor, borderRadius: const BorderRadius.vertical(top: Radius.circular(4))),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 14,
                    child: Text(i % showEvery == 0 ? labels[i] : '', style: theme.textTheme.labelSmall, overflow: TextOverflow.clip, maxLines: 1),
                  ),
                ]),
              ),
            ),
          ),
      ]),
    );
  }
}

/// Ranked list with proportional bars (top items, cancel reasons, demand by type).
class RankedBars extends StatelessWidget {
  const RankedBars({super.key, required this.items, this.color});
  final List<(String label, num value, String display)> items;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (items.isEmpty) return Padding(padding: const EdgeInsets.all(8), child: Text('No data yet', style: theme.textTheme.bodyMedium));
    final maxValue = items.fold<num>(0, (m, e) => math.max(m, e.$2));
    return Column(children: [
      for (final item in items)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(item.$1, overflow: TextOverflow.ellipsis)),
              Text(item.$3, style: theme.textTheme.labelLarge),
            ]),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: maxValue == 0 ? 0 : item.$2 / maxValue,
                minHeight: 8,
                color: color ?? theme.colorScheme.primary,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
              ),
            ),
          ]),
        ),
    ]);
  }
}
