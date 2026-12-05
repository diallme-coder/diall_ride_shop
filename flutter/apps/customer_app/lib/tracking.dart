import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

/// Live view of one ride / order / package: map, status steps, driver card, PIN, rating.
class TrackingScreen extends StatefulWidget {
  const TrackingScreen({super.key, required this.jobId});
  final String jobId;

  @override
  State<TrackingScreen> createState() => _TrackingScreenState();
}

class _TrackingScreenState extends State<TrackingScreen> {
  Job? _job;
  Object? _error;
  final _subs = <StreamSubscription<Map<String, dynamic>>>[];
  Timer? _poll;
  bool _rated = false;
  late final RealtimeClient _rt;

  @override
  void initState() {
    super.initState();
    final rt = _rt = SwiftScope.of(context).realtime;
    _subs
      ..add(rt.on('job:updated').where((j) => j['id'] == widget.jobId).listen((j) => _apply(Job(j))))
      ..add(rt.on('driver:location').where((l) => l['jobId'] == widget.jobId).listen(_onLocation));
    _load();
    rt.subscribeJob(widget.jobId);
    // Safety net when the socket is down: poll every 15 s while the job is active.
    _poll = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_job?.isActive ?? true) _load();
    });
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _poll?.cancel();
    _rt.unsubscribeJob(widget.jobId);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _apply(Job(asMap(await SwiftScope.of(context).api.get('/jobs/${widget.jobId}'))));
    } catch (e) {
      if (mounted && _job == null) setState(() => _error = e);
    }
  }

  void _apply(Job job) {
    if (!mounted) return;
    final wasActive = _job?.isActive ?? true;
    setState(() => _job = job);
    if (wasActive && job.status == 'completed' && !_rated) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _askRating());
    }
  }

  void _onLocation(Map<String, dynamic> l) {
    final job = _job;
    if (job?.driver == null) return;
    setState(() => job!.driver = job.driver!.withLocation(GeoPoint(asDouble(l['lat']) ?? 0, asDouble(l['lng']) ?? 0), asDouble(l['heading'])));
  }

  Future<void> _cancel() async {
    final ok = await confirm(context, title: 'Cancel?', message: 'Are you sure you want to cancel this ${jobTypeLabel(_job!.type).toLowerCase()}?', confirmLabel: 'Cancel it', destructive: true);
    if (!ok || !mounted) return;
    try {
      _apply(Job(asMap(await SwiftScope.of(context).api.post('/jobs/${widget.jobId}/cancel', {'reason': 'Cancelled by customer'}))));
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _askRating() async {
    final job = _job;
    if (job == null || job.driver == null || !mounted) return;
    _rated = true;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _RatingSheet(job: job),
    );
  }

  @override
  Widget build(BuildContext context) {
    final job = _job;
    if (job == null) {
      return Scaffold(appBar: AppBar(), body: _error != null ? ErrorView(error: _error!, onRetry: _load) : const LoadingView());
    }
    final route = job.polyline == null ? const <GeoPoint>[] : decodePolyline(job.polyline!);
    final pins = [
      MapPin(id: 'pickup', point: job.pickup.point, kind: job.type == 'food' ? PinKind.store : PinKind.pickup, title: job.merchantName ?? 'Pickup'),
      MapPin(id: 'dropoff', point: job.dropoff.point, kind: PinKind.dropoff, title: 'Drop-off'),
      if (job.driver?.location != null && job.isActive)
        MapPin(id: 'driver', point: job.driver!.location!, kind: PinKind.driver, title: job.driver!.name, rotation: job.driver!.heading ?? 0),
    ];
    return Scaffold(
      appBar: AppBar(title: Text('${jobTypeLabel(job.type)} ${job.code}')),
      body: LayoutBuilder(builder: (context, c) {
        final map = SwiftMap(pins: pins, route: route);
        final panel = _DetailsPanel(job: job, onCancel: job.canCancel ? _cancel : null, onRate: job.status == 'completed' && job.driver != null ? _askRating : null);
        if (c.maxWidth >= 900) return Row(children: [SizedBox(width: 440, child: panel), Expanded(child: map)]);
        return Column(children: [SizedBox(height: c.maxHeight * 0.42, child: map), Expanded(child: panel)]);
      }),
    );
  }
}

