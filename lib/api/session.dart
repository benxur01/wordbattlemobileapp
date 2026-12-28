import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../utils/favorite_words_store.dart';
import '../utils/rare_letter_drill.dart';
import 'api_client.dart';
import 'api_exception.dart';
import 'device_tokens.dart';
import 'models.dart';

/// Remembers the login between launches. The token is all that is stored of it;
/// everything else is fetched fresh, so a stale profile can never be shown.
/// The [devices] are kept beside it, and stay when the login goes.
///
/// It lives in the Keychain on iOS and in Keystore-backed encrypted storage on
/// Android rather than in `shared_preferences`, which is a plain XML file any
/// process with the app's data directory — a backup, a rooted phone — can read.
class Session {
  Session(this._api);

  static const _tokenKey = 'wb_token';
  static const _storage = FlutterSecureStorage();

  final ApiClient _api;
  final DeviceTokens devices = DeviceTokens();
  UserDto? user;

  bool get isLoggedIn => _api.token != null;

  /// True when a stored token was accepted, false when there was none or the
  /// server refused the one there was.
  ///
  /// Throws [ApiException] when the check could not be made at all. That
  /// distinction is the whole point: this used to swallow every failure and
  /// forget the token, so opening the app with no signal — a lift, a tunnel, a
  /// server restart — logged the player out for good and dropped the Google
  /// account link with it. Only a token the server actively rejects is worth
  /// forgetting; a network that is merely down says nothing about it, and the
  /// caller shows the offline screen and retries instead.
  Future<bool> restore() async {
    final token = await _storage.read(key: _tokenKey);
    if (token == null || token.isEmpty) {
      // Nobody is signed in, so there is nobody for these words to belong to:
      // versions that signed out without clearing them left them behind.
      await _clearWords();
      return false;
    }

    _api.token = token;
    try {
      final loaded = await _api.me();
      user = loaded;
      await devices.rename(loaded);
      return true;
    } on ApiException catch (e) {
      if (!e.endsSession) rethrow;
      // Expired, revoked, or the account is gone: start over at onboarding.
      await clear();
      return false;
    }
  }

  Future<void> save(String token, UserDto loggedIn, {String? deviceToken}) async {
    _api.token = token;
    user = loggedIn;
    if (deviceToken != null) await devices.keep(loggedIn.id, loggedIn.nickname, deviceToken);
    await _storage.write(key: _tokenKey, value: token);
  }

  /// Forgets the player, however their session ended, along with the words the
  /// practice screen keeps on the phone for them. The next one to sign in here
  /// may be somebody else, and used to be shown the favourites of the last.
  Future<void> clear() async {
    _api.token = null;
    user = null;
    await _storage.delete(key: _tokenKey);
    await _clearWords();
  }

  Future<void> _clearWords() async {
    await FavoriteWordsStore.clear();
    await RareLetterDrillHelper.clearProgress();
  }

  String? get token => _api.token;
}
