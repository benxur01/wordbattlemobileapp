import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'api_config.dart';
import 'api_exception.dart';
import 'http_connect.dart';
import 'server_address.dart';

/// The REST plumbing every client in this app shares: the bearer header on each
/// call, a timeout that fails instead of hanging, and the rule that turns a
/// non-2xx response into an [ApiException] carrying the server's own
/// `{code, message}`.
///
/// Lifted out of `ApiClient` unchanged when the admin panel arrived, rather than
/// copied into it. The copy would have been a second place for the 401 rule to
/// drift, and that rule is the one that tells a dead session apart from a call
/// that merely failed.
class RestTransport {
  RestTransport({http.Client? httpClient}) : _http = httpClient ?? newHttpClient(connectWithin: _connectTimeout);

  final http.Client _http;

  /// The JWT sent with every call. Null before login and after logout.
  String? token;

  /// Sent with every call as well: the panel's pass, and nothing in the game.
  final Map<String, String> extraHeaders = {};

  static const _timeout = Duration(seconds: 10);

  /// For what is not to be sent twice: an answer given up on is an account
  /// opened, or a password changed, that nobody was told of. A small server that
  /// has only just woken may need this long for the first of them.
  static const _writeTimeout = Duration(seconds: 25);

  /// Of either, this much for getting through at all.
  static const _connectTimeout = Duration(seconds: 7);

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
        ...extraHeaders,
      };

  /// [repeatable] is for a call that changes nothing on the server, and may be
  /// made a second time when the server turns out to have moved — see [_follow].
  Future<dynamic> send(Future<http.Response> Function() request, {bool repeatable = false}) async {
    final address = ServerAddress.instance;
    // Release builds are HTTPS-only (see [ApiConfig.isCleartext]). One built
    // without `--dart-define=WB_API=https://…` is left on the http:// default,
    // and every call would fail as a dead network, telling the player to check
    // an internet connection that is fine. The socket needs no check of its
    // own: it is only dialed once a call through here has succeeded.
    if (kReleaseMode && !address.enabled && ApiConfig.isCleartext) {
      throw ApiException(
          'insecure_server', "Server manzili sozlanmagan (WB_API). Ilova HTTPS serverga yo'naltirilmagan.");
    }
    final http.Response response;
    try {
      response = address.enabled
          ? await _follow(address, request, repeatable: repeatable)
          : await request().timeout(repeatable ? _timeout : _writeTimeout);
    } on TimeoutException catch (e) {
      throw ApiException.noAnswer(e);
    } on _NobodyThere catch (e) {
      throw e.frontDoor ? ApiException.noAnswer(e) : ApiException.network(e);
    } catch (e) {
      throw ApiException.network(e);
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (response.bodyBytes.isEmpty) return null;
      try {
        return jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        // A page for people to look at while the server starts.
        if (_isPage(response)) throw ApiException.noAnswer();
        // Not passed on: it quotes what it could not read, the answer to a login
        // holds the token, and an error nobody catches ends up in the phone's log.
        throw ApiException('bad_answer', "Server javobini o'qib bo'lmadi");
      }
    }

    String code = 'http_${response.statusCode}';
    String message =
        _isFrontDoor(response) ? ApiException.noAnswerMessage : 'Server xatosi (${response.statusCode})';
    try {
      final body = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      code = (body['code'] as String?) ?? code;
      message = (body['message'] as String?) ?? message;
    } catch (_) {
      // non-JSON error body — keep the generic message
    }
    throw ApiException(code, message, statusCode: response.statusCode);
  }

  /// The same request in a build that looks its server up.
  ///
  /// Nobody at the address is a reason to read the file again, and an answer is
  /// not, whatever it says. Where the file names another address, what only
  /// reads is asked again there. The rest is left to the player: a request the
  /// answer to was lost may have been carried out, and it is the same server.
  Future<http.Response> _follow(
    ServerAddress address,
    Future<http.Response> Function() request, {
    required bool repeatable,
  }) async {
    await address.ready();
    for (var last = !repeatable;; last = true) {
      final asked = address.current;
      try {
        // The file could not be had yet, and `WB_API` is not one to go to.
        if (kReleaseMode && ApiConfig.isCleartext) throw const _NobodyThere();
        final response = await request().timeout(repeatable ? _timeout : _writeTimeout);
        if (response.statusCode == 530) throw const _NobodyThere();
        if (_isFrontDoor(response) || _isPage(response)) throw const _NobodyThere(frontDoor: true);
        address.answered(asked);
        return response;
      } catch (_) {
        final looked = address.unreachable(asked);
        if (last) {
          unawaited(looked);
          rethrow;
        }
        await looked;
        if (address.current == asked) rethrow;
      }
    }
  }

  /// The answer of whatever stands in front of the server, for a server that is
  /// not up: a tunnel nobody is at the other end of, or a hosting that is still
  /// starting it. The server's errors all carry a `code`, so a 502 with one is
  /// the server's. Cloudflare's 530, for a tunnel that is gone, is another matter:
  /// nothing is starting there.
  static bool _isFrontDoor(http.Response response) {
    if (!const {502, 503, 504}.contains(response.statusCode)) return false;
    try {
      return (jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>)['code'] is! String;
    } catch (_) {
      return true;
    }
  }

  /// Nothing under `/api` is ever answered with one.
  static bool _isPage(http.Response response) =>
      response.statusCode >= 200 &&
      response.statusCode < 300 &&
      (response.headers['content-type'] ?? '').toLowerCase().startsWith('text/html');

  Future<dynamic> get(String path, [Map<String, dynamic>? query]) =>
      send(() => _http.get(ApiConfig.rest(path, query), headers: _headers), repeatable: true);

  Future<dynamic> post(String path, [Object? body]) =>
      send(() => _http.post(ApiConfig.rest(path), headers: _headers, body: body == null ? null : jsonEncode(body)));

  Future<dynamic> put(String path, Object body) =>
      send(() => _http.put(ApiConfig.rest(path), headers: _headers, body: jsonEncode(body)));

  Future<dynamic> delete(String path, [Object? body]) =>
      send(() => _http.delete(ApiConfig.rest(path), headers: _headers, body: body == null ? null : jsonEncode(body)));

  void close() => _http.close();
}

class _NobodyThere implements Exception {
  const _NobodyThere({this.frontDoor = false});

  /// Whether something in front of the server said so — see
  /// [RestTransport._isFrontDoor].
  final bool frontDoor;
}
