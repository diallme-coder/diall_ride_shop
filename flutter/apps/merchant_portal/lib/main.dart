import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

import 'insights.dart';
import 'menu.dart';
import 'orders.dart';
import 'store.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    SwiftApp(
      title: 'SwiftRide Merchant',
      allow: (s) => s.can('merchant.operate'),
      deniedMessage: 'The Merchant Portal is for restaurant and store accounts.',
      signedOut: (_) => const AuthScreen(
        appName: 'SwiftRide Merchant',
        tagline: 'Reach more customers. Deliver with SwiftRide couriers.',
        icon: Icons.storefront_rounded,
        registerRole: 'merchant',
        bullets: ['Live order board', 'Edit your menu any time', 'Sales and top-item insights', 'Fast payouts (coming soon)'],
      ),
      home: (_) => const MerchantHome(),
    ),
  );
}

/// Shows store setup until the merchant has a store, then the portal.
class MerchantHome extends StatefulWidget {
  const MerchantHome({super.key});

  @override
  State<MerchantHome> createState() => _MerchantHomeState();
}

class _MerchantHomeState extends State<MerchantHome> {
  Merchant? _store;
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final data = asMap(await SwiftScope.of(context).api.get('/merchant/store'));
      setState(() {
        _store = Merchant(data);
        _error = null;
      });
    } on ApiException catch (e) {
      setState(() {
        _store = null;
        _error = e.status == 404 ? null : e;
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _store == null) return const Scaffold(body: LoadingView());
    if (_error != null) return Scaffold(body: ErrorView(error: _error!, onRetry: _load));
    final store = _store;
    if (store == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Set up your store'), actions: [
          const ThemeToggleButton(),
          IconButton(tooltip: 'Sign out', icon: const Icon(Icons.logout), onPressed: SwiftScope.of(context).session.signOut),
        ]),
        body: StoreForm(onSaved: (_) => _load()),
      );
    }
    return AppShell(
      title: store.name,
      actions: [
        _OpenToggle(store: store, onChanged: (m) => setState(() => _store = m)),
        IconButton(tooltip: 'Change password', icon: const Icon(Icons.key_outlined), onPressed: () => showChangePasswordDialog(context)),
        const ThemeToggleButton(),
        IconButton(tooltip: 'Sign out', icon: const Icon(Icons.logout), onPressed: SwiftScope.of(context).session.signOut),
      ],
      destinations: [
        ShellDestination(icon: Icons.receipt_long_outlined, selectedIcon: Icons.receipt_long, label: 'Orders', builder: (_) => const OrdersBoard()),
        ShellDestination(icon: Icons.restaurant_menu_outlined, selectedIcon: Icons.restaurant_menu, label: 'Menu', builder: (_) => const MenuScreen()),
        ShellDestination(icon: Icons.insights_outlined, selectedIcon: Icons.insights, label: 'Insights', builder: (_) => const InsightsScreen()),
        ShellDestination(
          icon: Icons.storefront_outlined,
          selectedIcon: Icons.storefront,
          label: 'Store',
          builder: (_) => StoreForm(existing: store, onSaved: (m) => setState(() => _store = m)),
        ),
      ],
    );
  }
}

class _OpenToggle extends StatefulWidget {
  const _OpenToggle({required this.store, required this.onChanged});
  final Merchant store;
  final ValueChanged<Merchant> onChanged;

  @override
  State<_OpenToggle> createState() => _OpenToggleState();
}

class _OpenToggleState extends State<_OpenToggle> {
  bool _busy = false;

  Future<void> _set(bool open) async {
    setState(() => _busy = true);
    try {
      final m = Merchant(asMap(await SwiftScope.of(context).api.patch('/merchant/store', {'isOpen': open})));
      widget.onChanged(m);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    if (store.status != 'approved') {
      return Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: StatusChip.status(store.status, label: 'Awaiting approval'));
    }
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(store.isOpen ? 'Open' : 'Closed', style: TextStyle(fontWeight: FontWeight.w600, color: store.isOpen ? SwiftColors.success : SwiftColors.danger)),
      Switch(value: store.isOpen, onChanged: _busy ? null : _set),
    ]);
  }
}