class _DetailsPanel extends StatelessWidget {
  const _DetailsPanel({required this.job, this.onCancel, this.onRate});
  final Job job;
  final VoidCallback? onCancel;
  final VoidCallback? onRate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final driver = job.driver;
    final eta = driver?.location == null ? null : durationLabel(_etaSeconds(driver!.location!, job.currentTarget.point));
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text(statusLabel(job.status, job.type), style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
      if (eta != null && job.isActive && job.status != 'arrived')
        Text(job.status == 'in_progress' ? 'Arriving in about $eta' : 'Driver is about $eta away', style: theme.textTheme.bodyLarge),
      if (job.status == 'cancelled' && job.cancelReason != null) Text(job.cancelReason!, style: theme.textTheme.bodyMedium),
      const SizedBox(height: 16),
      if (job.status != 'cancelled') _ProgressSteps(job: job),
      const SizedBox(height: 16),
      if (job.status == 'searching')
        const SectionCard(child: Row(children: [
          SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
          SizedBox(width: 16),
          Expanded(child: Text('Contacting nearby drivers. This usually takes under a minute.')),
        ])),
      if (driver != null) ...[
        SectionCard(
          child: Row(children: [
            CircleAvatar(radius: 28, child: Text(driver.name.isEmpty ? '?' : driver.name[0], style: const TextStyle(fontSize: 22))),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(driver.name, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                if (driver.vehicle != null) Text(driver.vehicle!),
                if (driver.rating != null) RatingStars(value: driver.rating!),
              ]),
            ),
            if (driver.plate != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(border: Border.all(color: theme.colorScheme.outline), borderRadius: BorderRadius.circular(8)),
                child: Text(driver.plate!, style: const TextStyle(fontWeight: FontWeight.w700, letterSpacing: 1.2)),
              ),
          ]),
        ),
        if (driver.phone != null && job.isActive)
          Padding(padding: const EdgeInsets.only(top: 8), child: InfoRow(icon: Icons.phone_outlined, label: 'Driver phone', value: driver.phone!)),
        const SizedBox(height: 12),
      ],
      if (job.type == 'package' && job.deliveryPin != null && job.isActive)
        SectionCard(
          child: Row(children: [
            const Icon(Icons.pin_outlined, size: 32),
            const SizedBox(width: 12),
            Expanded(child: Text('Delivery PIN — share it with ${job.recipientName ?? 'the recipient'}. The courier needs it to finish.')),
            Text(job.deliveryPin!, style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 4)),
          ]),
        ),
      if (job.type == 'food') ...[
        const SizedBox(height: 12),
        SectionCard(
          title: job.merchantName,
          trailing: job.merchantOrderStatus == null ? null : StatusChip.status(job.merchantOrderStatus!),
          child: Column(children: [
            for (final i in job.foodItems)
              Row(children: [Expanded(child: Text('${i.quantity} × ${i.name}')), Text(money(i.unitPriceCents * i.quantity))]),
          ]),
        ),
      ],
      const SizedBox(height: 12),
      SectionCard(
        child: Column(children: [
          InfoRow(icon: Icons.trip_origin, label: job.type == 'food' ? 'From' : 'Pickup', value: job.pickup.address),
          InfoRow(icon: Icons.location_on_outlined, label: 'Drop-off', value: job.dropoff.address),
          InfoRow(icon: Icons.straighten, label: 'Distance', value: '${distanceLabel(job.distanceM)} · ${durationLabel(job.durationS)}'),
          InfoRow(icon: Icons.receipt_outlined, label: job.finalCents == null ? 'Estimated' : 'Total', value: money(job.payableCents, job.currency)),
          if (job.discountCents > 0) InfoRow(icon: Icons.local_offer_outlined, label: 'Savings', value: money(job.discountCents, job.currency)),
          InfoRow(icon: Icons.payments_outlined, label: 'Payment', value: titleCase(job.paymentMethod)),
        ]),
      ),
      const SizedBox(height: 16),
      if (onCancel != null) OutlinedButton.icon(onPressed: onCancel, icon: const Icon(Icons.close), label: const Text('Cancel')),
      if (onRate != null) FilledButton.icon(onPressed: onRate, icon: const Icon(Icons.star_outline), label: const Text('Rate your driver')),
    ]);
  }

  static int _etaSeconds(GeoPoint from, GeoPoint to) {
    // Same estimate as the server fallback: straight line x 1.3 road factor at 22 km/h.
    const toRad = math.pi / 180;
    final dLat = (to.lat - from.lat) * toRad;
    final dLng = (to.lng - from.lng) * toRad * math.cos(from.lat * toRad);
    final meters = 6371000 * math.sqrt(dLat * dLat + dLng * dLng) * 1.3;
    return (meters / 6.11).round();
  }
}

