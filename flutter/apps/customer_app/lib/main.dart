import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

import 'home.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    SwiftApp(
      title: 'SwiftRide',
      allow: (s) => s.can('jobs.create'),
      deniedMessage: 'This is the SwiftRide customer app. Drivers and restaurants have their own apps.',
      signedOut: (_) => const AuthScreen(
        appName: 'SwiftRide',
        tagline: 'Rides, food and packages — one app.',
        icon: Icons.bolt_rounded,
        registerRole: 'customer',
        bullets: ['Book a ride in seconds', 'Order from local restaurants', 'Send packages across town', 'Earn points on every trip'],
      ),
      home: (_) => const CustomerHome(),
    ),
  );
}
