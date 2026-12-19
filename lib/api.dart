// Read-only access to the same API the Afromekina main app uses.
// Lite only makes public GET requests here: no login, nothing is written.
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const apiBase = 'https://api.afromekina.com/api';
const storageBase = 'https://api.afromekina.com/storage';
const _headers = {'Accept': 'application/json', 'X-Requested-With': 'XMLHttpRequest'};

int _int(dynamic v) {
  if (v is int) return v;
  if (v is num) return v.round();
  final t = (v ?? '').toString().split('.').first.replaceAll(RegExp(r'[^0-9]'), '');
  return int.tryParse(t) ?? 0;
}

bool _bool(dynamic v) => v == true || v == 1 || v == '1' || v == 'true';
String _str(dynamic v) => v == null ? '' : v.toString().trim();

/// 'pickup_truck' -> 'Pickup truck'
String pretty(String s) {
  s = s.replaceAll('_', ' ').replaceAll('-', ' ').trim();
  return s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

class Car {
  final int id, year, km, price, sellerId;
  final String brand, model, fuel, gear, city, body, badge, desc, image, condition;
  final String sellerName, sellerRole, phone, status;
  final List<String> images;
  final bool negotiable, onCall;
  final bool rental, driver; // a rental car: price is per day; driver = comes with a driver
  final DateTime? created;

  const Car({
    required this.id,
    required this.brand,
    required this.model,
    required this.year,
    required this.price,
    this.km = 0,
    this.sellerId = 0,
    this.fuel = '',
    this.gear = '',
    this.city = '',
    this.body = '',
    this.badge = '',
    this.desc = '',
    this.image = '',
    this.condition = '',
    this.sellerName = '',
    this.sellerRole = '',
    this.phone = '',
    this.status = '',
    this.images = const [],
    this.negotiable = false,
    this.onCall = false,
    this.rental = false,
    this.driver = false,
    this.created,
  });

  String get name => '$brand $model'.trim();

  /// Rental ids and sale ids come from different tables, so they can clash.
  /// This key keeps them apart in saved and recently viewed lists.
  int get key => rental ? -id : id;

  /// The same keys [Car.fromJson] reads, so a saved car can be read back.
  Map<String, dynamic> toJson() => {
        'id': id,
        'brand': brand,
        'model': model,
        'year': year,
        if (rental) 'price_per_day': '$price' else 'price': '$price',
        if (rental) 'has_driver': driver,
        'mileage': km,
        'user_id': sellerId,
        'fuel_type': fuel.toLowerCase(),
        'transmission': gear.toLowerCase(),
        'location': city,
        'body_type': body.toLowerCase().replaceAll(' ', '_'),
        'description': desc,
        'primary_image_url': image,
        'image_urls': images,
        'condition': condition.toLowerCase(),
        'role_type': sellerRole.toLowerCase().replaceAll(' ', '_'),
        'phone': phone,
        'is_negotiable': negotiable,
        'is_on_call': onCall,
        'user': {'name': sellerName},
        if (created != null) 'published_at': created!.toIso8601String(),
      };

  factory Car.fromJson(Map<String, dynamic> j) {
    final car = j['car'] is Map ? j['car'] as Map : const {};
    final user = j['user'] is Map ? j['user'] as Map : const {};
    final created = DateTime.tryParse(_str(j['published_at'] ?? j['created_at']));
    final imgs = <String>[
      if (j['image_urls'] is List)
        for (final u in j['image_urls'] as List)
          if (_str(u).isNotEmpty) _str(u)
    ];
    final primary = _str(j['primary_image_url']);
    var badge = '';
    if (_bool(j['is_featured_active'])) {
      badge = 'Featured';
    } else if (_bool(user['verified_broker'])) {
      badge = 'Verified';
    } else if (created != null && DateTime.now().difference(created).inHours < 24) {
      badge = 'New today';
    }
    return Car(
      id: _int(j['id']),
      brand: _str(j['brand'] ?? car['brand']),
      model: _str(j['model'] ?? car['model']),
      year: _int(j['year'] ?? car['year']),
      price: (double.tryParse(_str(j['price'] ?? j['price_per_day'])) ?? 0).round(),
      rental: j.containsKey('price_per_day') || j['car_rental_id'] != null,
      driver: _bool(j['has_driver'] ?? j['with_driver']),
      km: _int(j['mileage']),
      sellerId: _int(j['user_id']),
      fuel: pretty(_str(j['fuel_type'])),
      gear: pretty(_str(j['transmission'])),
      city: _str(j['location']),
      body: pretty(_str(j['body_type'])),
      badge: badge,
      desc: _str(j['description']),
      image: primary.isNotEmpty ? primary : (imgs.isNotEmpty ? imgs.first : ''),
      condition: pretty(_str(j['condition'])),
      sellerName: _str(user['name']),
      sellerRole: pretty(_str(j['role_type'] ?? user['role_type'])),
      phone: _str(j['phone'] ?? j['seller_phone'] ?? user['phone']),
      status: pretty(_str(j['status'])),
      images: imgs.isNotEmpty ? imgs : [if (primary.isNotEmpty) primary],
      negotiable: _bool(j['is_negotiable']),
      onCall: _bool(j['is_on_call']),
      created: created,
    );
  }
}

class CarPage {
  final List<Car> cars;
  final int total, lastPage;
  const CarPage(this.cars, this.total, this.lastPage);
}

/// Cars from any of the list shapes the API uses:
/// a plain list, data: [...], data: {listings: [...]} or data: {data: [...]}.
List<Car> carsFrom(dynamic body) {
  dynamic d = body is Map ? body['data'] : body;
  if (d is Map) d = d['listings'] ?? d['data'];
  return [
    for (final e in d is List ? d : const [])
      if (e is Map<String, dynamic>) Car.fromJson(e)
  ];
}

CarPage _parsePage(String raw, [String key = 'listings']) {
  final body = jsonDecode(raw);
  final data = body is Map && body['data'] is Map ? body['data'] as Map : const {};
  final list = data[key] is List ? data[key] as List : const [];
  final pg = data['pagination'] is Map ? data['pagination'] as Map : const {};
  final cars = [
    for (final e in list)
      if (e is Map<String, dynamic>) Car.fromJson(e)
  ];
  return CarPage(cars, _int(pg['total']), _int(pg['last_page']));
}

String _cacheKey(Map<String, String> params) =>
    'cars:${(params.entries.map((e) => '${e.key}=${e.value}').toList()..sort()).join('&')}';

/// The first page saved from the last visit, so a screen can show at once
/// while the fresh list loads. Null when nothing is saved.
Future<CarPage?> savedCars(Map<String, String> params) async {
  try {
    final raw = (await SharedPreferences.getInstance()).getString(_cacheKey(params));
    return raw == null ? null : _parsePage(raw);
  } catch (_) {
    return null;
  }
}

/// GET /listings/filter - the same endpoint the main app's search uses.
Future<CarPage> fetchCars(
    {int page = 1, int perPage = 12, Map<String, String> params = const {}, bool save = false}) async {
  final q = {'page': '$page', 'per_page': '$perPage', 'sortBy': 'newest', ...params};
  final uri = Uri.parse('$apiBase/listings/filter').replace(queryParameters: q);
  final r = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 30));
  if (r.statusCode != 200) throw Exception('Server answered ${r.statusCode}');
  final result = _parsePage(r.body);
  if (save && page == 1) {
    SharedPreferences.getInstance().then((p) => p.setString(_cacheKey(params), r.body)).catchError((_) => false);
  }
  return result;
}

