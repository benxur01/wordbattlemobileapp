import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:word_battle/screens/onboarding1_screen.dart';
import 'package:word_battle/screens/profile_screen.dart';
import 'package:word_battle/widgets/bottom_nav.dart';
import 'package:word_battle/widgets/password_field.dart';

import 'app_driver.dart';

/// Changing the password from the profile, and the recovery email that now asks
/// for it.
///
/// Whoever has an unlocked phone in their hands has its session. Neither of
/// these may be had for that alone: the one is the account, and the other is the
/// way to it. And the player who does change it stays signed in, on this phone
/// and no other.

const _changePath = 'PUT /api/users/me/password';
const _emailPath = 'POST /api/auth/recovery-email/request';
const _statusPath = 'GET /api/auth/recovery-email/status';
const _changed = "Parol o'zgardi. Boshqa qurilmalar akkauntdan chiqarildi.";

http.Response _refusal(int status, String code, String message) =>
    http.Response(jsonEncode({'code': code, 'message': message}), status,
        headers: {'content-type': 'application/json; charset=utf-8'});

/// The app on the profile screen of an account with a password, or without one.
Future<AppDriver> _onProfile(
  WidgetTester tester, {
  bool password = true,
  Map<String, Object?> recovery = const {'verified': false},
}) async {
  final app = AppDriver(tester);
  app.routes['GET /api/users/me/profile'] = (_) => {'user': me};
  app.routes[_statusPath] = (_) => {'passwordResetAvailable': password, ...recovery};
  await app.boot();
  await app.hello();
  await app.tab('Profil');
  await _settle(tester);
  expect(find.byType(ProfileScreen), findsOneWidget);
  return app;
}

/// Lets the app finish what it is at. Closing a socket takes turns of the real
/// event loop, which `pump` does not give it.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Finder _field(String label) => find.widgetWithText(TextField, label);

Future<void> _show(WidgetTester tester, Finder what) async {
  if (what.evaluate().isEmpty) {
    await tester.scrollUntilVisible(what, 200, scrollable: find.byType(Scrollable).first);
  }
  await tester.ensureVisible(what);
  await tester.pump();
  // Clear of the bar along the bottom.
  final over = tester.getBottomLeft(what).dy - tester.getTopLeft(find.byType(BottomNav)).dy;
  if (over > -20) {
    await tester.drag(find.byType(Scrollable).first, Offset(0, -over - 40));
    await tester.pump();
  }
}

Future<void> _tap(WidgetTester tester, String label) async {
  await _show(tester, find.text(label));
  await tester.tap(find.text(label));
  await _settle(tester);
}

Future<void> _type(WidgetTester tester, String label, String text) async {
  await _show(tester, _field(label));
  await tester.enterText(_field(label), text);
  await tester.pump();
}

Future<void> _fill(WidgetTester tester, {String current = 'eski1', String fresh = 'yangi1parol', String? again}) async {
  await _type(tester, 'Joriy parol', current);
  await _type(tester, 'Yangi parol', fresh);
  await _type(tester, 'Yangi parol yana bir marta', again ?? fresh);
}

/// The one form that is asked about, with the recovery email out of its way.
const _confirmed = {'verified': true, 'maskedEmail': 'ja•••@example.com'};

Map<String, dynamic> _body(http.Request request) => jsonDecode(request.body) as Map<String, dynamic>;

Future<String?> _storedToken() => const FlutterSecureStorage().read(key: 'wb_token');

