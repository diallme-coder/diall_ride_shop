import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

import 'documents.dart';
import 'drive.dart';
import 'earnings.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    SwiftApp(
      title: 'SwiftRide Driver',
      allow: (s) => s.can('jobs.fulfil'),
      deniedMessage: 'This app is for SwiftRide drivers and couriers. Sign up as a driver to continue.',
      signedOut: (_) => const AuthScreen(
        appName: 'SwiftRide Driver',
        tagline: 'Drive, deliver and earn on your schedule.',
        icon: Icons.local_taxi_rounded,
        registerRole: 'driver',
        bullets: ['Rides, food and package jobs', 'See your earnings before you accept', 'Weekly earnings summary'],
      ),
      home: (_) => const DriverHome(),
    ),
  );
}

class DriverHome extends StatelessWidget {
  const DriverHome({super.key});

  @override
  Widget build(BuildContext context) {
    return AppShell(
      title: 'SwiftRide Driver',
      actions: const [ThemeToggleButton()],
      destinations: [
        ShellDestination(icon: Icons.navigation_outlined, selectedIcon: Icons.navigation, label: 'Drive', builder: (_) => const DriveScreen()),
        ShellDestination(icon: Icons.account_balance_wallet_outlined, selectedIcon: Icons.account_balance_wallet, label: 'Earnings', builder: (_) => const EarningsScreen()),
        ShellDestination(icon: Icons.badge_outlined, selectedIcon: Icons.badge, label: 'Account', builder: (_) => const DocumentsScreen()),
      ],
    );
  }
}
