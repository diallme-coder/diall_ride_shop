import 'package:flutter/material.dart';
import 'theme.dart';

/// SwiftRide operates in Guinea: amounts are Guinean francs unless a currency says otherwise.
const String kCurrency = 'GNF';

/// Digits after the decimal point. Amounts are stored as integers in the minor unit,
/// and GNF has none, so 25000 means 25 000 GNF; USD amounts are cents.
int currencyExponent(String currency) => switch (currency.toUpperCase()) { 'GNF' || 'XOF' || 'JPY' => 0, _ => 2 };

String _group(String digits) => digits.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '\u202F');

/// "25 000 GNF", "\$10.00".
String money(int amount, [String currency = kCurrency]) {
  final exp = currencyExponent(currency);
  final value = amount / _pow10(exp);
  if (currency == 'USD') return '\$${value.toStringAsFixed(2)}';
  final parts = value.abs().toStringAsFixed(exp).split('.');
  final text = _group(parts[0]) + (parts.length > 1 ? ',${parts[1]}' : '');
  return '${amount < 0 ? '-' : ''}$text $currency';
}

int _pow10(int exp) => exp == 0 ? 1 : 100;

/// An amount as typed in a form field ("25000", "10.50").
String amountInput(int amount, [String currency = kCurrency]) {
  final exp = currencyExponent(currency);
  return (amount / _pow10(exp)).toStringAsFixed(exp);
}

/// Parses what was typed in a money field back to minor units. Spaces and commas are allowed.
int? parseAmount(String text, [String currency = kCurrency]) {
  final cleaned = text.trim().replaceAll(RegExp(r'[\s\u202F]'), '').replaceAll(',', '.');
  final value = double.tryParse(cleaned);
  return value == null ? null : (value * _pow10(currencyExponent(currency))).round();
}

String distanceLabel(num meters) => meters < 1000 ? '${meters.round()} m' : '${(meters / 1000).toStringAsFixed(1)} km';

String durationLabel(num seconds) {
  final minutes = (seconds / 60).round();
  if (minutes < 60) return '${minutes < 1 ? 1 : minutes} min';
  return '${minutes ~/ 60} h ${minutes % 60} min';
}

String timeLabel(DateTime? t) {
  if (t == null) return '';
  final local = t.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
}

String dateLabel(DateTime? t) {
  if (t == null) return '';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final local = t.toLocal();
  return '${local.day} ${months[local.month - 1]}, ${timeLabel(local)}';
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
      'bike' => 'Moto',
      'economy' => 'SwiftRide',
      'comfort' => 'Comfort',
      'xl' => 'SwiftRide XL',
      'van' => 'Van',
      _ => titleCase(vehicleClass),
    };

String vehicleBlurb(String vehicleClass) => switch (vehicleClass) {
      'bike' => 'Fastest through traffic',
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
