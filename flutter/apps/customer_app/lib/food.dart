import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

import 'booking_widgets.dart';
import 'ride_booking.dart' show unawaitedRefresh;
import 'tracking.dart';

/// Basket for one store at a time.
class Cart extends ChangeNotifier {
  Merchant? merchant;
  final Map<String, (MenuItemModel item, int qty)> lines = {};

  int get count => lines.values.fold(0, (n, l) => n + l.$2);
  int get subtotalCents => lines.values.fold(0, (n, l) => n + l.$1.priceCents * l.$2);
  int qtyOf(String itemId) => lines[itemId]?.$2 ?? 0;

  void add(Merchant m, MenuItemModel item) {
    if (merchant?.id != m.id) {
      lines.clear();
      merchant = m;
    }
    lines[item.id] = (item, qtyOf(item.id) + 1);
    notifyListeners();
  }

  void remove(MenuItemModel item) {
    final q = qtyOf(item.id);
    if (q <= 1) {
      lines.remove(item.id);
    } else {
      lines[item.id] = (item, q - 1);
    }
    notifyListeners();
  }

  void clear() {
    lines.clear();
    notifyListeners();
  }

  List<Map<String, dynamic>> toJson() => [for (final l in lines.values) {'menuItemId': l.$1.id, 'quantity': l.$2}];
}

class StoreListScreen extends StatefulWidget {
  const StoreListScreen({super.key});

  @override
  State<StoreListScreen> createState() => _StoreListScreenState();
}

class _StoreListScreenState extends State<StoreListScreen> {
  final _cart = Cart();
  GeoPoint _near = const GeoPoint(AppConfig.defaultLat, AppConfig.defaultLng);
  String _q = '';
  String? _cuisine;
  List<Merchant>? _stores;
  Object? _error;

  static const cuisines = ['American', 'Pizza', 'Chinese', 'Mexican', 'Indian', 'Healthy', 'Halal', 'Desserts'];

  @override
  void initState() {
    super.initState();
    _locate();
  }

  Future<void> _locate() async {
    final here = await DeviceLocation.current();
    if (here != null) _near = here;
    _load();
  }

  Future<void> _load() async {
    try {
      final data = asMap(await SwiftScope.of(context).api.get('/merchants', query: {
        'lat': _near.lat,
        'lng': _near.lng,
        'q': _q,
        'cuisine': _cuisine,
      }));
      if (mounted) {
        setState(() {
          _stores = asMapList(data['items']).map(Merchant.new).toList();
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final stores = _stores;
    return Scaffold(
      appBar: AppBar(title: const Text('Food delivery')),
      floatingActionButton: ListenableBuilder(
        listenable: _cart,
        builder: (context, _) => _cart.count == 0
            ? const SizedBox.shrink()
            : FloatingActionButton.extended(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CheckoutScreen(cart: _cart, near: _near))),
                icon: Badge(label: Text('${_cart.count}'), child: const Icon(Icons.shopping_bag_outlined)),
                label: Text('Checkout · ${money(_cart.subtotalCents)}'),
              ),
      ),
      body: ResponsiveCenter(
        maxWidth: 960,
        padding: EdgeInsets.zero,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              decoration: const InputDecoration(hintText: 'Search restaurants or dishes', prefixIcon: Icon(Icons.search), border: OutlineInputBorder()),
              textInputAction: TextInputAction.search,
              onSubmitted: (v) {
                _q = v.trim();
                _load();
              },
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
              for (final c in cuisines)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: FilterChip(
                    label: Text(c),
                    selected: _cuisine == c,
                    onSelected: (on) {
                      setState(() => _cuisine = on ? c : null);
                      _load();
                    },
                  ),
                ),
            ]),
          ),
          Expanded(
            child: stores == null
                ? (_error != null ? ErrorView(error: _error!, onRetry: _load) : const LoadingView())
                : stores.isEmpty
                    ? const EmptyState(icon: Icons.storefront_outlined, title: 'No restaurants nearby yet', message: 'Try another search or check back soon.')
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                          itemCount: stores.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 12),
                          itemBuilder: (context, i) => _StoreTile(
                            store: stores[i],
                            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => StoreScreen(storeId: stores[i].id, cart: _cart, near: _near))),
                          ),
                        ),
                      ),
          ),
        ]),
      ),
    );
  }
}

