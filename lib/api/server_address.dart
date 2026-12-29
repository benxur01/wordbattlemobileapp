import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'address_signature.dart';
import 'api_config.dart';

/// Which address the server is at right now.
///
/// Until there is a domain the server stands behind a free tunnel, whose
/// address changes every time the tunnel is opened again, or on a free hosting
/// that has a name of its own to give it. Compiled in, it broke
/// every installed copy on each change. So a build may be told of a small public
/// file that says where the server is, `{"api": "https://…", "t": …, "sig": …}`:
///
///   --dart-define=WB_ADDRESS_URL=https://…/server.json
///   --dart-define=WB_ADDRESS_KEYS=C41F…,D90A…
///
/// The file is written by `tool/tunnel/`. The address in use is the one read
/// from it last, or else the last one from it that the server has answered at,
/// or else `WB_API`. Without the define there is no file, nothing is asked or
/// remembered, and the address is `WB_API` — which is all it takes to be rid of
/// this once there is a domain. The web build never looks either: it is opened
/// from the server's own address.
///
/// Whoever the app follows is sent the players' passwords, and the file lies
/// where others may come to write. So what it says counts only with the owner's
/// signature, see [AddressKeys], and never once something later has been seen.
/// Without a key to check that against the file is not looked at: such a build
/// is one without the file. On top of that it is held to one form of answer, see
/// [accept], and it is asked with a client of its own, which has never been told
/// the session token.
class ServerAddress extends ChangeNotifier {
  ServerAddress({
    String source = const String.fromEnvironment('WB_ADDRESS_URL'),
    String keys = const String.fromEnvironment('WB_ADDRESS_KEYS'),
    String hosts = const String.fromEnvironment('WB_ADDRESS_HOSTS', defaultValue: 'trycloudflare.com,onrender.com'),
    this.compiled = ApiConfig.compiledUrl,
    http.Client Function()? client,
  })  : _source = _sourceFrom(source),
        _keys = AddressKeys(keys),
        _hosts = [
          for (final host in hosts.toLowerCase().split(','))
            if (host.trim().isNotEmpty) host.trim(),
        ],
        _newClient = client ?? http.Client.new;

  /// The one the app goes by. Tests put their own in its place.
  static ServerAddress instance = ServerAddress();

  /// The last address from the file that the server has answered at, with its
  /// time and its signature: what is kept on the phone is believed no more than
  /// what comes from outside.
  @visibleForTesting
  static const prefsKey = 'wb_server_address';

  /// The latest one the file has named, answered at or not. Nothing older is
  /// followed again.
  @visibleForTesting
  static const latestKey = 'wb_server_address_latest';

  /// Two looks are never closer than this. GitHub hands out the same copy of a
  /// file for about five minutes, so asking more often would only be a load.
  @visibleForTesting
  static const spacing = Duration(seconds: 45);

  /// What the pause between looks that change nothing grows to.
  static const _longestPause = Duration(seconds: 120);

  /// How long the first request of a new install is held for the file.
  @visibleForTesting
  static const firstWait = Duration(seconds: 3);

  static const _fileTimeout = Duration(seconds: 5);
  static const _maxFileBytes = 2048;

  /// `WB_API`, as the build was given it.
  final String compiled;

  final Uri? _source;
  final AddressKeys _keys;
  final List<String> _hosts;
  final http.Client Function() _newClient;

  late String _inUse = compiled;
  SignedAddress? _fetched;
  SignedAddress? _remembered;
  SignedAddress? _latest;

  Future<void>? _started;
  Future<void>? _looking;
  Timer? _spacing;
  Timer? _pause;
  int _misses = 0;
  bool _lost = false;
  bool _away = false;
  bool _disposed = false;

  bool get enabled => _source != null && !_keys.isEmpty;

  String get current => _inUse;

  static Uri? _sourceFrom(String url) {
    if (kIsWeb) return null;
    final uri = Uri.tryParse(url.trim());
    return uri != null && uri.isScheme('https') && uri.host.isNotEmpty ? uri : null;
  }

  // Matched against the whole text rather than taken apart by [Uri]: a port, a
  // user name, a path, a space or a letter that only looks like another has no
  // place in it, and what is not here cannot be read in two ways.
  static final _form = RegExp(r'^https://((?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]*[a-z0-9])$');

  /// The address [said] is, or null when it is not one to send a password to:
  /// `https://`, a host and nothing more, the host being below one of those in
  /// `WB_ADDRESS_HOSTS` or the very one `WB_API` names. The file's own host is
  /// never it, whatever the list says.
  @visibleForTesting
  String? accept(Object? said) {
    if (said is! String || said.length > 200) return null;
    final host = _form.firstMatch(said)?.group(1);
    if (host == null || host == _source?.host) return null;
    final own = Uri.tryParse(compiled);
    if (own != null && own.isScheme('https') && host == own.host) return said;
    return _hosts.any((allowed) => host.endsWith('.$allowed')) ? said : null;
  }

