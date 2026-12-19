// Sign-in and authenticated calls, using the same endpoints as the main app.
// Email + password and Telegram only. Google Sign-In is deliberately not here.
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'api.dart';

const _store = FlutterSecureStorage();
const _kToken = 'lite_auth_token', _kUser = 'lite_auth_user';
String? _token;

/// The signed-in user, or null. Screens listen to this.
final session = ValueNotifier<Map<String, dynamic>?>(null);

int get myId => int.tryParse('${session.value?['id'] ?? ''}') ?? 0;
String get myName => '${session.value?['name'] ?? ''}';

class ApiError implements Exception {
  final String message;
  final int status;
  final dynamic body;
  ApiError(this.message, this.status, this.body);
  @override
  String toString() => message;
}

Future<void> loadSession() async {
  try {
    _token = await _store.read(key: _kToken);
    final u = await _store.read(key: _kUser);
    if (_token != null && u != null) session.value = jsonDecode(u) as Map<String, dynamic>;
  } catch (_) {
    _token = null;
  }
}

Future<void> _save(dynamic data) async {
  final d = data is Map ? data : const {};
  final token = d['access_token'];
  final user = d['user'];
  if (token is! String || user is! Map) throw ApiError('Sign-in failed. Please try again.', 0, data);
  _token = token;
  session.value = Map<String, dynamic>.from(user);
  try {
    await _store.write(key: _kToken, value: token);
    await _store.write(key: _kUser, value: jsonEncode(user));
  } catch (_) {}
}

Future<void> _clear() async {
  _token = null;
  session.value = null;
  try {
    await _store.delete(key: _kToken);
    await _store.delete(key: _kUser);
  } catch (_) {}
}

/// One authenticated JSON call. Throws [ApiError] on any non-2xx answer.
Future<dynamic> api(String method, String path, {Map<String, dynamic>? body, Map<String, String>? query}) async {
  final uri = Uri.parse('$apiBase$path').replace(queryParameters: query);
  final h = {
    'Accept': 'application/json',
    'X-Requested-With': 'XMLHttpRequest',
    'Origin': 'https://afromekina.com',
    if (_token != null) 'Authorization': 'Bearer $_token',
    if (method != 'GET') 'Content-Type': 'application/json',
  };
  final r = await (method == 'GET'
          ? http.get(uri, headers: h)
          : http.post(uri, headers: h, body: jsonEncode(body ?? const {})))
      .timeout(const Duration(seconds: 30));
  dynamic j;
  try {
    j = jsonDecode(r.body);
  } catch (_) {}
  if (r.statusCode == 401 && _token != null) await _clear();
  if (r.statusCode < 200 || r.statusCode >= 300) {
    final m = j is Map ? (j['message'] ?? j['error']) : null;
    throw ApiError(m is String && m.isNotEmpty ? m : 'Something went wrong. Please try again.', r.statusCode, j);
  }
  return j;
}

Future<void> login(String email, String password) async {
  final j = await api('POST', '/auth/login',
      body: {'email': email.trim(), 'password': password, 'device_name': 'Afromekina Lite'});
  await _save(j is Map ? j['data'] : null);
}

Future<void> logout() async {
  try {
    await api('POST', '/auth/logout');
  } catch (_) {}
  await _clear();
}

/// Telegram sign-in, step 1: returns [sessionToken, botUrl].
Future<List<String>> telegramStart() async {
  final j = await api('POST', '/auth/telegram/request-session');
  final d = j is Map && j['data'] is Map ? j['data'] as Map : const {};
  final t = '${d['session_token'] ?? ''}';
  if (t.isEmpty) throw ApiError('Telegram sign-in is not available right now.', 0, j);
  final url = '${d['bot_url'] ?? ''}';
  return [t, url.isEmpty ? 'https://t.me/AfromekinaAuthBot?start=auth_$t' : url];
}

/// Telegram sign-in, step 2: true once approved, false while waiting.
/// Throws if the user cancelled.
Future<bool> telegramCheck(String sessionToken) async {
  final j = await api('GET', '/auth/telegram/check-session', query: {'session_token': sessionToken});
  if (j is Map && j['status'] == 'cancelled') throw ApiError('Telegram sign-in was cancelled.', 0, j);
  final d = j is Map && j['data'] is Map ? j['data'] as Map : const {};
  if (d['access_token'] is String && d['user'] is Map) {
    await _save(d);
    return true;
  }
  return false;
}

