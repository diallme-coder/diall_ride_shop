import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

import 'audit.dart';
import 'dashboard.dart';
import 'drivers.dart';
import 'jobs.dart';
import 'live_ops.dart';
import 'merchants.dart';
import 'promos_pricing.dart';
import 'super_admin.dart';
import 'users.dart';

const _staffPermissions = ['analytics.read', 'jobs.read_all', 'drivers.read', 'merchants.read', 'users.read', 'roles.manage', 'staff.manage'];

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    SwiftApp(
      title: 'SwiftRide Admin',
      allow: (s) => _staffPermissions.any(s.can),
      deniedMessage: 'The Admin Dashboard is for SwiftRide staff. Ask a Super Admin for an account.',
      signedOut: (_) => const AuthScreen(
        appName: 'SwiftRide Admin',
        tagline: 'Operations, verification and analytics.',
        icon: Icons.admin_panel_settings_rounded,
        bullets: ['Live operations map', 'Driver and merchant verification', 'Analytics and audit trail', 'Role-based access'],
      ),
      home: (_) => const AdminHome(),
    ),
  );
}

/// Navigation is built from the signed-in user's permissions: each section appears only when allowed.
class AdminHome extends StatelessWidget {
  const AdminHome({super.key});

  @override
  Widget build(BuildContext context) {
    final session = SwiftScope.of(context).session;
    final user = session.user!;
    final destinations = [
      if (session.can('analytics.read'))
        ShellDestination(icon: Icons.space_dashboard_outlined, selectedIcon: Icons.space_dashboard, label: 'Dashboard', builder: (_) => const DashboardScreen()),
      if (session.can('jobs.read_all'))
        ShellDestination(icon: Icons.map_outlined, selectedIcon: Icons.map, label: 'Live map', builder: (_) => const LiveOpsScreen()),
      if (session.can('jobs.read_all'))
        ShellDestination(icon: Icons.receipt_long_outlined, selectedIcon: Icons.receipt_long, label: 'Jobs', builder: (_) => const JobsScreen()),
      if (session.can('drivers.read'))
        ShellDestination(icon: Icons.badge_outlined, selectedIcon: Icons.badge, label: 'Drivers', builder: (_) => const DriversScreen()),
      if (session.can('merchants.read'))
        ShellDestination(icon: Icons.storefront_outlined, selectedIcon: Icons.storefront, label: 'Merchants', builder: (_) => const MerchantsScreen()),
      if (session.can('users.read'))
        ShellDestination(icon: Icons.people_outline, selectedIcon: Icons.people, label: 'Users', builder: (_) => const UsersScreen()),
      if (session.can('promos.manage'))
        ShellDestination(icon: Icons.local_offer_outlined, selectedIcon: Icons.local_offer, label: 'Promotions', builder: (_) => const PromotionsScreen()),
      if (session.can('pricing.manage'))
        ShellDestination(icon: Icons.price_change_outlined, selectedIcon: Icons.price_change, label: 'Pricing', builder: (_) => const PricingScreen()),
      if (session.can('audit.read'))
        ShellDestination(icon: Icons.history_outlined, selectedIcon: Icons.history, label: 'Audit log', builder: (_) => const AuditScreen()),
      if (['roles.manage', 'staff.manage', 'zones.manage', 'settings.manage'].any(session.can))
        ShellDestination(icon: Icons.shield_outlined, selectedIcon: Icons.shield, label: 'Super Admin', builder: (_) => const SuperAdminScreen()),
    ];
    return AppShell(
      title: 'SwiftRide Admin',
      destinations: destinations,
      actions: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Center(child: Text('${user.fullName} · ${titleCase(user.role)}', style: Theme.of(context).textTheme.labelLarge)),
        ),
        IconButton(tooltip: 'Change password', icon: const Icon(Icons.key_outlined), onPressed: () => showChangePasswordDialog(context)),
        const ThemeToggleButton(),
        IconButton(tooltip: 'Sign out', icon: const Icon(Icons.logout), onPressed: session.signOut),
      ],
    );
  }
}
