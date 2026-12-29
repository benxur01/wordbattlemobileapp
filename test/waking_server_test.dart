import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:word_battle/api/api_client.dart';
import 'package:word_battle/api/api_exception.dart';
import 'package:word_battle/api/http_connect.dart';

import 'app_driver.dart';

/// A server that sleeps while nobody plays takes minutes to come back, and what
/// stands in front of it answers in its place meanwhile, or nobody does. The app
/// waits, says what for, and goes in by itself; and it goes on telling that from
/// a phone without internet, and from a server that does not come back.
void main() {
  const waking = "Server uyg'onmoqda";
  const retry = 'Qayta urinish';

  http.Response page(int status) => http.Response('<!DOCTYPE html><title>Loading</title>', status,
      headers: {'content-type': 'text/html; charset=utf-8'});

  Future<void> pass(WidgetTester tester, Duration time) async {
    for (var gone = Duration.zero; gone < time; gone += const Duration(seconds: 1)) {
      await tester.pump(const Duration(seconds: 1));
    }
  }

  for (final (name, asleep) in <(String, FutureOr<Object?> Function())>[
    ('nobody answers', () => Completer<Object?>().future),
    ('the front door says 502', () => page(502)),
    ('or 503', () => page(503)),
    ('or shows a page', () => page(200)),
  ]) {
    testWidgets('waited for while $name, and gone into when it is up', (tester) async {
      final app = AppDriver(tester);
      var asked = 0;
      var up = false;
      app.routes['GET /api/users/me'] = (_) {
        asked++;
        return up ? me : asleep();
      };
      await app.boot(up: false);
      await pass(tester, const Duration(seconds: 13));

      expect(find.text(waking), findsOneWidget);
      expect(find.text(retry), findsNothing);
      await pass(tester, const Duration(minutes: 3));
      expect(find.text(waking), findsOneWidget);
      expect(asked, inInclusiveRange(10, 80), reason: 'asked again, and not all the time');

      up = true;
      await pass(tester, const Duration(seconds: 14));
      expect(app.channels, hasLength(1), reason: 'still signed in');
      expect(app.channel.token, 'token');
      expect(find.text(waking), findsNothing);
    });
  }

  testWidgets('a server that does not come back is not waited for for ever', (tester) async {
    final app = AppDriver(tester);
    app.routes['GET /api/users/me'] = (_) => page(502);
    await app.boot(up: false);
    await pass(tester, const Duration(seconds: 1));
    await pass(tester, const Duration(minutes: 7));
    expect(find.text(waking), findsOneWidget);

    await pass(tester, const Duration(seconds: 70));
    expect(find.text(waking), findsNothing);
    expect(find.textContaining('Server javob bermayapti'), findsWidgets);
    expect(find.textContaining("uyg'on"), findsNothing);

    // And the button is a whole new try.
    app.routes['GET /api/users/me'] = (_) => me;
    await tester.tap(find.text(retry));
    await pass(tester, const Duration(seconds: 1));
    expect(app.channels, hasLength(1));
  });

  testWidgets('a phone without internet is told so at once, also when it is lost on the way', (tester) async {
    final app = AppDriver(tester);
    app.routes['GET /api/users/me'] = (_) => throw const SocketException('Failed host lookup');
    await app.boot(up: false);
    await pass(tester, const Duration(seconds: 1));
    expect(find.textContaining('internetni tekshiring'), findsWidgets);
    expect(find.text(waking), findsNothing);

    app.routes['GET /api/users/me'] = (_) => page(503);
    await tester.tap(find.text(retry));
    await pass(tester, const Duration(seconds: 2));
    expect(find.text(waking), findsOneWidget);
    app.routes['GET /api/users/me'] = (_) => throw const SocketException('Network is unreachable');
    await pass(tester, const Duration(seconds: 4));
    expect(find.textContaining('internetni tekshiring'), findsWidgets);
  });

  testWidgets('a sign-in waits for it and is sent once', (tester) async {
    final app = AppDriver(tester);
    var up = false;
    var sent = 0;
    app.routes['GET /api/themes'] = (_) => up ? http.Response('{"code":"unauthorized"}', 401) : page(503);
    app.routes['POST /api/auth/login'] = (_) {
      sent++;
      return {'token': 'new', 'user': me, 'needsNickname': false};
    };
    await app.boot(token: null);
    await tester.tap(find.text('Kirish').first);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(find.byType(EditableText).at(0), 'jasur_07');
    await tester.enterText(find.byType(EditableText).at(1), 'parol-123');
    await tester.pump();
    await tester.tap(find.text('Kirish').last);
    await pass(tester, const Duration(seconds: 30));
    expect(find.textContaining(waking), findsOneWidget);
    expect(sent, 0);

    up = true;
    await pass(tester, const Duration(seconds: 6));
    expect(sent, 1);
    expect(app.channels.single.token, 'new');
    expect(find.textContaining(waking), findsNothing);
  });

  testWidgets('a slow answer to what is sent once is waited for longer than one that can be asked again', (tester) async {
    final api = ApiClient(
      httpClient: MockClient((_) => Future.delayed(
            const Duration(seconds: 20),
            () => http.Response('{"token":"t","user":{"id":1,"initial":"J","rating":1200},"needsNickname":false}', 200),
          )),
    );
    final login = api.loginWithPassword('jasur_07', 'parol-123');
    final reading = expectLater(api.me(), throwsA(isA<ApiException>().having((e) => e.code, 'code', 'no_answer')));
    await pass(tester, const Duration(seconds: 11));
    await reading;
    await pass(tester, const Duration(seconds: 10));
    expect((await login).token, 't');
  });

  group('the real client tells the two apart:', () {
    // The test framework answers every request itself otherwise.
    Future<T> real<T>(Future<T> Function() body) => HttpOverrides.runWithHttpOverrides(body, _Real());

    test('a server that accepts and is silent is not a connection that fails', () async {
      await real(() async {
        final silent = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        final sockets = <Socket>[];
        silent.listen(sockets.add);
        final client = newHttpClient(connectWithin: const Duration(milliseconds: 300));
        final uri = Uri.parse('http://127.0.0.1:${silent.port}/');
        await expectLater(
          client.get(uri).timeout(const Duration(seconds: 1)),
          throwsA(isA<TimeoutException>()),
        );
        for (final socket in sockets) {
          socket.destroy();
        }
        await silent.close();
        client.close();
      });
    });

    test('and one that cannot be made in time is', () async {
      await real(() async {
        // Never answered by anybody: a handshake that does not come about.
        final silent = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        silent.listen((_) {});
        final client = newHttpClient(connectWithin: const Duration(milliseconds: 300));
        await expectLater(
          client.get(Uri.parse('https://127.0.0.1:${silent.port}/')).timeout(const Duration(seconds: 5)),
          throwsA(isA<SocketException>()),
        );
        await silent.close();
        client.close();
      });
    });
  });

  test("the server's own refusal is never taken for sleep", () async {
    final api = ApiClient(
      httpClient: MockClient((_) async => http.Response('{"code":"try_again","message":"Keyinroq"}', 503)),
    )..token = 'x';
    await expectLater(
      api.me(),
      throwsA(isA<ApiException>()
          .having((e) => e.isNoAnswer, 'isNoAnswer', isFalse)
          .having((e) => e.message, 'message', 'Keyinroq')),
    );
  });
}

class _Real extends HttpOverrides {}
