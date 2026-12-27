import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:word_battle/api/api_client.dart';
import 'package:word_battle/api/api_config.dart';
import 'package:word_battle/api/api_exception.dart';
import 'package:word_battle/api/models.dart';

/// The client is where a server error becomes something the UI can act on, and
/// where the difference between "this call failed" and "this session is over"
/// is decided. Both were previously untested, and the 401 path in particular
/// was wired up nowhere at all.
void main() {
  ApiClient clientReturning(int status, Object? body) => ApiClient(
        httpClient: MockClient((request) async => http.Response(
              body == null ? '' : jsonEncode(body),
              status,
              headers: {'content-type': 'application/json; charset=utf-8'},
            )),
      );

  test('a 401 is marked as the end of the session', () async {
    final api = clientReturning(401, {'code': 'unauthorized', 'message': 'Token eskirgan'})..token = 'stale';

    await expectLater(
      api.me(),
      throwsA(isA<ApiException>()
          .having((e) => e.isUnauthorized, 'isUnauthorized', isTrue)
          .having((e) => e.message, 'message', 'Token eskirgan')),
    );
  });

  test('a deleted account reports user_not_found rather than a generic failure', () async {
    final api = clientReturning(404, {'code': 'user_not_found', 'message': 'Foydalanuvchi topilmadi'})..token = 'x';

    await expectLater(
      api.me(),
      throwsA(isA<ApiException>().having((e) => e.code, 'code', 'user_not_found')),
    );
  });

  test("the server's own error code survives, so screens can branch on it", () async {
    final api = clientReturning(409, {'code': 'nickname_taken', 'message': 'Bu taxallus band'})..token = 'x';

    await expectLater(
      api.claimNickname('malika'),
      throwsA(isA<ApiException>()
          .having((e) => e.code, 'code', 'nickname_taken')
          .having((e) => e.statusCode, 'statusCode', 409)),
    );
  });

  test('an answer that cannot be read is not quoted: it may be holding a token', () async {
    final api = ApiClient(
      httpClient: MockClient((request) async => http.Response('{"token":"a-secret-token","user":{"id"', 200)),
    );

    await expectLater(
      api.loginWithPassword('jasur_07', 'parol123'),
      throwsA(isA<ApiException>()
          .having((e) => e.code, 'code', 'bad_answer')
          .having((e) => '$e ${e.cause}', 'all it says', isNot(contains('secret')))),
    );
  });

  test('a non-JSON error body still produces a usable exception', () async {
    final api = ApiClient(
      httpClient: MockClient((request) async => http.Response('<html>502</html>', 502)),
    )..token = 'x';

    await expectLater(
      api.me(),
      throwsA(isA<ApiException>().having((e) => e.code, 'code', 'http_502')),
    );
  });

  test('a transport failure is reported as a network error, not swallowed', () async {
    final api = ApiClient(
      httpClient: MockClient((request) async => throw const SocketExceptionStub()),
    )..token = 'x';

    await expectLater(
      api.me(),
      throwsA(isA<ApiException>().having((e) => e.code, 'code', 'network')),
    );
  });

  test('the token is sent as a bearer header and never in the URL', () async {
    String? seenAuth;
    Uri? seenUri;
    final api = ApiClient(
      httpClient: MockClient((request) async {
        seenAuth = request.headers['Authorization'];
        seenUri = request.url;
        return http.Response(jsonEncode({'id': 1, 'initial': 'A', 'rating': 1200, 'streakDays': 0}), 200,
            headers: {'content-type': 'application/json'});
      }),
    )..token = 'secret-token';

    await api.me();

    expect(seenAuth, 'Bearer secret-token');
    expect(seenUri.toString(), isNot(contains('secret-token')));
  });

  test('logout posts to /api/auth/logout with the bearer token', () async {
    final sent = <http.Request>[];
    final api = ApiClient(
      httpClient: MockClient((request) async {
        sent.add(request);
        return http.Response('', 204);
      }),
    )..token = 'test-token';

    await api.logout();

    expect(sent.single.url.path, '/api/auth/logout');
    expect(sent.single.headers['authorization'], 'Bearer test-token');
  });

  test('an answer that comes after the player has signed out reaches nobody', () async {
    for (final status in [200, 401]) {
      final answer = Completer<http.Response>();
      final api = ApiClient(httpClient: MockClient((_) => answer.future))..token = 'first';
      final asked = expectLater(
        api.me(),
        throwsA(isA<ApiException>()
            .having((e) => e.isAfterSignOut, 'isAfterSignOut', isTrue)
            // Or the refusal of the old token would sign the next player out.
            .having((e) => e.endsSession, 'endsSession', isFalse)),
      );

      api.token = 'second';
      answer.complete(http.Response(jsonEncode({'id': 1}), status));
      await asked;
    }
  });

  test('a report goes out by the names the server knows, with nothing blank in it', () async {
    final sent = <http.Request>[];
    final api = ApiClient(
      httpClient: MockClient((request) async {
        sent.add(request);
        return http.Response(jsonEncode({'id': 5}), 201, headers: {'content-type': 'application/json'});
      }),
    )..token = 'x';

    await api.reportUser(9, ReportReason.inappropriateName,
        details: "  «yomon so'z»  ", context: ReportContext.chat, matchRef: 'duel-1');
    await api.reportUser(9, ReportReason.spam, details: '   ');

    expect(sent.first.url.path, '/api/users/9/report');
    expect(jsonDecode(sent.first.body), {
      'reason': 'INAPPROPRIATE_NAME',
      'details': "«yomon so'z»",
      'context': 'chat',
      'matchRef': 'duel-1',
    });
    expect(jsonDecode(sent.last.body), {'reason': 'SPAM'});
  });

  test('the legal pages live on the server, outside /api', () {
    expect(ApiConfig.privacyPolicyUrl.path, '/privacy');
    expect(ApiConfig.termsUrl.path, '/terms');
    expect(ApiConfig.privacyPolicyUrl.host, Uri.parse(ApiConfig.baseUrl).host);
  });

  test('the socket URL carries no token: it goes in a header instead', () {
    final uri = ApiConfig.socket();

    expect(uri.path, '/ws');
    expect(uri.queryParameters, isEmpty);
    expect(uri.scheme, anyOf('ws', 'wss'));
  });

  test('practiceHints forwards starting letter, limit, and optional length bounds', () async {
    final requests = <Uri>[];
    final api = ApiClient(
      httpClient: MockClient((request) async {
        requests.add(request.url);
        return http.Response(jsonEncode(['mango', 'maple']), 200, headers: {'content-type': 'application/json'});
      }),
    )..token = 'x';

    final filtered = await api.practiceHints('m', minLength: 5, maxLength: 6, limit: 6);
    final unfiltered = await api.practiceHints('r');

    expect(filtered, ['mango', 'maple']);
    expect(requests.first.path, '/api/practice/hints');
    expect(requests.first.queryParameters, {
      'letter': 'm',
      'limit': '6',
      'minLength': '5',
      'maxLength': '6',
    });

    expect(unfiltered, ['mango', 'maple']);
    expect(requests.last.queryParameters, {
      'letter': 'r',
      'limit': '6',
    });
  });

  test('friendHeadToHead calls /api/friends/{id}/head-to-head with limit and parses response', () async {
    final requests = <Uri>[];
    final api = ApiClient(
      httpClient: MockClient((request) async {
        requests.add(request.url);
        return http.Response(
          jsonEncode({
            'opponent': {'id': 9, 'nickname': 'diyor_k', 'initial': 'D', 'rating': 1510, 'streakDays': 2},
            'totalMatches': 4,
            'wins': 3,
            'losses': 1,
            'myStreak': 2,
            'opponentStreak': 0,
            'bestChain': 18,
            'recentMatches': [],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    )..token = 'x';

    final dto = await api.friendHeadToHead(9, limit: 12);

    expect(requests.single.path, '/api/friends/9/head-to-head');
    expect(requests.single.queryParameters, {'limit': '12'});
    expect(dto.opponent.nickname, 'diyor_k');
    expect(dto.wins, 3);
    expect(dto.losses, 1);
  });
}

/// Stands in for a dart:io SocketException without importing dart:io, so the
/// test stays runnable everywhere.
class SocketExceptionStub implements Exception {
  const SocketExceptionStub();
}
