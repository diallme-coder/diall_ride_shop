// Plain data classes for API payloads. Parsing is defensive: the apps should not crash on a missing field.


import 'format.dart' show kCurrency;
int asInt(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
double? asDouble(dynamic v) => v == null ? null : (v is num ? v.toDouble() : double.tryParse('$v'));
DateTime? asDate(dynamic v) => v == null ? null : DateTime.tryParse('$v');
Map<String, dynamic> asMap(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Map<String, dynamic>> asMapList(dynamic v) => v is List ? v.map(asMap).toList() : <Map<String, dynamic>>[];

class GeoPoint {
  const GeoPoint(this.lat, this.lng);
  final double lat;
  final double lng;
}

class Place {
  const Place({required this.address, required this.lat, required this.lng, this.label});
  final String address;
  final double lat;
  final double lng;
  final String? label;

  factory Place.fromJson(Map<String, dynamic> j) =>
      Place(address: '${j['address'] ?? ''}', lat: asDouble(j['lat']) ?? 0, lng: asDouble(j['lng']) ?? 0, label: j['label'] as String?);

  Map<String, dynamic> toJson() => {'address': address, 'lat': lat, 'lng': lng};
  GeoPoint get point => GeoPoint(lat, lng);
}

class AppUser {
  AppUser({required this.id, required this.role, required this.fullName, this.email, this.phone, this.avatarUrl, this.themePref = 'system'});
  final String id;
  final String role;
  final String fullName;
  final String? email;
  final String? phone;
  final String? avatarUrl;
  final String themePref;

  String get firstName => fullName.split(' ').first;

  factory AppUser.fromJson(Map<String, dynamic> j) => AppUser(
        id: '${j['id']}',
        role: '${j['role']}',
        fullName: '${j['fullName'] ?? ''}',
        email: j['email'] as String?,
        phone: j['phone'] as String?,
        avatarUrl: j['avatarUrl'] as String?,
        themePref: '${j['themePref'] ?? 'system'}',
      );
}

class JobDriver {
  JobDriver({required this.id, required this.name, this.phone, this.rating, this.location, this.heading, this.vehicle, this.plate});
  final String id;
  final String name;
  final String? phone;
  final double? rating;
  final GeoPoint? location;
  final double? heading;
  final String? vehicle;
  final String? plate;

  factory JobDriver.fromJson(Map<String, dynamic> j) {
    final loc = asMap(j['location']);
    final v = asMap(j['vehicle']);
    return JobDriver(
      id: '${j['id']}',
      name: '${j['name'] ?? 'Driver'}',
      phone: j['phone'] as String?,
      rating: asDouble(j['rating']),
      location: loc.isEmpty ? null : GeoPoint(asDouble(loc['lat']) ?? 0, asDouble(loc['lng']) ?? 0),
      heading: asDouble(loc['heading']),
      vehicle: v.isEmpty ? null : [v['color'], v['make'], v['model']].whereType<String>().join(' '),
      plate: v['plate'] as String?,
    );
  }

  JobDriver withLocation(GeoPoint p, double? heading) =>
      JobDriver(id: id, name: name, phone: phone, rating: rating, location: p, heading: heading, vehicle: vehicle, plate: plate);
}

class FoodLine {
  FoodLine(this.name, this.quantity, this.unitPriceCents);
  final String name;
  final int quantity;
  final int unitPriceCents;
}

class Job {
  Job(this.raw)
      : id = '${raw['id']}',
        code = '${raw['code'] ?? ''}',
        type = '${raw['type']}',
        status = '${raw['status']}',
        nextStatuses = (raw['nextStatuses'] as List? ?? const []).map((e) => '$e').toList(),
        vehicleClass = '${raw['vehicleClass'] ?? ''}',
        pickup = Place.fromJson(asMap(raw['pickup'])),
        dropoff = Place.fromJson(asMap(raw['dropoff'])),
        driver = raw['driver'] == null ? null : JobDriver.fromJson(asMap(raw['driver']));

  final Map<String, dynamic> raw;
  final String id;
  final String code;
  final String type;
  final String status;
  final List<String> nextStatuses;
  final String vehicleClass;
  final Place pickup;
  final Place dropoff;
  JobDriver? driver;

  Map<String, dynamic> get _fare => asMap(raw['fare']);
  Map<String, dynamic> get _route => asMap(raw['route']);
  Map<String, dynamic> get _customer => asMap(raw['customer']);
  Map<String, dynamic> get _merchant => asMap(raw['merchant']);
  Map<String, dynamic> get _food => asMap(raw['food']);
  Map<String, dynamic> get _package => asMap(raw['package']);

  String get currency => '${_fare['currency'] ?? kCurrency}';
  int get estimateCents => asInt(_fare['estimateCents']);
  int get discountCents => asInt(_fare['discountCents']);
  int? get finalCents => _fare['finalCents'] == null ? null : asInt(_fare['finalCents']);
  int get payableCents => finalCents ?? (estimateCents - discountCents);
  double get surge => asDouble(_fare['surgeMultiplier']) ?? 1;
  int get distanceM => asInt(_route['distanceM']);
  int get durationS => asInt(_route['durationS']);
  String? get polyline => _route['polyline'] as String?;
  String get paymentMethod => '${asMap(raw['payment'])['method'] ?? 'cash'}';
  DateTime? get requestedAt => asDate(asMap(raw['timestamps'])['requestedAt']);
  DateTime? get completedAt => asDate(asMap(raw['timestamps'])['completedAt']);
  String? get cancelReason => raw['cancelReason'] as String?;
  String get customerName => '${_customer['name'] ?? ''}';
  String? get customerPhone => _customer['phone'] as String?;
  String? get customerId => _customer['id'] as String?;

  String? get merchantName => _merchant['name'] as String?;
  String? get merchantOrderStatus => _merchant['orderStatus'] as String?;
  int? get prepEtaMin => _merchant['prepEtaMin'] == null ? null : asInt(_merchant['prepEtaMin']);
  List<FoodLine> get foodItems => asMapList(_food['items'])
      .map((i) => FoodLine('${i['name']}', asInt(i['quantity']), asInt(i['unitPriceCents'])))
      .toList();
  int get subtotalCents => asInt(_food['subtotalCents']);
  int get deliveryFeeCents => asInt(_food['deliveryFeeCents']);
  int get serviceFeeCents => asInt(_food['serviceFeeCents']);

  String? get recipientName => _package['recipientName'] as String?;
  String? get recipientPhone => _package['recipientPhone'] as String?;
  String? get packageSize => _package['size'] as String?;
  String? get deliveryPin => _package['deliveryPin'] as String?;

  bool get isActive => status != 'completed' && status != 'cancelled';
  bool get canCancel => nextStatuses.contains('cancelled');

  /// Where the courier is heading now.
  Place get currentTarget => status == 'in_progress' ? dropoff : pickup;

  static const progression = ['searching', 'assigned', 'arriving', 'arrived', 'in_progress', 'completed'];
  int get progressStep {
    if (status == 'pending_merchant') return 0;
    final i = progression.indexOf(status);
    return i < 0 ? 0 : i;
  }
}

class MenuItemModel {
  MenuItemModel(this.raw);
  final Map<String, dynamic> raw;
  String get id => '${raw['id']}';
  String? get categoryId => raw['categoryId'] as String?;
  String get name => '${raw['name']}';
  String get description => '${raw['description'] ?? ''}';
  int get priceCents => asInt(raw['priceCents']);
  bool get isAvailable => raw['isAvailable'] != false;
  String? get imageUrl => raw['imageUrl'] as String?;
}

class MenuCategoryModel {
  MenuCategoryModel(this.id, this.name, this.items);
  final String? id;
  final String name;
  final List<MenuItemModel> items;
}

class Merchant {
  Merchant(this.raw);
  final Map<String, dynamic> raw;
  String get id => '${raw['id']}';
  String get name => '${raw['name']}';
  String get description => '${raw['description'] ?? ''}';
  List<String> get cuisines => (raw['cuisines'] as List? ?? const []).map((e) => '$e').toList();
  String get address => '${raw['address'] ?? ''}';
  double get lat => asDouble(raw['lat']) ?? 0;
  double get lng => asDouble(raw['lng']) ?? 0;
  bool get isOpen => raw['isOpen'] == true;
  int get prepTimeMin => asInt(raw['prepTimeMin']);
  double get rating => asDouble(raw['rating']) ?? 5;
  int get ratingCount => asInt(raw['ratingCount']);
  int? get distanceM => raw['distanceM'] == null ? null : asInt(raw['distanceM']);
  String get status => '${raw['status'] ?? ''}';
  String? get logoUrl => raw['logoUrl'] as String?;
  String? get coverUrl => raw['coverUrl'] as String?;
  double get commissionRate => asDouble(raw['commissionRate']) ?? 0;
  List<MenuCategoryModel> get menu => asMapList(raw['menu'])
      .map((c) => MenuCategoryModel(c['id'] as String?, '${c['name']}', asMapList(c['items']).map(MenuItemModel.new).toList()))
      .toList();
}

class Offer {
  Offer(this.raw);
  final Map<String, dynamic> raw;
  String get offerId => '${raw['offerId']}';
  String get jobId => '${raw['jobId']}';
  String get type => '${raw['type']}';
  String get vehicleClass => '${raw['vehicleClass'] ?? ''}';
  String get pickupAddress => '${raw['pickupAddress'] ?? ''}';
  String get dropoffAddress => '${raw['dropoffAddress'] ?? ''}';
  int get distanceToPickupM => asInt(raw['distanceToPickupM']);
  int get tripDistanceM => asInt(raw['tripDistanceM']);
  int get tripDurationS => asInt(raw['tripDurationS']);
  int? get earningsCents => raw['estimatedEarningsCents'] == null ? null : asInt(raw['estimatedEarningsCents']);
  String get currency => '${raw['currency'] ?? kCurrency}';
  DateTime get expiresAt => asDate(raw['expiresAt']) ?? DateTime.now().add(const Duration(seconds: 20));
}

class QuoteOption {
  QuoteOption(this.raw);
  final Map<String, dynamic> raw;
  String get vehicleClass => '${raw['vehicleClass']}';
  int get totalCents => asInt(raw['totalCents']);
  Map<String, dynamic> get breakdown => asMap(raw['breakdown']);
  double get surge => asDouble(breakdown['surgeMultiplier']) ?? 1;
}

class Quote {
  Quote(this.raw);
  final Map<String, dynamic> raw;
  String get currency => '${raw['currency'] ?? kCurrency}';
  int get distanceM => asInt(asMap(raw['route'])['distanceM']);
  int get durationS => asInt(asMap(raw['route'])['durationS']);
  String? get polyline => asMap(raw['route'])['polyline'] as String?;
  List<QuoteOption> get options => asMapList(raw['options']).map(QuoteOption.new).toList();
}