void main() {
  group('changing the password', () {
    testWidgets('goes on with the session under the token that comes back', (tester) async {
      final app = await _onProfile(tester, recovery: _confirmed);
      http.Request? asked;
      app.routes[_changePath] = (request) {
        asked = request;
        return {'token': 'token-2', 'user': me, 'needsNickname': false};
      };
      await _tap(tester, "Parolni o'zgartirish");
      await _fill(tester);
      await _tap(tester, 'Saqlash');

      expect(_body(asked!), {'currentPassword': 'eski1', 'newPassword': 'yangi1parol'});
      expect(asked!.headers['Authorization'], 'Bearer token');
      expect(find.text(_changed), findsOneWidget);
      expect(find.byType(ProfileScreen), findsOneWidget);
      expect(await _storedToken(), 'token-2');
      expect([for (final channel in app.channels) channel.token], ['token', 'token-2']);
      expect(app.channels.first.closed, isTrue);
      expect(app.channel.closed, isFalse);
      expect(_field('Yangi parol'), findsNothing, reason: 'the form is folded away');

      http.Request? next;
      app.routes['GET /api/users/me/profile'] = (request) {
        next = request;
        return {'user': me};
      };
      await app.tap(_changed); // out of the way of the bar
      await app.tab('Bosh');
      await app.tab('Profil');
      expect(next!.headers['Authorization'], 'Bearer token-2');

      await _tap(tester, "Parolni o'zgartirish");
      for (final field in tester.widgetList<PasswordField>(find.byType(PasswordField))) {
        expect(field.controller.text, isEmpty);
      }
      await app.close();
    });

    testWidgets('is not undone by the old token being refused before the new one is here', (tester) async {
      final app = await _onProfile(tester, recovery: _confirmed);
      final answer = Completer<Object?>();
      app.routes[_changePath] = (_) => answer.future;
      await _tap(tester, "Parolni o'zgartirish");
      await _fill(tester);
      await _tap(tester, 'Saqlash');

      // The server has ended the sessions: the socket goes, dials again in vain,
      // and the app asks whether its token is still good.
      for (final path in ['GET /api/users/me', 'GET /api/leaderboard/global']) {
        app.routes[path] = (request) => request.headers['Authorization'] == 'Bearer token'
            ? _refusal(401, 'unauthorized', 'Sessiya tugagan')
            : path.endsWith('me') ? me : {'top': <Object>[]};
      }
      await app.tab('Reyting');
      // Within the ten seconds the app gives an answer.
      for (final pause in const [1, 2, 4]) {
        app.channel.die();
        await tester.pump();
        await tester.pump(Duration(seconds: pause));
      }
      expect(app.channels, hasLength(4));
      expect(find.byType(Onboarding1Screen), findsNothing);

      answer.complete({'token': 'token-2', 'user': me});
      await _settle(tester);

      expect(find.byType(Onboarding1Screen), findsNothing);
      expect(app.channel.token, 'token-2');
      expect(app.channel.closed, isFalse);
      expect(await _storedToken(), 'token-2');
      expect(find.text(_changed), findsOneWidget);
      await app.close();
    });

    testWidgets('asks nothing of the server that it would refuse', (tester) async {
      final app = await _onProfile(tester, recovery: _confirmed);
      var asked = 0;
      app.routes[_changePath] = (_) => asked++;
      await _tap(tester, "Parolni o'zgartirish");
      await _tap(tester, 'Saqlash');

      await _fill(tester, fresh: 'abc1');
      await _tap(tester, 'Saqlash');
      expect(find.text("Parol kamida 8 ta belgidan iborat bo'lishi kerak"), findsOneWidget);
      await _fill(tester, fresh: 'abcdefgh');
      expect(find.text("Parolda kamida bitta harf va bitta raqam bo'lishi kerak"), findsOneWidget,
          reason: 'it follows the typing by now');
      await _fill(tester, again: 'yangi1paro');
      await _tap(tester, 'Saqlash');
      expect(find.text('Parollar bir xil emas'), findsOneWidget);
      expect(asked, 0);
      await app.close();
    });

    for (final (status, code, message, label) in [
      (400, 'wrong_password', "Joriy parol noto'g'ri", 'Joriy parol'),
      (400, 'password_too_common', 'Bu parol juda keng tarqalgan', 'Yangi parol'),
      (400, 'password_is_nickname', 'Parol taxallus bilan bir xil', 'Yangi parol'),
    ]) {
      testWidgets('$code is said under "$label"', (tester) async {
        final app = await _onProfile(tester, recovery: _confirmed);
        app.routes[_changePath] = (_) => _refusal(status, code, message);
        await _tap(tester, "Parolni o'zgartirish");
        await _fill(tester);
        await _tap(tester, 'Saqlash');

        final marked = tester.widgetList<PasswordField>(find.byType(PasswordField)).where((f) => f.problem != null);
        expect(marked.single.label, label);
        expect(marked.single.problem, message);
        expect(find.text(message), findsOneWidget, reason: 'and not in the strip below as well');
        expect(marked.single.controller.text, isNotEmpty, reason: 'nothing has to be typed again');
        expect(await _storedToken(), 'token');
        expect(app.channels, hasLength(1));

        await _type(tester, label, 'boshqa1parol');
        expect(find.text(message), findsNothing);
        await app.close();
      });
    }

    for (final (status, code, message) in [
      (429, 'too_many_attempts', "Juda ko'p urinish — biroz kuting"),
      (400, 'no_password', 'Bu akkauntda parol yo‘q'),
      (500, 'server_error', 'Server xatosi'),
    ]) {
      testWidgets('$code is said in the strip', (tester) async {
        final app = await _onProfile(tester, recovery: _confirmed);
        app.routes[_changePath] = (_) => _refusal(status, code, message);
        await _tap(tester, "Parolni o'zgartirish");
        await _fill(tester);
        await _tap(tester, 'Saqlash');

        expect(find.text(message), findsOneWidget);
        expect(tester.widgetList<PasswordField>(find.byType(PasswordField)).map((f) => f.problem), everyElement(isNull));
        expect(await _storedToken(), 'token');
        await app.close();
      });
    }

    testWidgets('a session that is really over ends here as anywhere', (tester) async {
      final app = await _onProfile(tester, recovery: _confirmed);
      app.routes[_changePath] = (_) => _refusal(401, 'unauthorized', 'Sessiya tugagan');
      await _tap(tester, "Parolni o'zgartirish");
      await _fill(tester);
      await _tap(tester, 'Saqlash');

      expect(find.byType(Onboarding1Screen), findsOneWidget);
      expect(await _storedToken(), isNull);
      await app.close();
    });

    testWidgets('an answer that was lost may have been a yes', (tester) async {
      final app = await _onProfile(tester, recovery: _confirmed);
      app.routes[_changePath] = (_) => throw http.ClientException('gone');
      await _tap(tester, "Parolni o'zgartirish");
      await _fill(tester);
      await _tap(tester, 'Saqlash');

      expect(find.textContaining("Parol o'zgargan bo'lishi mumkin"), findsOneWidget);
      await app.close();
    });

    testWidgets('is not offered where there is no password', (tester) async {
      final app = await _onProfile(tester, password: false);
      await _show(tester, find.text('Chiqish'));
      expect(find.text("Parolni o'zgartirish"), findsNothing);
      expect(find.text('Parolni tiklash'), findsNothing);
      await app.close();
    });

    testWidgets('the eye shows a password, and the keyboard learns it either way', (tester) async {
      final app = await _onProfile(tester, recovery: _confirmed);
      await _tap(tester, "Parolni o'zgartirish");
      await _type(tester, 'Yangi parol', 'yangi1parol');

      TextField field() => tester.widget(_field('Yangi parol'));
      void expectQuiet() {
        expect(field().enableIMEPersonalizedLearning, isFalse);
        expect(field().enableSuggestions, isFalse);
        expect(field().autocorrect, isFalse);
      }

      expect(field().obscureText, isTrue);
      expect(field().autofillHints, [AutofillHints.newPassword]);
      expectQuiet();
      final eye = find.descendant(of: _field('Yangi parol'), matching: find.byTooltip("Parolni ko'rsatish"));
      await tester.tap(eye);
      await tester.pump();
      expect(field().obscureText, isFalse);
      expectQuiet();
      expect(tester.widget<TextField>(_field('Joriy parol')).obscureText, isTrue, reason: 'each has its own');
      await app.close();
    });
  });

  group('the recovery email', () {
    testWidgets('is sent with the password, which is then forgotten', (tester) async {
      final app = await _onProfile(tester);
      http.Request? asked;
      app.routes[_emailPath] = (request) {
        asked = request;
        app.routes[_statusPath] =
            (_) => {'passwordResetAvailable': true, 'verified': false, 'pendingEmail': 'jasur@example.com'};
        return {'sent': true};
      };
      await _type(tester, 'Tiklash emaili', 'jasur@example.com');
      await _tap(tester, 'Tasdiqlash kodini yuborish');
      expect(asked, isNull, reason: 'not without the password');

      await _type(tester, 'Joriy parol', 'eski1');
      await _tap(tester, 'Tasdiqlash kodini yuborish');
      expect(_body(asked!), {'email': 'jasur@example.com', 'currentPassword': 'eski1'});
      expect(find.text('Tasdiqlash kodi emailga yuborildi.'), findsOneWidget);

      // The code can be typed at once; for another one the password is asked for
      // again.
      expect(_field('Emaildagi 8 xonali kod'), findsOneWidget);
      asked = null;
      expect(tester.widget<PasswordField>(find.byType(PasswordField)).controller.text, isEmpty);
      await _tap(tester, 'Kodni qayta yuborish');
      expect(asked, isNull);
      await app.close();
    });

    for (final (code, message) in [
      ('wrong_password', "Joriy parol noto'g'ri"),
      ('password_required', 'Joriy parolingizni kiriting'),
    ]) {
      testWidgets('that is refused as $code stays as it was, and says so by the password', (tester) async {
        // Changing one that is confirmed: the form used to fold itself away as
        // soon as anything around it changed, and the reason with it.
        final app = await _onProfile(tester, recovery: _confirmed);
        app.routes[_emailPath] = (_) => _refusal(400, code, message);
        await _tap(tester, 'Emailni almashtirish');
        await _type(tester, 'Tiklash emaili', 'boshqa@example.com');
        await _type(tester, 'Joriy parol', 'xato1');
        await _tap(tester, 'Tasdiqlash kodini yuborish');

        expect(find.text(message), findsOneWidget);
        expect(tester.widget<PasswordField>(find.byType(PasswordField)).problem, message);
        expect(tester.widget<TextField>(_field('Tiklash emaili')).controller!.text, 'boshqa@example.com');
        expect(find.text('Tasdiqlangan: ja•••@example.com'), findsOneWidget);
        await app.close();
      });
    }

    testWidgets('that is asked for too often says so in the strip', (tester) async {
      final app = await _onProfile(tester);
      app.routes[_emailPath] = (_) => _refusal(429, 'too_many_requests', "Juda ko'p urinish");
      await _type(tester, 'Tiklash emaili', 'jasur@example.com');
      await _type(tester, 'Joriy parol', 'eski1');
      await _tap(tester, 'Tasdiqlash kodini yuborish');
      expect(find.text("Juda ko'p urinish"), findsOneWidget);
      expect(tester.widget<PasswordField>(find.byType(PasswordField)).problem, isNull);
      await app.close();
    });
  });
}
