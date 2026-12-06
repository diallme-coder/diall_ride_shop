import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

import 'tracking.dart';

class ActivityScreen extends StatelessWidget {
  const ActivityScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = SwiftScope.of(context).api;
    return Loader<List<Job>>(
      load: () async => asMapList(asMap(await api.get('/jobs', query: {'limit': 50}))['items']).map(Job.new).toList(),
      builder: (context, jobs, reload) {
        if (jobs.isEmpty) {
          return const EmptyState(icon: Icons.receipt_long_outlined, title: 'No activity yet', message: 'Your rides, orders and deliveries will show up here.');
        }
        return RefreshIndicator(
          onRefresh: reload,
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: jobs.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final job = jobs[i];
              return ListTile(
                leading: CircleAvatar(child: Icon(jobTypeIcon(job.type))),
                title: Text(job.type == 'food' ? (job.merchantName ?? 'Food order') : job.dropoff.address, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${dateLabel(job.requestedAt)} · ${job.code}'),
                trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(money(job.payableCents, job.currency), style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  StatusChip.status(job.status, label: job.isActive ? 'In progress' : titleCase(job.status)),
                ]),
                onTap: () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => TrackingScreen(jobId: job.id)));
                  reload();
                },
              );
            },
          ),
        );
      },
    );
  }
}

class RewardsScreen extends StatelessWidget {
  const RewardsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = SwiftScope.of(context).api;
    final theme = Theme.of(context);
    return Loader<Map<String, dynamic>>(
      load: () async => asMap(await api.get('/rewards')),
      builder: (context, r, reload) {
        final next = asMap(r['nextTier']);
        final lifetime = asInt(r['lifetimePoints']);
        final needed = asInt(next['pointsNeeded']);
        final progress = next.isEmpty ? 1.0 : lifetime / (lifetime + needed);
        return RefreshIndicator(
          onRefresh: reload,
          child: ResponsiveCenter(
            child: ListView(children: [
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  gradient: LinearGradient(colors: [theme.colorScheme.primary, SwiftColors.accent]),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${titleCase('${r['tier']}')} member', style: theme.textTheme.titleMedium?.copyWith(color: Colors.white)),
                  const SizedBox(height: 8),
                  Text('${asInt(r['points'])} points', style: theme.textTheme.displaySmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                  Text('Worth ${money(asInt(r['points']))} off your next trip', style: const TextStyle(color: Colors.white)),
                  const SizedBox(height: 16),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(value: progress, minHeight: 8, backgroundColor: Colors.white24, color: Colors.white),
                  ),
                  const SizedBox(height: 6),
                  Text(next.isEmpty ? 'Top tier reached — 2× points on everything' : '$needed points to ${titleCase('${next['tier']}')}',
                      style: const TextStyle(color: Colors.white)),
                ]),
              ),
              const SizedBox(height: 16),
              const SectionCard(
                title: 'How it works',
                child: Column(children: [
                  InfoRow(icon: Icons.add_circle_outline, label: 'Earn', value: '1 point per 1 000 GNF on every completed ride, order or delivery'),
                  InfoRow(icon: Icons.trending_up, label: 'Tiers', value: 'Silver 1.25×, Gold 1.5×, Platinum 2× points'),
                  InfoRow(icon: Icons.redeem, label: 'Redeem', value: '100 points = 1 000 GNF off — switch it on at checkout'),
                ]),
              ),
              const SizedBox(height: 16),
              SectionCard(
                title: 'History',
                child: Column(children: [
                  for (final t in asMapList(r['history']))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(asInt(t['points']) > 0 ? Icons.add_circle_outline : Icons.remove_circle_outline,
                          color: asInt(t['points']) > 0 ? SwiftColors.success : SwiftColors.danger),
                      title: Text(titleCase('${t['reason']}')),
                      subtitle: Text('${t['job_code'] ?? ''} · ${dateLabel(asDate(t['created_at']))}'),
                      trailing: Text('${asInt(t['points']) > 0 ? '+' : ''}${t['points']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  if (asMapList(r['history']).isEmpty) const Text('Complete your first trip to start earning.'),
                ]),
              ),
            ]),
          ),
        );
      },
    );
  }
}

