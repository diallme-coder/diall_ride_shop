import 'package:flutter/foundation.dart';

import 'api_client.dart';
import 'models.dart';

/// Who is signed in, and what they are allowed to do.
class Session extends ChangeNotifier {
  Session(this.api) {
    api.onSessionExpired = _clear;
  }

  final ApiClient api;
  AppUser? user;
  List<String> permissions = const [];
  Map<String, dynamic> me = const {};
  bool restoring = true;

  bool get isSignedIn => user != null;

  /// Same rules as the API: exact key, '*' or 'prefix.*'.
  bool can(String permission) => permissions.any(
        (g) => g == '*' || g == permission || (g.endsWith('.*') && permission.startsWith(g.substring(0, g.length - 1))),
      );

  Map<String, dynamic> get driverInfo => asMap(me['driver']);
  Map<String, dynamic> get merchantInfo => asMap(me['merchant']);
  Map<String, dynamic> get rewardsInfo => asMap(me['rewards']);

  Future<void> restore() async {
    await api.loadTokens();
    if (api.refreshToken != null) {
      try {
        await refreshMe();
      } catch (_) {
        await _clear();
      }
    }
    restoring = false;
    notifyListeners();
  }

  Future<void> refreshMe() async {
    final data = asMap(await api.get('/me'));
    me = data;
    user = AppUser.fromJson(asMap(data['user']));
    permissions = (data['permissions'] as List? ?? const []).map((e) => '$e').toList();
    notifyListeners();
  }

  Future<void> signIn(String identifier, String password) async {
    final data = asMap(await api.post('/auth/login', {'identifier': identifier.trim(), 'password': password}));
    await _accept(data);
  }

  Future<void> register({required String fullName, String? email, String? phone, required String password, required String role}) async {
    final data = asMap(await api.post('/auth/register', {
      'fullName': fullName.trim(),
      if (email != null && email.trim().isNotEmpty) 'email': email.trim(),
      if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
      'password': password,
      'role': role,
    }));
    await _accept(data);
  }

  Future<void> _accept(Map<String, dynamic> data) async {
    await api.saveTokens('${data['accessToken']}', '${data['refreshToken']}');
    await refreshMe();
  }

  Future<void> signOut() async {
    final token = api.refreshToken;
    if (token != null) {
      try {
        await api.post('/auth/logout', {'refreshToken': token});
      } catch (_) {/* signing out locally is enough */}
    }
    await _clear();
  }

  Future<void> _clear() async {
    await api.clearTokens();
    user = null;
    permissions = const [];
    me = const {};
    notifyListeners();
  }
}