/// GET /car-rentals - cars for rent, newest first.
Future<CarPage> fetchRentals({int page = 1, int perPage = 12}) async {
  final uri = Uri.parse('$apiBase/car-rentals').replace(queryParameters: {'page': '$page', 'per_page': '$perPage'});
  final r = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 30));
  if (r.statusCode != 200) throw Exception('Server answered ${r.statusCode}');
  return _parsePage(r.body, 'rentals');
}

class Brand {
  final String name, logo;
  const Brand(this.name, this.logo);
}

List<Brand>? _brands;

/// GET /brands - cached for the life of the app.
Future<List<Brand>> fetchBrands() async {
  if (_brands != null) return _brands!;
  final r = await http.get(Uri.parse('$apiBase/brands'), headers: _headers).timeout(const Duration(seconds: 30));
  if (r.statusCode != 200) throw Exception('Server answered ${r.statusCode}');
  final body = jsonDecode(r.body);
  final data = body is Map ? body['data'] : null;
  final list = data is Map && data['brands'] is List ? data['brands'] as List : (data is List ? data : const []);
  _brands = [
    for (final b in list)
      if (b is Map && _str(b['brand_name']).isNotEmpty)
        Brand(_str(b['brand_name']), _str(b['brand_logo']).isEmpty ? '' : '$storageBase/${_str(b['brand_logo'])}')
  ];
  return _brands!;
}
