import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'config.dart';

class ApiException implements Exception {
  ApiException(this.status, this.message, [this.details]);
  final int status;
  final String message;
  final dynamic details;

  @override
  String toString() => message;
}

/// JSON client for the SwiftRide API: bearer auth, transparent token refresh, readable errors.
class ApiClient {
  ApiClient({http.Client? client}) : _http = client ?? http.Client();

  final http.Client _http;
  final _storage = const FlutterSecureStorage();
  static const _accessKey = 'swiftride.access';
  static const _refreshKey = 'swiftride.refresh';

  String? accessToken;
  String? refreshToken;

  /// Called when the refresh token is no longer valid (the user must sign in again).
  void Function()? onSessionExpired;
  Completer<bool>? _refreshing;

  Future<void> loadTokens() async {
    accessToken = await _storage.read(key: _accessKey);
    refreshToken = await _storage.read(key: _refreshKey);
  }

  Future<void> saveTokens(String access, String refresh) async {
    accessToken = access;
    refreshToken = refresh;
    await _storage.write(key: _accessKey, value: access);
    await _storage.write(key: _refreshKey, value: refresh);
  }

  Future<void> clearTokens() async {
    accessToken = null;
    refreshToken = null;
    await _storage.delete(key: _accessKey);
    await _storage.delete(key: _refreshKey);
  }

  Future<dynamic> get(String path, {Map<String, Object?>? query}) => _send('GET', path, query: query);
  Future<dynamic> post(String path, [Object? body]) => _send('POST', path, body: body ?? const {});
  Future<dynamic> patch(String path, Object body) => _send('PATCH', path, body: body);
  Future<dynamic> put(String path, Object body) => _send('PUT', path, body: body);
  Future<dynamic> delete(String path) => _send('DELETE', path);

  Future<dynamic> _send(String method, String path, {Object? body, Map<String, Object?>? query, bool retry = true}) async {
    final params = <String, String>{
      for (final e in (query ?? const <String, Object?>{}).entries)
        if (e.value != null && '${e.value}'.isNotEmpty) e.key: '${e.value}',
    };
    final uri = Uri.parse('${AppConfig.apiBase}$path').replace(queryParameters: params.isEmpty ? null : params);
    final request = http.Request(method, uri)
      ..headers['Accept'] = 'application/json'
      ..headers['Content-Type'] = 'application/json';
    if (accessToken != null) request.headers['Authorization'] = 'Bearer $accessToken';
    if (body != null && method != 'GET') request.body = jsonEncode(body);

    http.Response response;
    try {
      response = await http.Response.fromStream(await _http.send(request).timeout(const Duration(seconds: 25)));
    } on TimeoutException {
      throw ApiException(0, 'The server took too long to answer. Check your connection and try again.');
    } catch (_) {
      throw ApiException(0, 'Could not reach SwiftRide. Check your connection and try again.');
    }

    if (response.statusCode == 401 && retry && refreshToken != null && !path.startsWith('/auth/')) {
      if (await _refresh()) return _send(method, path, body: body, query: query, retry: false);
      onSessionExpired?.call();
    }

    final data = response.body.isEmpty ? null : _tryDecode(response.body);
    if (response.statusCode >= 400) {
      final error = data is Map ? data['error'] : null;
      throw ApiException(
        response.statusCode,
        error is Map && error['message'] != null ? '${error['message']}' : 'Request failed (${response.statusCode})',
        error is Map ? error['details'] : null,
      );
    }
    return data;
  }

  dynamic _tryDecode(String body) {
    try {
      return jsonDecode(body);
    } catch (_) {
      return null;
    }
  }

  /// One refresh at a time, even when several requests hit 401 together.
  Future<bool> _refresh() async {
    if (_refreshing != null) return _refreshing!.future;
    final completer = _refreshing = Completer<bool>();
    try {
      final data = await _send('POST', '/auth/refresh', body: {'refreshToken': refreshToken}, retry: false);
      await saveTokens('${data['accessToken']}', '${data['refreshToken']}');
      completer.complete(true);
    } catch (_) {
      await clearTokens();
      completer.complete(false);
    } finally {
      _refreshing = null;
    }
    return completer.future;
  }
}
