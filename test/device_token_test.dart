import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:word_battle/admin/admin_api_client.dart';
import 'package:word_battle/admin/admin_root.dart';
import 'package:word_battle/api/device_tokens.dart';
import 'package:word_battle/api/models.dart';
import 'package:word_battle/screens/lobby_screen.dart';
import 'package:word_battle/screens/onboarding1_screen.dart';
import 'package:word_battle/screens/profile_screen.dart';

import 'app_driver.dart';

/// What the server knows a phone by when its owner signs in again, so that a
/// stranger failing at their password does not keep them out. It has to outlive
/// the session, go with the right account only, and go away with the account.

Map<String, dynamic> _body(http.Request request) =>
    request.body.isEmpty ? const {} : jsonDecode(request.body) as Map<String, dynamic>;

/// The app signed out, on a server that hands `device-<id>-<n>` to whoever signs
/// in, counting up, and notes what it was sent.
class _Server {
  _Server(WidgetTester tester) : app = AppDriver(tester) {
    Object? signIn(http.Request request) {
      sent.add(_body(request));
      final user = accounts[_body(request)['nickname']] ?? me;
      return {'token': 'session', 'user': user, 'deviceToken': 'device-${user['id']}-${++_given}'};
    }

    app.routes.addAll({
      'POST /api/auth/login': signIn,
      'POST /api/auth/register': signIn,
      'POST /api/auth/logout': (request) {
        signedOut.add(_body(request));
        return logoutAnswer;
      },
      'DELETE /api/users/me': (_) => null,
      'GET /api/users/me/favorites': (_) => <Object>[],
      'GET /api/users/me/profile': (_) => {'user': me},
      'GET /api/auth/recovery-email/status': (_) => <String, Object?>{'passwordResetAvailable': true},
    });
  }

  final AppDriver app;
  final sent = <Map<String, dynamic>>[];
  final signedOut = <Map<String, dynamic>>[];
  final Map<String, Map<String, Object>> accounts = {'jasur_07': me, 'dilnoza': stranger};
  Object? logoutAnswer;
  int _given = 0;

  WidgetTester get _tester => app.tester;

  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      await _tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await _tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tap(String label) async {
    await _tester.ensureVisible(find.text(label));
    await _tester.pump();
    await app.tap(label);
    await settle();
  }

  Future<void> signIn(String nickname) async {
    await _tester.enterText(find.byType(EditableText).first, nickname);
    await _tester.enterText(find.byType(EditableText).last, 'parol123');
    await _tester.pump();
    await tap('Kirish');
  }

  Future<void> _account() async {
    await tap('Profil');
    for (var i = 0; i < 4; i++) {
      await _tester.drag(find.byType(ProfileScreen), const Offset(0, -2000));
      await settle();
    }
  }

  Future<void> signOut() async {
    await _account();
    await tap('Chiqish');
    expect(find.byType(Onboarding1Screen), findsOneWidget);
  }

  Future<void> deleteAccount() async {
    await _account();
    await tap("Akkauntni o'chirish");
    await tap("Ha, o'chirish");
    expect(find.byType(Onboarding1Screen), findsOneWidget);
  }
}

http.Response _refusal(int status, String code) => http.Response(jsonEncode({'code': code, 'message': code}), status,
    headers: {'content-type': 'application/json; charset=utf-8'});