class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = SwiftScope.of(context);
    final user = scope.session.user!;
    return ResponsiveCenter(
      child: ListView(children: [
        SectionCard(
          child: Row(children: [
            CircleAvatar(radius: 32, child: Text(user.fullName.isEmpty ? '?' : user.fullName[0], style: const TextStyle(fontSize: 26))),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(user.fullName, style: Theme.of(context).textTheme.titleLarge),
                if (user.email != null) Text(user.email!),
                if (user.phone != null) Text(user.phone!),
              ]),
            ),
            IconButton(
              tooltip: 'Edit name',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () async {
                final name = await promptText(context, title: 'Your name', label: 'Full name', initial: user.fullName, minLength: 2);
                if (name == null) return;
                try {
                  await scope.api.patch('/me', {'fullName': name});
                  await scope.session.refreshMe();
                } catch (e) {
                  if (context.mounted) showError(context, e);
                }
              },
            ),
          ]),
        ),
        const SizedBox(height: 12),
        const _SavedPlaces(),
        const SizedBox(height: 12),
        SectionCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(children: [
            ValueListenableBuilder<ThemeMode>(
              valueListenable: scope.theme,
              builder: (context, mode, _) => ListTile(
                leading: Icon(scope.theme.icon),
                title: const Text('Appearance'),
                trailing: SegmentedButton<ThemeMode>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: ThemeMode.system, label: Text('Auto')),
                    ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                    ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                  ],
                  selected: {mode},
                  onSelectionChanged: (s) => scope.theme.set(s.first),
                ),
              ),
            ),
            ListTile(leading: const Icon(Icons.key_outlined), title: const Text('Change password'), onTap: () => showChangePasswordDialog(context)),
            ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Sign out'),
              onTap: () async {
                if (await confirm(context, title: 'Sign out?', message: 'You can sign back in any time.', confirmLabel: 'Sign out')) {
                  await scope.session.signOut();
                }
              },
            ),
          ]),
        ),
      ]),
    );
  }
}

class _SavedPlaces extends StatefulWidget {
  const _SavedPlaces();

  @override
  State<_SavedPlaces> createState() => _SavedPlacesState();
}

class _SavedPlacesState extends State<_SavedPlaces> {
  List<Map<String, dynamic>> _places = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = asMap(await SwiftScope.of(context).api.get('/me/places'));
      if (mounted) setState(() => _places = asMapList(data['items']));
    } catch (_) {}
  }

  Future<void> _add() async {
    final label = await promptText(context, title: 'Save a place', label: 'Label (Home, Work, Gym…)', confirmLabel: 'Next');
    if (label == null || !mounted) return;
    final place = await pickPlace(context, title: 'Address for $label');
    if (place == null || !mounted) return;
    try {
      await SwiftScope.of(context).api.post('/me/places', {'label': label, ...place.toJson()});
      _load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _remove(String id) async {
    try {
      await SwiftScope.of(context).api.delete('/me/places/$id');
      _load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'Saved places',
      trailing: TextButton.icon(onPressed: _add, icon: const Icon(Icons.add), label: const Text('Add')),
      child: Column(children: [
        if (_places.isEmpty) const Align(alignment: Alignment.centerLeft, child: Text('Save Home and Work for one-tap booking.')),
        for (final p in _places)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.bookmark_outline),
            title: Text('${p['label'] ?? ''}'),
            subtitle: Text('${p['address'] ?? ''}'),
            trailing: IconButton(tooltip: 'Remove', icon: const Icon(Icons.delete_outline), onPressed: () => _remove('${p['id']}')),
          ),
      ]),
    );
  }
}
