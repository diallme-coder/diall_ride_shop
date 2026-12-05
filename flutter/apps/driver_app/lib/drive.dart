import 'dart:async';

import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

/// Online toggle, incoming offers, and the active job with its step-by-step actions.
class DriveScreen extends StatefulWidget {
  const DriveScreen({super.key});

  @override
  State<DriveScreen> createState() => _DriveScreenState();
}

class _DriveScreenState extends State<DriveScreen> {
  late final SwiftScope _scope;
  Map<String, dynamic>? _profile;
  bool _online = false;
  bool _busy = false;
  Job? _job;
  final List<Offer> _offers = [];
  GeoPoint? _position;
  double? _heading;
  StreamSubscription<Position>? _gps;
  final _subs = <StreamSubscription<Map<String, dynamic>>>[];
  Timer? _poll;
  Timer? _tick;
  DateTime _lastHttpPing = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _scope = SwiftScope.of(context);
    final rt = _scope.realtime;
    _subs
      ..add(rt.on('job:offer').listen((o) => _addOffer(Offer(o))))
      ..add(rt.on('job:offer_closed').listen((o) => setState(() => _offers.removeWhere((x) => x.offerId == o['offerId']))))
      ..add(rt.on('job:updated').listen(_onJobUpdate))
      ..add(rt.on('job:released').listen((_) => setState(() => _job = null)))
      ..add(rt.on('account:updated').listen((_) => _loadProfile()));
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_offers.isEmpty) return;
      setState(() => _offers.removeWhere((o) => o.expiresAt.isBefore(DateTime.now())));
    });
    _start();
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _gps?.cancel();
    _poll?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    await _loadProfile();
    await _loadActive();
    if (_online) _startTracking();
  }

  Future<void> _loadProfile() async {
    try {
      final p = asMap(await _scope.api.get('/driver/profile'));
      if (!mounted) return;
      setState(() {
        _profile = p;
        _online = p['isOnline'] == true;
      });
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _loadActive() async {
    try {
      final data = asMap(await _scope.api.get('/driver/jobs/active'));
      if (mounted) setState(() => _job = data['job'] == null ? null : Job(asMap(data['job'])));
    } catch (_) {}
  }

  Future<void> _loadOffers() async {
    try {
      final data = asMap(await _scope.api.get('/driver/offers'));
      for (final o in asMapList(data['items'])) {
        _addOffer(Offer(o));
      }
    } catch (_) {}
  }

  void _addOffer(Offer offer) {
    if (!mounted || _job != null || _offers.any((o) => o.offerId == offer.offerId)) return;
    setState(() => _offers.add(offer));
  }

  void _onJobUpdate(Map<String, dynamic> data) {
    final job = Job(data);
    if (_job?.id != job.id && job.status != 'assigned') return;
    setState(() => _job = job.isActive ? job : null);
    if (job.status == 'cancelled' && mounted) showMessage(context, 'The job was cancelled. ${job.cancelReason ?? ''}');
  }

  // ----- Online / offline + GPS ------------------------------------------------
  Future<void> _toggleOnline(bool online) async {
    setState(() => _busy = true);
    try {
      if (online) {
        final here = await DeviceLocation.current();
        if (here == null) throw ApiException(0, 'Turn on location access to go online.');
        _position = here;
        await _scope.api.patch('/driver/availability', {'online': true, 'lat': here.lat, 'lng': here.lng});
        _startTracking();
      } else {
        await _scope.api.patch('/driver/availability', {'online': false});
        _stopTracking();
      }
      setState(() => _online = online);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _startTracking() {
    _gps?.cancel();
    _gps = DeviceLocation.stream().listen(_onPosition, onError: (_) {});
    _poll?.cancel();
    _loadOffers();
    // Backup for missed socket events.
    _poll = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_job == null) _loadOffers();
      _loadActive();
    });
  }

  void _stopTracking() {
    _gps?.cancel();
    _gps = null;
    _poll?.cancel();
    setState(() => _offers.clear());
  }

  void _onPosition(Position p) {
    if (!mounted) return;
    setState(() {
      _position = GeoPoint(p.latitude, p.longitude);
      _heading = p.heading;
    });
    final speedKmh = p.speed >= 0 ? p.speed * 3.6 : null;
    final sent = _scope.realtime.sendLocation(lat: p.latitude, lng: p.longitude, heading: p.heading, speedKmh: speedKmh);
    if (!sent && DateTime.now().difference(_lastHttpPing).inSeconds >= 5) {
      _lastHttpPing = DateTime.now();
      _scope.api.post('/driver/location', {'lat': p.latitude, 'lng': p.longitude, 'heading': p.heading, if (speedKmh != null) 'speedKmh': speedKmh}).catchError((_) => null);
    }
  }

  // ----- Offers ---------------------------------------------------------------------
  Future<void> _accept(Offer offer) async {
    setState(() => _busy = true);
    try {
      final job = Job(asMap(await _scope.api.post('/driver/offers/${offer.offerId}/accept')));
      setState(() {
        _job = job;
        _offers.clear();
      });
    } catch (e) {
      if (mounted) showError(context, e);
      setState(() => _offers.remove(offer));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _decline(Offer offer) async {
    setState(() => _offers.remove(offer));
    try {
      await _scope.api.post('/driver/offers/${offer.offerId}/decline');
    } catch (_) {}
  }

  // ----- Job steps --------------------------------------------------------------------
  Future<void> _advance(String status, {String? reason}) async {
    final job = _job!;
    String? pin;
    if (status == 'completed' && job.type == 'package') {
      pin = await promptText(context, title: 'Delivery PIN', label: 'Ask the recipient for their 4-digit PIN', minLength: 4, confirmLabel: 'Confirm delivery');
      if (pin == null) return;
    }
    setState(() => _busy = true);
    try {
      final data = asMap(await _scope.api.post('/driver/jobs/${job.id}/status', {
        'status': status,
        if (pin != null) 'deliveryPin': pin,
        if (reason != null) 'reason': reason,
      }));
      if (!mounted) return;
      if (status == 'completed') {
        showMessage(context, job.type == 'ride' ? 'Trip complete — nice work!' : 'Delivered — nice work!');
        setState(() => _job = null);
        _loadProfile();
      } else if (status == 'searching' || status == 'cancelled') {
        setState(() => _job = null);
      } else {
        setState(() => _job = Job(data));
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    if (profile == null) return const LoadingView();
    final approved = profile['verificationStatus'] == 'approved';
    final today = asMap(profile['today']);
    final job = _job;

    final pins = <MapPin>[
      if (_position != null) MapPin(id: 'me', point: _position!, kind: PinKind.driver, title: 'You', rotation: _heading ?? 0),
      if (job != null) ...[
        MapPin(id: 'pickup', point: job.pickup.point, kind: job.type == 'food' ? PinKind.store : PinKind.pickup, title: job.merchantName ?? 'Pickup'),
        MapPin(id: 'dropoff', point: job.dropoff.point, kind: PinKind.dropoff, title: 'Drop-off'),
      ],
    ];

    final panel = ListView(padding: const EdgeInsets.all(16), children: [
      if (!approved) _VerificationBanner(status: '${profile['verificationStatus']}', missing: (profile['missingDocuments'] as List? ?? const []).length),
      SectionCard(
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_online ? 'You’re online' : 'You’re offline', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              Text(_online ? (job == null ? 'Waiting for requests nearby…' : 'On a job') : 'Go online to receive requests'),
            ]),
          ),
          Switch(value: _online, onChanged: !approved || _busy || job != null ? null : _toggleOnline),
        ]),
      ),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: StatCard(label: 'Today', value: money(asInt(today['netCents'])), icon: Icons.payments_outlined)),
        const SizedBox(width: 12),
        Expanded(child: StatCard(label: 'Jobs today', value: '${asInt(today['jobs'])}', icon: Icons.task_alt)),
      ]),
      const SizedBox(height: 12),
      for (final offer in _offers) _OfferCard(offer: offer, busy: _busy, onAccept: () => _accept(offer), onDecline: () => _decline(offer)),
      if (job != null) _ActiveJobCard(job: job, busy: _busy, onAction: _advance),
    ]);

    return LayoutBuilder(builder: (context, c) {
      final map = SwiftMap(pins: pins, route: job?.polyline == null ? const [] : decodePolyline(job!.polyline!));
      if (c.maxWidth >= 900) return Row(children: [SizedBox(width: 440, child: panel), Expanded(child: map)]);
      return Column(children: [SizedBox(height: c.maxHeight * 0.4, child: map), Expanded(child: panel)]);
    });
  }
}

