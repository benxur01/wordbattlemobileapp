import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web_socket_channel/io.dart';

import 'package:word_battle/api/game_socket.dart';
import 'package:word_battle/screens/duel_screen.dart';
import 'package:word_battle/screens/lobby_screen.dart';
import 'package:word_battle/screens/onboarding1_screen.dart';
import 'package:word_battle/screens/session_replaced_screen.dart';
import 'package:word_battle/screens/tournament_bracket_screen.dart';

import 'app_driver.dart';
import 'socket_lifecycle_test.dart' show FakeChannel;

/// The account opened on a second phone.
///
/// The server keeps the newest connection and closes the other. The app took
/// that for a lost one and dialled again, which closed the connection of the
/// phone the player had moved to, which dialled again: the two took the account
/// from each other every second, and neither could be played on.

Future<AppDriver> _boot(WidgetTester tester) async {
  final app = AppDriver(tester);
  await app.boot();
  await app.hello(const {});
  return app;
}

/// Far past the longest wait between two attempts.
Future<void> _wait(AppDriver app) async {
  for (var i = 0; i < 6; i++) {
    await app.tester.pump(const Duration(seconds: 10));
  }
}

void main() {
  for (final (how, frame, close) in [
    ('said by a frame and the close', true, true),
    ('said by the close alone', false, true),
    ('said by the frame alone', true, false),
  ]) {
    testWidgets('$how, the phone lets go and does not dial again', (tester) async {
      final app = await _boot(tester);

      await app.replaced(frame: frame, close: close);
      expect(find.byType(SessionReplacedScreen), findsOneWidget);
      expect(find.text('Hisobingiz boshqa qurilmada ochildi'), findsOneWidget);
      expect(find.text('Aloqa uzildi — qayta ulanmoqda…'), findsNothing);

      await _wait(app);
      await app.lifecycle(AppLifecycleState.paused);
      await _wait(app);
      await app.lifecycle(AppLifecycleState.resumed);
      await _wait(app);

      expect(app.channels, hasLength(1));
      expect(find.byType(SessionReplacedScreen), findsOneWidget);
      await app.close();
    });
  }

  testWidgets('the account is taken back only when the player says so, with the duel it is in', (tester) async {
    final app = await _boot(tester);
    await app.startDuel();
    await app.replaced();
    expect(find.byType(DuelScreen), findsNothing);
    expect(app.sent, isEmpty, reason: 'the duel goes on elsewhere, and is not this phone\'s to forfeit');

    await app.tap('Shu yerda davom etish');
    expect(app.channels, hasLength(2));
    expect(find.byType(LobbyScreen), findsOneWidget);

    await app.hello({'duelId': 'duel-1'});
    await app.receive('duel.update', {
      'duelId': 'duel-1',
      'opponent': friend,
      'rated': true,
      'yourTurn': true,
      'needLetter': 'a',
      'timeLeftMs': 9000,
    });
    expect(find.byType(DuelScreen), findsOneWidget);
    expect(app.sent, isEmpty);
    await app.close();
  });

  testWidgets('a connection lost after that is made again as ever', (tester) async {
    final app = await _boot(tester);
    await app.replaced();
    await app.tap('Shu yerda davom etish');

    await app.reconnect();

    expect(app.channels, hasLength(3));
    expect(find.byType(LobbyScreen), findsOneWidget);
    await app.close();
  });

  for (final code in [1000, 1001, 1006, 1008]) {
    testWidgets('a connection closed with $code is made again', (tester) async {
      final app = await _boot(tester);

      app.channel.die(code);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(app.channels, hasLength(2));
      expect(find.byType(LobbyScreen), findsOneWidget);
      await app.close();
    });
  }

  testWidgets('a question over the board goes with it and forfeits nothing', (tester) async {
    final app = await _boot(tester);
    await app.startDuel();
    await app.back();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text("Ha, taslim bo'lish"), findsOneWidget);

    await app.replaced();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text("Ha, taslim bo'lish"), findsNothing);
    expect(find.byType(SessionReplacedScreen), findsOneWidget);
    expect(app.sent, isEmpty);
    await app.close();
  });

  testWidgets('a link tapped meanwhile waits until the account is back', (tester) async {
    final app = await _boot(tester);
    app.routes['GET /api/tournaments/7'] = (_) => {'id': 7, 'name': 'Kuz kubogi', 'size': 4, 'status': 'open'};
    await app.replaced();

    await app.openLink('https://wordbattle.uz/t/7');
    expect(find.byType(SessionReplacedScreen), findsOneWidget);

    await app.tap('Shu yerda davom etish');
    expect(find.byType(TournamentBracketScreen), findsOneWidget);
    await app.close();
  });

  testWidgets('signing out there leaves the other phone signed in', (tester) async {
    final app = await _boot(tester);
    final calls = <String>[];
    app.routes['POST /api/auth/logout'] = (_) {
      calls.add('logout');
      return const <Object>[];
    };
    await app.replaced();

    await app.tap('Shu qurilmadan chiqish');
    for (var i = 0; i < 10 && find.byType(Onboarding1Screen).evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.byType(Onboarding1Screen), findsOneWidget);
    expect(calls, isEmpty, reason: 'it would end the sessions of every device');
    await _wait(app);
    expect(app.channels, hasLength(1));
    await app.close();
  });

  group('the socket', () {
    test('ignores what is said of one the app has replaced itself', () async {
      final opened = <FakeChannel>[];
      final socket = GameSocket(dial: (token) {
        final channel = FakeChannel(token);
        opened.add(channel);
        return channel;
      });
      final statuses = <SocketStatus>[];
      socket.status.listen(statuses.add);
      socket.connect('token');
      final first = opened.single;
      await socket.disconnect();
      socket.connect('token');

      first.closeCode = 4001;
      await pumpEventQueue();

      expect(statuses, isNot(contains(SocketStatus.replaced)));
      expect(socket.isConnected, isTrue);
      await socket.dispose();
    });

    // The code comes from the library here, not from a stand-in for it.
    test('reads the code of a real connection', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      var dialled = 0;
      server.transform(WebSocketTransformer()).listen((peer) {
        dialled++;
        peer.add(jsonEncode({'type': 'hello', 'payload': <String, Object>{}}));
        peer.close(4001, 'replaced');
      });
      final socket = GameSocket(dial: (_) => IOWebSocketChannel.connect('ws://127.0.0.1:${server.port}'));
      final replaced = socket.status.firstWhere((status) => status == SocketStatus.replaced);

      socket.connect('token');
      await replaced.timeout(const Duration(seconds: 5));
      await Future<void>.delayed(const Duration(milliseconds: 1500));

      expect(dialled, 1);
      expect(socket.isConnected, isFalse);
      await socket.dispose();
      await server.close(force: true);
    });
  });
}
