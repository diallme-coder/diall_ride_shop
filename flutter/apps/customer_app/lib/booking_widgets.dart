import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

/// Promo code, reward points and payment method — shared by rides, food and packages.
class BookingExtras {
  String? promoCode;
  int promoDiscountCents = 0;
  bool usePoints = false;
  String paymentMethod = 'cash';

  Map<String, dynamic> toJson(int pointsBalance) => {
        'paymentMethod': paymentMethod,
        if (promoCode != null) 'promoCode': promoCode,
        if (usePoints && pointsBalance >= 100) 'usePoints': pointsBalance,
      };
}

class BookingExtrasCard extends StatefulWidget {
  const BookingExtrasCard({super.key, required this.extras, required this.jobType, required this.subtotalCents, required this.onChanged});
  final BookingExtras extras;
  final String jobType;
  final int subtotalCents;
  final VoidCallback onChanged;

  @override
  State<BookingExtrasCard> createState() => _BookingExtrasCardState();
}

class _BookingExtrasCardState extends State<BookingExtrasCard> {
  bool _checking = false;

  Future<void> _addPromo() async {
    final code = await promptText(context, title: 'Promo code', label: 'Code', confirmLabel: 'Apply');
    if (code == null || !mounted) return;
    setState(() => _checking = true);
    try {
      final r = asMap(await SwiftScope.of(context).api.post('/promos/validate', {
        'code': code,
        'type': widget.jobType,
        'subtotalCents': widget.subtotalCents,
      }));
      if (!mounted) return;
      if (r['ok'] == true) {
        widget.extras
          ..promoCode = '${r['code']}'
          ..promoDiscountCents = asInt(r['discountCents']);
        showMessage(context, '${r['code']} applied: −${money(asInt(r['discountCents']))}');
      } else {
        showMessage(context, '${r['reason'] ?? 'That code cannot be used'}');
      }
      widget.onChanged();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final extras = widget.extras;
    final points = asInt(SwiftScope.of(context).session.rewardsInfo['points']);
    return SectionCard(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Column(children: [
        ListTile(
          leading: const Icon(Icons.local_offer_outlined),
          title: Text(extras.promoCode == null ? 'Add promo code' : 'Promo ${extras.promoCode}'),
          subtitle: extras.promoCode == null ? null : Text('−${money(extras.promoDiscountCents)}'),
          trailing: _checking
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : extras.promoCode == null
                  ? const Icon(Icons.chevron_right)
                  : IconButton(
                      tooltip: 'Remove code',
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        extras
                          ..promoCode = null
                          ..promoDiscountCents = 0;
                        widget.onChanged();
                        setState(() {});
                      },
                    ),
          onTap: extras.promoCode == null && !_checking ? _addPromo : null,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.stars_outlined),
          title: const Text('Use reward points'),
          subtitle: Text(points >= 100 ? '$points points available (100 pts = 1 000 GNF)' : 'You need 100 points to redeem ($points now)'),
          value: extras.usePoints && points >= 100,
          onChanged: points >= 100
              ? (v) {
                  extras.usePoints = v;
                  widget.onChanged();
                  setState(() {});
                }
              : null,
        ),
        ListTile(
          leading: const Icon(Icons.payments_outlined),
          title: const Text('Payment'),
          subtitle: const Text('Cash for now — card and wallet are coming soon'),
          trailing: const Chip(label: Text('Cash')),
        ),
      ]),
    );
  }
}

/// A "From → To" pair of tappable address fields.
class RouteFields extends StatelessWidget {
  const RouteFields({super.key, this.from, required this.to, this.onFrom, required this.onTo, this.fromLabel = 'Pickup', this.toLabel = 'Where to?'});
  final Place? from;
  final Place? to;
  final VoidCallback? onFrom;
  final VoidCallback onTo;
  final String fromLabel;
  final String toLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget field(IconData icon, Color color, String label, Place? value, VoidCallback? onTap) => ListTile(
          onTap: onTap,
          leading: Icon(icon, color: color),
          title: Text(value?.address ?? label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: value == null ? theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant) : null),
          subtitle: value == null ? null : Text(label),
          trailing: onTap == null ? null : const Icon(Icons.edit_location_alt_outlined),
        );
    return SectionCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(children: [
        if (onFrom != null || from != null) ...[
          field(Icons.trip_origin, SwiftColors.success, fromLabel, from, onFrom),
          const Divider(height: 1, indent: 56),
        ],
        field(Icons.location_on, SwiftColors.danger, toLabel, to, onTo),
      ]),
    );
  }
}

/// Loads saved places once for the place picker.
Future<List<Place>> loadSavedPlaces(BuildContext context) async {
  try {
    final data = asMap(await SwiftScope.of(context).api.get('/me/places'));
    return asMapList(data['items']).map(Place.fromJson).toList();
  } catch (_) {
    return const [];
  }
}