String _firstError(dynamic j, String fallback) {
  if (j is Map) {
    final e = j['errors'];
    if (e is Map && e.isNotEmpty) {
      final v = e.values.first;
      if (v is List && v.isNotEmpty) return '${v.first}';
      if (v is String) return v;
    }
    final m = j['message'] ?? j['error'];
    if (m is String && m.isNotEmpty) return m;
  }
  return fallback;
}

/// Sign up. Returns true when the account is ready and signed in, false when
/// the server first wants the emailed code (see [verifyEmail]).
Future<bool> register(String name, String email, String phone, String password) async {
  dynamic j;
  try {
    j = await api('POST', '/auth/register', body: {
      'name': name.trim(),
      'email': email.trim(),
      'phone': phone.trim(),
      'password': password,
      'password_confirmation': password,
      'device_name': 'Afromekina Lite',
    });
  } on ApiError catch (e) {
    if (e.body is Map && e.body['status'] == 'needs_verification') return false;
    throw ApiError(_firstError(e.body, e.message), e.status, e.body);
  }
  if (j is Map && j['status'] == 'needs_verification') return false;
  final d = j is Map ? j['data'] : null;
  if (d is Map && d['access_token'] is String) {
    await _save(d);
    return true;
  }
  return false;
}

Future<void> verifyEmail(String email, String code) async {
  try {
    final j = await api('POST', '/auth/verify-email',
        body: {'email': email.trim(), 'code': code.trim(), 'device_name': 'Afromekina Lite'});
    await _save(j is Map ? j['data'] : null);
  } on ApiError catch (e) {
    throw ApiError(_firstError(e.body, e.message), e.status, e.body);
  }
}

Future<void> resendCode(String email) => api('POST', '/auth/resend-verification', body: {'email': email.trim()});

Future<void> forgotPassword(String email) async {
  try {
    await api('POST', '/auth/forgot-password', body: {'email': email.trim()});
  } on ApiError catch (e) {
    throw ApiError(_firstError(e.body, e.message), e.status, e.body);
  }
}

Future<void> resetPassword(String email, String code, String password) async {
  try {
    await api('POST', '/auth/reset-password', body: {
      'email': email.trim(),
      'code': code.trim(),
      'password': password,
      'password_confirmation': password,
    });
  } on ApiError catch (e) {
    throw ApiError(_firstError(e.body, e.message), e.status, e.body);
  }
}

/// A new id for one publish attempt, so a retry of the same post can be
/// recognised by the server (same idea as the main app).
String newClientId() {
  final r = Random.secure();
  return '${DateTime.now().millisecondsSinceEpoch}-${List.generate(12, (_) => r.nextInt(16).toRadixString(16)).join()}';
}

/// POST /listings as multipart, the same request the main app sends.
/// [photos] are (file name, bytes). Throws [ApiError] with a readable message.
Future<void> postListing(Map<String, String> fields, List<(String, List<int>)> photos, String clientId) async {
  final req = http.MultipartRequest('POST', Uri.parse('$apiBase/listings'));
  req.headers.addAll({
    'Accept': 'application/json',
    'X-Requested-With': 'XMLHttpRequest',
    'Origin': 'https://afromekina.com',
    if (_token != null) 'Authorization': 'Bearer $_token',
    'Idempotency-Key': clientId,
  });
  req.fields.addAll({...fields, 'client_uuid': clientId});
  for (final (name, bytes) in photos) {
    req.files.add(http.MultipartFile.fromBytes('images[]', bytes, filename: name));
  }
  final res = await http.Response.fromStream(await req.send().timeout(const Duration(minutes: 5)));
  dynamic j;
  try {
    j = jsonDecode(res.body);
  } catch (_) {}
  if (res.statusCode == 401 && _token != null) await _clear();
  if (res.statusCode < 200 || res.statusCode >= 300) {
    throw ApiError(_firstError(j, 'Could not post the car. Please try again.'), res.statusCode, j);
  }
}