class _VerificationBanner extends StatelessWidget {
  const _VerificationBanner({required this.status, required this.missing});
  final String status;
  final int missing;

  @override
  Widget build(BuildContext context) {
    final (icon, title, message) = switch (status) {
      'rejected' => (Icons.error_outline, 'Application needs changes', 'Check the Account tab for what to fix.'),
      'suspended' => (Icons.block, 'Account suspended', 'Please contact SwiftRide support.'),
      _ => (
          Icons.hourglass_top,
          'Application under review',
          missing > 0 ? 'Add your vehicle and $missing more document(s) in the Account tab.' : 'We’ll notify you as soon as you’re approved.'
        ),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: statusColor(status == 'pending' ? 'pending' : 'rejected').withAlpha(36),
        borderRadius: BorderRadius.circular(16),
        child: ListTile(leading: Icon(icon), title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)), subtitle: Text(message)),
      ),
    );
  }
}

class _OfferCard extends StatelessWidget {
  const _OfferCard({required this.offer, required this.busy, required this.onAccept, required this.onDecline});
  final Offer offer;
  final bool busy;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondsLeft = offer.expiresAt.difference(DateTime.now()).inSeconds.clamp(0, 999).toInt();
    return Card(
      elevation: 3,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: theme.colorScheme.primary, width: 2)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(jobTypeIcon(offer.type), color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(child: Text('New ${jobTypeLabel(offer.type).toLowerCase()} request', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
            StatusChip(label: '${secondsLeft}s', color: secondsLeft <= 5 ? SwiftColors.danger : SwiftColors.info, icon: Icons.timer_outlined),
          ]),
          const SizedBox(height: 8),
          if (offer.earningsCents != null)
            Text('Earn ${money(offer.earningsCents!, offer.currency)}', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, color: SwiftColors.success)),
          Text('${distanceLabel(offer.distanceToPickupM)} to pickup · trip ${distanceLabel(offer.tripDistanceM)}, ${durationLabel(offer.tripDurationS)}'),
          const SizedBox(height: 8),
          InfoRow(icon: Icons.trip_origin, label: 'Pickup', value: offer.pickupAddress),
          InfoRow(icon: Icons.location_on_outlined, label: 'Drop-off', value: offer.dropoffAddress),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: busy ? null : onDecline, child: const Text('Decline'))),
            const SizedBox(width: 12),
            Expanded(flex: 2, child: FilledButton(onPressed: busy ? null : onAccept, child: const Text('Accept'))),
          ]),
        ]),
      ),
    );
  }
}

