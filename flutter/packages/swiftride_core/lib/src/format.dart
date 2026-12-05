import 'package:flutter/material.dart';
import 'theme.dart';

String money(int cents, [String currency = 'USD']) {
  final value = (cents / 100).toStringAsFixed(2);
  return currency == 'USD' ? '\$$value' : '$currency $value';
}

String distanceLabel(num meters) {
  final miles = meters / 1609.34;
  return miles < 0.1 ? '${(meters * 3.28084).round()} ft' : '${miles.toStringAsFixed(1)} mi';
}

String durationLabel(num seconds) {
  final minutes = (seconds / 60).round();
  if (minutes < 60) return '${minutes < 1 ? 1 : minutes} min';
  return '${minutes ~/ 60} h ${minutes % 60} min';
}

String timeLabel(DateTime? t) {
  if (t == null) return '';
  final local = t.toLocal();
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  return '$hour:$minute ${local.hour < 12 ? 'AM' : 'PM'}';
}

String dateLabel(DateTime? t) {
  if (t == null) return '';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final local = t.toLocal();
  return '${months[local.month - 1]} ${local.day}, ${timeLabel(local)}';
}

String titleCase(String s) =>
    s.split(RegExp(r'[_\s]+')).where((w) => w.isNotEmpty).map((w) => w[0].toUpperCase() + w.substring(1)).join(' ');

String jobTypeLabel(String type) => switch (type) { 'ride' => 'Ride', 'food' => 'Food order', 'package' => 'Package', _ => titleCase(type) };

IconData jobTypeIcon(String type) => switch (type) {
      'ride' => Icons.directions_car_filled_outlined,
      'food' => Icons.restaurant_outlined,
      'package' => Icons.inventory_2_outlined,
      _ => Icons.local_shipping_outlined,
    };

String vehicleLabel(String vehicleClass) => switch (vehicleClass) {
      'bike' => 'Bike courier',
      'economy' => 'SwiftRide',
      'comfort' => 'Comfort',
      'xl' => 'SwiftRide XL',
      'van' => 'Van',
      _ => titleCase(vehicleClass),
    };

String vehicleBlurb(String vehicleClass) => switch (vehicleClass) {
      'bike' => 'Fastest for small items',
      'economy' => 'Affordable everyday rides',
      'comfort' => 'Newer cars, top-rated drivers',
      'xl' => 'Up to 6 seats',
      'van' => 'Large and heavy items',
      _ => '',
    };

/// What the customer sees for each status.
String statusLabel(String status, String type) => switch (status) {
      'pending_merchant' => 'Waiting for the restaurant',
      'searching' => type == 'ride' ? 'Finding your driver' : 'Finding a courier',
      'assigned' => type == 'ride' ? 'Driver assigned' : 'Courier assigned',
      'arriving' => type == 'food' ? 'Courier heading to the restaurant' : 'On the way to pickup',
      'arrived' => type == 'ride' ? 'Your driver has arrived' : 'Courier at pickup',
      'in_progress' => type == 'ride' ? 'On your trip' : 'On the way to you',
      'completed' => type == 'ride' ? 'Trip completed' : 'Delivered',
      'cancelled' => 'Cancelled',
      _ => titleCase(status),
    };

Color statusColor(String status) => switch (status) {
      'completed' || 'approved' || 'ready' || 'active' => SwiftColors.success,
      'cancelled' || 'rejected' || 'suspended' => SwiftColors.danger,
      'pending' || 'pending_merchant' || 'placed' || 'searching' => SwiftColors.warning,
      _ => SwiftColors.info,
    };
