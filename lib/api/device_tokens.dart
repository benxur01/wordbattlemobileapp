import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'models.dart';

/// What shows the server that this phone has signed in to an account before,
/// for every account that has. A sign-in with one is counted apart from those of
/// strangers, who could otherwise keep the player out by failing at the
/// password on purpose. It opens nothing: the password is asked for all the
/// same, and a sign-in without one is what it always was.
///
/// They are kept where the session is and outlive it, since the sign-in after a
/// sign-out is the one they are for. Only [forget] takes one away.
class DeviceTokens {
  static const _key = 'wb_devices';
  static const _storage = FlutterSecureStorage();

  /// More accounts than anybody signs in to on one phone. Past it the one that
  /// was signed in to the longest ago is forgotten.
  static const _most = 10;

  /// The one for the account called [nickname], and never that of another.
  Future<String?> forNickname(String nickname) async {
    final name = _spelled(nickname);
    for (final device in (await _read()).values) {
      if (name.isNotEmpty && device['name'] == name) return device['token'];
    }
    return null;
  }

  Future<String?> forAccount(int userId) async => (await _read())['$userId']?['token'];

  Future<void> keep(int userId, String? nickname, String token) => _change((devices) {
        final name = _spelled(nickname);
        // A nickname can have been another account's before.
        for (final device in devices.values) {
          if (device['name'] == name) device['name'] = '';
        }
        // Last in, and so the last to go.
        devices.remove('$userId');
        devices['$userId'] = {'name': name, 'token': token};
        while (devices.length > _most) {
          devices.remove(devices.keys.first);
        }
      });

  /// Follows a nickname that has changed: the next sign-in asks by the new one.
  Future<void> rename(UserDto user) async {
    final device = (await _read())['${user.id}'];
    if (device == null || device['name'] == _spelled(user.nickname)) return;
    await keep(user.id, user.nickname, device['token']!);
  }

  /// For an account that is no more.
  Future<void> forget(int userId) => _change((devices) => devices.remove('$userId'));

  /// As the server reads a nickname that is typed in.
  static String _spelled(String? nickname) => (nickname ?? '').trim().toLowerCase();

  /// By account id, the one signed in to last at the end.
  Future<Map<String, Map<String, String>>> _read() async {
    try {
      final stored = await _storage.read(key: _key);
      if (stored == null) return {};
      return {
        for (final MapEntry(:key, :value) in (jsonDecode(stored) as Map<String, dynamic>).entries)
          key: Map<String, String>.from(value as Map),
      };
    } catch (_) {
      // Not worth keeping anybody from signing in: they do so as on a new phone.
      return {};
    }
  }

  Future<void> _change(void Function(Map<String, Map<String, String>> devices) change) async {
    final devices = await _read();
    change(devices);
    try {
      await _storage.write(key: _key, value: jsonEncode(devices));
    } catch (_) {
      // As above.
    }
  }
}