class _ProgressSteps extends StatelessWidget {
  const _ProgressSteps({required this.job});
  final Job job;

  @override
  Widget build(BuildContext context) {
    final steps = job.type == 'food'
        ? ['Order placed', 'Courier found', 'Picked up', 'Delivered']
        : job.type == 'package'
            ? ['Requested', 'Courier found', 'Picked up', 'Delivered']
            : ['Requested', 'Driver on the way', 'On trip', 'Arrived'];
    final current = switch (job.status) {
      'pending_merchant' || 'searching' => 0,
      'assigned' || 'arriving' || 'arrived' => 1,
      'in_progress' => 2,
      _ => 3,
    };
    final scheme = Theme.of(context).colorScheme;
    return Row(children: [
      for (var i = 0; i < steps.length; i++)
        Expanded(
          child: Column(children: [
            Container(
              height: 6,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                color: i <= current ? scheme.primary : scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(height: 6),
            Text(steps[i], textAlign: TextAlign.center, style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontWeight: i == current ? FontWeight.w700 : FontWeight.normal,
                )),
          ]),
        ),
    ]);
  }
}

class _RatingSheet extends StatefulWidget {
  const _RatingSheet({required this.job});
  final Job job;

  @override
  State<_RatingSheet> createState() => _RatingSheetState();
}

class _RatingSheetState extends State<_RatingSheet> {
  int _stars = 5;
  final _tags = <String>{};
  final _comment = TextEditingController();
  bool _busy = false;

  static const goodTags = ['Friendly', 'Clean car', 'Safe driving', 'On time', 'Careful with items'];
  static const badTags = ['Late', 'Rude', 'Unsafe driving', 'Wrong route', 'Damaged items'];

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _busy = true);
    try {
      await SwiftScope.of(context).api.post('/jobs/${widget.job.id}/ratings', {
        'target': 'driver',
        'stars': _stars,
        'tags': _tags.toList(),
        if (_comment.text.trim().isNotEmpty) 'comment': _comment.text.trim(),
      });
      if (mounted) {
        Navigator.pop(context);
        showMessage(context, 'Thanks for your feedback!');
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tags = _stars >= 4 ? goodTags : badTags;
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('How was ${widget.job.driver?.name ?? 'your driver'}?', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 1; i <= 5; i++)
            IconButton(
              tooltip: '$i star${i == 1 ? '' : 's'}',
              iconSize: 40,
              onPressed: () => setState(() {
                _stars = i;
                _tags.clear();
              }),
              icon: Icon(i <= _stars ? Icons.star_rounded : Icons.star_outline_rounded, color: SwiftColors.accent),
            ),
        ]),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final t in tags)
            FilterChip(label: Text(t), selected: _tags.contains(t), onSelected: (on) => setState(() => on ? _tags.add(t) : _tags.remove(t))),
        ]),
        const SizedBox(height: 12),
        TextField(controller: _comment, maxLines: 2, decoration: const InputDecoration(labelText: 'Add a comment (optional)', border: OutlineInputBorder())),
        const SizedBox(height: 16),
        SizedBox(width: double.infinity, child: FilledButton(onPressed: _busy ? null : _submit, child: const Text('Submit rating'))),
      ]),
    );
  }
}
