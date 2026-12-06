import 'dart:async';

import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

import 'account.dart';
import 'food.dart';
import 'package_delivery.dart';
import 'ride_booking.dart';
import 'tracking.dart';

class CustomerHome extends StatelessWidget {
  const CustomerHome({super.key});

  @override
  Widget build(BuildContext context) {
    return AppShell(
      title: 'SwiftRide',
      actions: const [ThemeToggleButton()],
      destinations: [
        ShellDestination(icon: Icons.home_outlined, selectedIcon: Icons.home, label: 'Home', builder: (_) => const ServicesScreen()),
        ShellDestination(icon: Icons.receipt_long_outlined, selectedIcon: Icons.receipt_long, label: 'Activity', builder: (_) => const ActivityScreen()),
        ShellDestination(icon: Icons.card_giftcard_outlined, selectedIcon: Icons.card_giftcard, label: 'Rewards', builder: (_) => const RewardsScreen()),
        ShellDestination(icon: Icons.person_outline, selectedIcon: Icons.person, label: 'Account', builder: (_) => const AccountScreen()),
      ],
    );
  }
}

/// Home: active job banner, the three services, saved places.
class ServicesScreen extends StatefulWidget {
  const ServicesScreen({super.key});

  @override
  State<ServicesScreen> createState() => _ServicesScreenState();
}

class _ServicesScreenState extends State<ServicesScreen> {
  List<Job> _active = const [];
  StreamSubscription<Map<String, dynamic>>? _sub;

  @override
  void initState() {
    super.initState();
    _loadActive();
    _sub = SwiftScope.of(context).realtime.on('job:updated').listen((_) => _loadActive());
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _loadActive() async {
    try {
      final data = asMap(await SwiftScope.of(context).api.get('/jobs', query: {'scope': 'active'}));
      if (mounted) setState(() => _active = asMapList(data['items']).map(Job.new).toList());
    } catch (_) {/* the banner is optional */}
  }

  void _open(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    _loadActive();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final session = SwiftScope.of(context).session;
    final rewards = session.rewardsInfo;
    return RefreshIndicator(
      onRefresh: _loadActive,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        ResponsiveCenter(
          padding: EdgeInsets.zero,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Hi ${session.user?.firstName ?? 'there'} 👋', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text('Where to today?', style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 16),
            for (final job in _active) ...[
              _ActiveJobBanner(job: job, onTap: () => _open(TrackingScreen(jobId: job.id))),
              const SizedBox(height: 12),
            ],
            LayoutBuilder(builder: (context, c) {
              final cards = [
                _ServiceCard(
                  icon: Icons.directions_car_filled_rounded,
                  title: 'Ride',
                  subtitle: 'Get there fast',
                  color: SwiftColors.brand,
                  onTap: () => _open(const RideBookingScreen()),
                ),
                _ServiceCard(
                  icon: Icons.restaurant_rounded,
                  title: 'Food',
                  subtitle: 'Local restaurants',
                  color: SwiftColors.accent,
                  onTap: () => _open(const StoreListScreen()),
                ),
                _ServiceCard(
                  icon: Icons.inventory_2_rounded,
                  title: 'Package',
                  subtitle: 'Send across town',
                  color: SwiftColors.info,
                  onTap: () => _open(const PackageScreen()),
                ),
              ];
              if (c.maxWidth < 520) {
                return Column(children: [for (final card in cards) Padding(padding: const EdgeInsets.only(bottom: 12), child: card)]);
              }
              return Row(children: [
                for (final card in cards) Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: card)),
              ]);
            }),
            const SizedBox(height: 16),
            if (rewards.isNotEmpty)
              SectionCard(
                child: Row(children: [
                  const Icon(Icons.stars_rounded, color: SwiftColors.accent, size: 32),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text('${rewards['points'] ?? 0} points · ${titleCase('${rewards['tier'] ?? 'bronze'}')} member',
                        style: theme.textTheme.titleMedium),
                  ),
                  Text('100 pts = 1 000 GNF', style: theme.textTheme.bodySmall),
                ]),
              ),
          ]),
        ),
      ]),
    );
  }
}

class _ServiceCard extends StatelessWidget {
  const _ServiceCard({required this.icon, required this.title, required this.subtitle, required this.color, required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: color.withAlpha(28),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(16)),
              child: Icon(icon, color: Colors.white, size: 28),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                Text(subtitle, style: theme.textTheme.bodyMedium),
              ]),
            ),
            const Icon(Icons.chevron_right),
          ]),
        ),
      ),
    );
  }
}

class _ActiveJobBanner extends StatelessWidget {
  const _ActiveJobBanner({required this.job, required this.onTap});
  final Job job;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.primaryContainer,
      borderRadius: BorderRadius.circular(16),
      child: ListTile(
        onTap: onTap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        leading: Icon(jobTypeIcon(job.type), color: scheme.onPrimaryContainer),
        title: Text(statusLabel(job.status, job.type), style: TextStyle(color: scheme.onPrimaryContainer, fontWeight: FontWeight.w600)),
        subtitle: Text('${jobTypeLabel(job.type)} ${job.code} · to ${job.dropoff.address}', maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: const Text('Track'),
      ),
    );
  }
}