  /// The same, for one that comes with a signature: null unless one of the
  /// owner's keys has signed it.
  SignedAddress? _genuine(Object? json) {
    final said = SignedAddress.fromJson(json);
    return said != null && accept(said.api) != null && _keys.hold(said) ? said : null;
  }

  /// Done when there is an address worth trying.
  ///
  /// With one remembered that is at once, and the file is read behind the
  /// player's back. Without one `WB_API` is all there is, and it may have been
  /// dead for weeks, so the file is waited for — [firstWait] and no longer.
  Future<void> ready() => _started ??= enabled ? _start() : _doWithout();

  Future<void> _doWithout() async {
    if (kDebugMode && _source != null) {
      debugPrint('WB_ADDRESS_URL is set and WB_ADDRESS_KEYS holds no key: no address from the file will be '
          'accepted, and the server is only looked for at $compiled. See tool/tunnel/README.md.');
    }
  }

  Future<void> _start() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _remembered = _kept(prefs, prefsKey);
      _latest = _kept(prefs, latestKey);
    } catch (_) {
      // Nothing remembered, then.
    }
    if (_disposed) return;
    final remembered = _remembered;
    if (remembered != null) {
      if (remembered.follows(_latest)) _latest = remembered;
      _use(remembered.api);
    }
    final look = _look();
    if (remembered == null) await look.timeout(firstWait, onTimeout: () {});
  }

  SignedAddress? _kept(SharedPreferences prefs, String key) {
    try {
      return _genuine(jsonDecode(prefs.getString(key) ?? 'null'));
    } catch (_) {
      // Not what this version writes: the bare address of an earlier one.
      return null;
    }
  }

  /// The server has answered at [asked]. Only now is an address from the file
  /// worth remembering.
  void answered(String asked) {
    if (!enabled || asked != _inUse) return;
    _lost = false;
    _misses = 0;
    final fetched = _fetched;
    if (fetched == null || asked != fetched.api || fetched.t == _remembered?.t) return;
    _remembered = fetched;
    unawaited(_keep(prefsKey, fetched));
  }

  Future<void> _keep(String key, SignedAddress address) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, jsonEncode(address));
    } catch (_) {
      // The next launch waits for the file again, and that is all.
    }
  }

  /// There was no server at [asked]: the file is looked at again, unless that
  /// was done a moment ago, and from here on every so often until the server
  /// answers. Done when that look is; [current] says what came of it.
  Future<void> unreachable(String asked) async {
    // Somebody else's failure has moved the app on already.
    if (!enabled || asked != _inUse) return;
    _lost = true;
    if (_looking == null && (_pause?.isActive ?? false)) return;
    await _look();
  }

  /// Whether the app is out of the player's sight. Nothing is looked up for
  /// nobody, and coming back to a server that was lost is a reason to look
  /// without sitting out the rest of a long pause.
  set away(bool away) {
    if (away == _away) return;
    _away = away;
    if (!away && _lost && !(_spacing?.isActive ?? false)) unawaited(_look());
  }

  Future<void> _look() => _looking ??= _lookOnce().whenComplete(() => _looking = null);

  Future<void> _lookOnce() async {
    _pause?.cancel();
    _spacing?.cancel();
    _spacing = Timer(spacing, () {});
    var found = await _fetch();
    if (_disposed) return;
    if (found != null && !found.follows(_latest)) found = null;
    if (found != null) {
      _fetched = found;
      if (found.t != _latest?.t) unawaited(_keep(latestKey, found));
      _latest = found;
    }
    final moved = found != null && found.api != _inUse;
    _misses = moved ? 0 : _misses + 1;
    final pause = spacing * (1 << (_misses - 1).clamp(0, 4));
    _pause = Timer(pause < _longestPause ? pause : _longestPause, () {
      if (_lost && !_away) unawaited(_look());
    });
    if (moved) _use(found.api);
  }

  void _use(String address) {
    if (address == _inUse) return;
    _inUse = address;
    notifyListeners();
  }

  /// What the file says, or null when it could not be had or does not say
  /// anything the app would follow.
  Future<SignedAddress?> _fetch() async {
    final client = _newClient();
    try {
      return await _read(client).timeout(_fileTimeout);
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  Future<SignedAddress?> _read(http.Client client) async {
    // Followed nowhere: a redirect is somebody else answering for the file.
    final response = await client.send(http.Request('GET', _source!)..followRedirects = false);
    if (response.statusCode != 200) return null;
    final bytes = <int>[];
    await for (final chunk in response.stream) {
      bytes.addAll(chunk);
      if (bytes.length > _maxFileBytes) return null;
    }
    return _genuine(jsonDecode(utf8.decode(bytes)));
  }

  @override
  void dispose() {
    _disposed = true;
    _spacing?.cancel();
    _pause?.cancel();
    super.dispose();
  }
}