class _StoreTile extends StatelessWidget {
  const _StoreTile({required this.store, required this.onTap});
  final Merchant store;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Opacity(
      opacity: store.isOpen ? 1 : 0.55,
      child: SectionCard(
        padding: EdgeInsets.zero,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: SwiftColors.accent.withAlpha(50),
                backgroundImage: store.logoUrl == null ? null : NetworkImage(store.logoUrl!),
                child: store.logoUrl == null ? const Icon(Icons.restaurant, color: SwiftColors.accent) : null,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(store.name, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                  Text(store.cuisines.join(' · '), style: theme.textTheme.bodySmall),
                  const SizedBox(height: 4),
                  Row(children: [
                    RatingStars(value: store.rating, size: 14),
                    const SizedBox(width: 10),
                    Text('${store.prepTimeMin + 10}–${store.prepTimeMin + 25} min', style: theme.textTheme.bodySmall),
                    if (store.distanceM != null) ...[const SizedBox(width: 10), Text(distanceLabel(store.distanceM!), style: theme.textTheme.bodySmall)],
                  ]),
                ]),
              ),
              if (!store.isOpen) const StatusChip(label: 'Closed', color: SwiftColors.danger),
            ]),
          ),
        ),
      ),
    );
  }
}

class StoreScreen extends StatelessWidget {
  const StoreScreen({super.key, required this.storeId, required this.cart, required this.near});
  final String storeId;
  final Cart cart;
  final GeoPoint near;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Menu')),
      body: Loader<Merchant>(
        load: () async => Merchant(asMap(await SwiftScope.of(context).api.get('/merchants/$storeId'))),
        builder: (context, store, _) => ListenableBuilder(
          listenable: cart,
          builder: (context, _) => ResponsiveCenter(
            maxWidth: 820,
            padding: EdgeInsets.zero,
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
              Text(store.name, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(store.description),
              const SizedBox(height: 8),
              Wrap(spacing: 12, children: [
                RatingStars(value: store.rating),
                Text('${store.ratingCount} ratings'),
                Text(store.address),
              ]),
              if (!store.isOpen)
                const Padding(padding: EdgeInsets.only(top: 12), child: StatusChip(label: 'Closed now — you can browse the menu', color: SwiftColors.danger)),
              for (final category in store.menu) ...[
                const SizedBox(height: 20),
                Text(category.name, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                for (final item in category.items)
                  _MenuTile(
                    item: item,
                    qty: cart.merchant?.id == store.id ? cart.qtyOf(item.id) : 0,
                    enabled: store.isOpen && item.isAvailable,
                    onAdd: () => cart.add(store, item),
                    onRemove: () => cart.remove(item),
                  ),
              ],
            ]),
          ),
        ),
      ),
      floatingActionButton: ListenableBuilder(
        listenable: cart,
        builder: (context, _) => cart.count == 0
            ? const SizedBox.shrink()
            : FloatingActionButton.extended(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CheckoutScreen(cart: cart, near: near))),
                icon: const Icon(Icons.shopping_bag_outlined),
                label: Text('View basket (${cart.count}) · ${money(cart.subtotalCents)}'),
              ),
      ),
    );
  }
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({required this.item, required this.qty, required this.enabled, required this.onAdd, required this.onRemove});
  final MenuItemModel item;
  final int qty;
  final bool enabled;
  final VoidCallback onAdd;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(item.name, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(item.isAvailable ? '${item.description}\n${money(item.priceCents)}' : 'Sold out'),
      isThreeLine: item.description.isNotEmpty,
      trailing: qty == 0
          ? IconButton.filledTonal(tooltip: 'Add ${item.name}', onPressed: enabled ? onAdd : null, icon: const Icon(Icons.add))
          : Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(tooltip: 'Remove one', onPressed: onRemove, icon: const Icon(Icons.remove_circle_outline)),
              Text('$qty', style: Theme.of(context).textTheme.titleMedium),
              IconButton(tooltip: 'Add one', onPressed: enabled ? onAdd : null, icon: const Icon(Icons.add_circle_outline)),
            ]),
    );
  }
}