void main() {
  testWidgets('is kept over a sign-out and sent with the next sign-in', (tester) async {
    final server = _Server(tester);
    await server.app.boot(token: null);

    await server.signIn('jasur_07');
    expect(server.sent.single.containsKey('deviceToken'), isFalse, reason: 'this phone has not been here before');
    await server.signOut();
    await server.signIn(' Jasur_07 ');

    expect(server.sent.last['deviceToken'], 'device-1-1');
    expect(find.byType(LobbyScreen), findsOneWidget);
    await server.app.close();
  });

  testWidgets('is exchanged for the one a sign-out answers with', (tester) async {
    final server = _Server(tester)..logoutAnswer = {'deviceToken': 'device-1-next'};
    await server.app.boot(token: null);
    await server.signIn('jasur_07');

    await server.signOut();
    expect(server.signedOut.single, {'deviceToken': 'device-1-1'});
    await server.signIn('jasur_07');

    expect(server.sent.last['deviceToken'], 'device-1-next');
    await server.app.close();
  });

  testWidgets('goes with its own account and no other', (tester) async {
    final server = _Server(tester);
    await server.app.boot(token: null);
    await server.signIn('jasur_07');
    await server.signOut();

    await server.signIn('dilnoza');
    expect(server.sent.last.containsKey('deviceToken'), isFalse);
    await server.signOut();
    await server.signIn('jasur_07');
    expect(server.sent.last['deviceToken'], 'device-1-1');
    await server.signOut();
    await server.signIn('dilnoza');
    expect(server.sent.last['deviceToken'], 'device-4-2');
    await server.app.close();
  });

  testWidgets('stays when the session ends by itself, and follows a new nickname', (tester) async {
    final server = _Server(tester);
    await server.app.boot(token: null);
    await server.signIn('jasur_07');
    final renamed = {...me, 'nickname': 'jasur_08'};
    await server.app.receive('hello', {'user': renamed, 'onlineCount': 1});

    server.app.routes['GET /api/friends'] = (_) => _refusal(401, 'unauthorized');
    await server.app.tab("Do'stlar");
    await server.settle();
    expect(find.byType(Onboarding1Screen), findsOneWidget);
    server.app.routes.remove('GET /api/friends');
    server.accounts['jasur_08'] = renamed;
    await server.signIn('jasur_08');

    expect(server.sent.last['deviceToken'], 'device-1-1');
    await server.app.close();
  });

  testWidgets('goes when the account is deleted', (tester) async {
    final server = _Server(tester);
    await server.app.boot(token: null);
    await server.signIn('jasur_07');
    expect(await DeviceTokens().forAccount(1), 'device-1-1');

    await server.deleteAccount();

    expect(await DeviceTokens().forAccount(1), isNull);
    expect(await const FlutterSecureStorage().read(key: 'wb_devices'), isNot(contains('device-1')));
    await server.signIn('jasur_07');
    expect(server.sent.last.containsKey('deviceToken'), isFalse);
    await server.app.close();
  });

  testWidgets('a server that knows of none is signed in to as before', (tester) async {
    final server = _Server(tester);
    server.app.routes['POST /api/auth/login'] = (request) {
      server.sent.add(_body(request));
      return {'token': 'session', 'user': me};
    };
    await server.app.boot(token: null);

    await server.signIn('jasur_07');
    await server.signOut();
    await server.signIn('jasur_07');

    expect(server.sent.last, {'nickname': 'jasur_07', 'password': 'parol123'});
    expect(find.byType(LobbyScreen), findsOneWidget);
    await server.app.close();
  });

  testWidgets('the admin panel does the same', (tester) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);
    final sent = <(String, Map<String, dynamic>)>[];
    final api = AdminApiClient(httpClient: MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'POST') sent.add((path, _body(request)));
      return switch (path) {
        '/api/auth/login' =>
          http.Response(jsonEncode({'token': 'session', 'user': me, 'deviceToken': 'device-${sent.length}'}), 200),
        '/api/auth/logout' => http.Response(jsonEncode({'deviceToken': 'device-next'}), 200),
        '/api/users/me' => http.Response(jsonEncode(me), 200),
        _ => _refusal(403, 'forbidden'),
      };
    }));
    await tester.pumpWidget(MaterialApp(home: AdminRoot(api: api)));
    await tester.pump();

    Future<void> signIn() async {
      await tester.enterText(find.byType(EditableText).first, 'jasur_07');
      await tester.enterText(find.byType(EditableText).last, 'parol123');
      await tester.pump();
      await tester.tap(find.text('Kirish'));
      await tester.pumpAndSettle();
    }

    await signIn();
    await tester.tap(find.text('Boshqa akkaunt bilan kirish'));
    await tester.pumpAndSettle();
    await signIn();

    expect(sent.map((call) => call.$2['deviceToken']), [null, 'device-1', 'device-next']);
  });

  group('the store', () {
    UserDto user(int id, String? nickname) => UserDto.fromJson({'id': id, 'nickname': nickname, 'rating': 400});

    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    test('forgets the account signed in to the longest ago past ten', () async {
      final devices = DeviceTokens();
      for (var id = 1; id <= 10; id++) {
        await devices.keep(id, 'nick_$id', 't$id');
      }
      await devices.keep(1, 'nick_1', 't1-again');
      await devices.keep(11, 'nick_11', 't11');

      expect(await devices.forNickname('nick_2'), isNull);
      expect(await devices.forNickname('nick_1'), 't1-again');
      expect(await devices.forNickname('nick_11'), 't11');
    });

    test('gives a nickname that has passed to another account to that one', () async {
      final devices = DeviceTokens();
      await devices.keep(1, 'eski', 't1');
      await devices.keep(2, 'eski', 't2');

      expect(await devices.forNickname('eski'), 't2');
      await devices.rename(user(1, 'yangi'));
      expect(await devices.forNickname('yangi'), 't1');
    });

    test('has none for an account without a nickname, nor for an empty field', () async {
      final devices = DeviceTokens();
      await devices.keep(1, null, 't1');

      expect(await devices.forNickname(''), isNull);
      expect(await devices.forAccount(1), 't1');
    });

    test('is empty rather than in the way when what is stored cannot be read', () async {
      FlutterSecureStorage.setMockInitialValues({'wb_devices': 'buzilgan'});
      final devices = DeviceTokens();

      expect(await devices.forNickname('jasur_07'), isNull);
      await devices.keep(1, 'jasur_07', 't1');
      expect(await devices.forNickname('jasur_07'), 't1');
    });
  });
}