class _ActiveJobCard extends StatelessWidget {
  const _ActiveJobCard({required this.job, required this.busy, required this.onAction});
  final Job job;
  final bool busy;
  final Future<void> Function(String status, {String? reason}) onAction;

  String _label(String status) => switch (status) {
        'arriving' => job.type == 'food' ? 'Head to the restaurant' : 'Start driving to pickup',
        'arrived' => 'I’ve arrived',
        'in_progress' => switch (job.type) { 'ride' => 'Start trip', 'food' => 'Order picked up', _ => 'Package picked up' },
        'completed' => job.type == 'ride' ? 'Complete trip' : 'Mark delivered',
        _ => titleCase(status),
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = job.nextStatuses.where((s) => s != 'cancelled' && s != 'searching').firstOrNull;
    final waitingForKitchen = job.type == 'food' && primary == 'in_progress' && job.merchantOrderStatus != 'ready';
    final target = job.currentTarget;
    return SectionCard(
      title: '${jobTypeLabel(job.type)} ${job.code}',
      trailing: StatusChip.status(job.status, label: titleCase(job.status)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(job.status == 'in_progress' ? 'Drop-off' : (job.type == 'food' ? 'Restaurant' : 'Pickup'), style: theme.textTheme.labelLarge),
        Text(job.type == 'food' && job.status != 'in_progress' ? '${job.merchantName} — ${target.address}' : target.address,
            style: theme.textTheme.titleMedium),
        const SizedBox(height: 12),
        if (job.type == 'ride' || job.type == 'food') InfoRow(icon: Icons.person_outline, label: 'Customer', value: '${job.customerName}${job.customerPhone == null ? '' : ' · ${job.customerPhone}'}'),
        if (job.type == 'package') ...[
          InfoRow(icon: Icons.person_outline, label: 'Sender', value: job.customerName),
          InfoRow(icon: Icons.call_received, label: 'Recipient', value: '${job.recipientName ?? ''} · ${job.recipientPhone ?? ''}'),
          InfoRow(icon: Icons.inventory_2_outlined, label: 'Size', value: titleCase(job.packageSize ?? '')),
        ],
        if (job.type == 'food') ...[
          InfoRow(icon: Icons.soup_kitchen_outlined, label: 'Kitchen', value: titleCase(job.merchantOrderStatus ?? 'placed')),
          for (final i in job.foodItems) Text('• ${i.quantity} × ${i.name}'),
        ],
        const SizedBox(height: 16),
        if (waitingForKitchen)
          const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('Waiting for the restaurant to mark the order ready.')),
        if (primary != null)
          FilledButton(
            style: FilledButton.styleFrom(padding: const EdgeInsets.all(18)),
            onPressed: busy || waitingForKitchen ? null : () => onAction(primary),
            child: Text(_label(primary)),
          ),
        const SizedBox(height: 8),
        if (job.nextStatuses.contains('searching'))
          TextButton(
            onPressed: busy
                ? null
                : () async {
                    if (await confirm(context, title: 'Release this job?', message: 'It will be offered to another driver.', confirmLabel: 'Release', destructive: true)) {
                      await onAction('searching', reason: 'Released by driver');
                    }
                  },
            child: const Text('I can’t make it'),
          ),
        if (job.nextStatuses.contains('cancelled'))
          TextButton(
            onPressed: busy
                ? null
                : () async {
                    if (await confirm(context, title: 'Customer didn’t show?', message: 'This cancels the job as a no-show.', confirmLabel: 'Cancel as no-show', destructive: true)) {
                      await onAction('cancelled', reason: 'Customer no-show');
                    }
                  },
            child: const Text('Customer no-show'),
          ),
      ]),
    );
  }
}