class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key, required this.cart, required this.near});
  final Cart cart;
  final GeoPoint near;

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  Place? _dropoff;
  Quote? _quote;
  String? _error;
  bool _busy = false;
  final _notes = TextEditingController();
  final _extras = BookingExtras();

  Future<void> _chooseAddress() async {
    final saved = await loadSavedPlaces(context);
    if (!mounted) return;
    final place = await pickPlace(context, title: 'Deliver to', near: widget.near, saved: saved);
    if (place == null) return;
    setState(() => _dropoff = place);
    _requote();
  }

  Map<String, dynamic> get _food => {'merchantId': widget.cart.merchant!.id, 'items': widget.cart.toJson()};

  Future<void> _requote() async {
    if (_dropoff == null || widget.cart.count == 0) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final q = Quote(asMap(await SwiftScope.of(context).api.post('/quotes', {'type': 'food', 'dropoff': _dropoff!.toJson(), 'food': _food})));
      setState(() => _quote = q);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _placeOrder() async {
    setState(() => _busy = true);
    final scope = SwiftScope.of(context);
    try {
      final job = Job(asMap(await scope.api.post('/jobs', {
        'type': 'food',
        'dropoff': _dropoff!.toJson(),
        'food': _food,
        if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
        ..._extras.toJson(asInt(scope.session.rewardsInfo['points'])),
      })));
      widget.cart.clear();
      unawaitedRefresh(scope.session);
      if (!mounted) return;
      Navigator.of(context)
        ..popUntil((r) => r.isFirst)
        ..push(MaterialPageRoute(builder: (_) => TrackingScreen(jobId: job.id)));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cart = widget.cart;
    final option = _quote?.options.firstOrNull;
    final b = option?.breakdown ?? const {};
    return Scaffold(
      appBar: AppBar(title: Text('Checkout · ${cart.merchant?.name ?? ''}')),
      body: ListenableBuilder(
        listenable: cart,
        builder: (context, _) => ResponsiveCenter(
          child: ListView(children: [
            RouteFields(to: _dropoff, onTo: _chooseAddress, toLabel: 'Delivery address'),
            const SizedBox(height: 12),
            SectionCard(
              title: 'Your order',
              child: Column(children: [
                for (final l in cart.lines.values)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${l.$2} × ${l.$1.name}'),
                    trailing: Text(money(l.$1.priceCents * l.$2)),
                  ),
                TextField(
                  controller: _notes,
                  decoration: const InputDecoration(labelText: 'Notes for the restaurant or courier (optional)', border: OutlineInputBorder()),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            if (_error != null) SectionCard(child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
            if (option != null) ...[
              SectionCard(
                title: 'Summary',
                child: Column(children: [
                  _line('Subtotal', asInt(b['subtotalCents'])),
                  _line('Delivery fee', asInt(b['deliveryFeeCents'])),
                  _line('Service fee', asInt(b['serviceFeeCents'])),
                  if (_extras.promoDiscountCents > 0) _line('Promo ${_extras.promoCode}', -_extras.promoDiscountCents),
                  const Divider(),
                  _line('Total', option.totalCents - _extras.promoDiscountCents, bold: true),
                ]),
              ),
              const SizedBox(height: 12),
              BookingExtrasCard(extras: _extras, jobType: 'food', subtotalCents: asInt(b['subtotalCents']), onChanged: () => setState(() {})),
            ],
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(padding: const EdgeInsets.all(18)),
              onPressed: option == null || _busy || cart.count == 0 ? null : _placeOrder,
              child: _busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(_dropoff == null ? 'Choose a delivery address' : 'Place order'),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _line(String label, int cents, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(label, style: bold ? const TextStyle(fontWeight: FontWeight.w700) : null)),
          Text(cents < 0 ? '−${money(-cents)}' : money(cents), style: bold ? const TextStyle(fontWeight: FontWeight.w700) : null),
        ]),
      );
}
