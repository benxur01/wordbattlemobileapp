import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:word_battle/screens/lobby_screen.dart';
import 'package:word_battle/screens/onboarding1_screen.dart';
import 'package:word_battle/theme.dart';
import 'package:word_battle/widgets/wb_card.dart';
import 'package:word_battle/widgets/wb_controls.dart';

import 'app_driver.dart';

/// The strip along the bottom of the screen, and whether it is bad news.
///
/// It was drawn for failures and then used for everything: "Parol yangilandi"
/// and "Chaqiruv rad etildi" came up in the same red, under the same warning
/// sign, as a connection that had been lost.

enum _Kind {
  error(Icons.error_rounded),
  success(Icons.check_circle_rounded),
  info(Icons.info_rounded);

  const _Kind(this.icon);

  final IconData icon;

  WBTone get tone => switch (this) {
        error => WBTone.red,
        success => WBTone.green,
        info => WBTone.blue,
      };
}

void _expectNotice(WidgetTester tester, String text, _Kind kind) {
  expect(find.text(text), findsOneWidget);
  final strip = find.ancestor(of: find.text(text), matching: find.byType(WBCard));
  expect(tester.widget<WBCard>(strip).tone, same(kind.tone), reason: '"$text" is a matter of ${kind.name}');
  expect(find.descendant(of: strip, matching: find.byIcon(kind.icon)), findsOneWidget);
}

http.Response _refusal(int status, Map<String, Object?> body) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json; charset=utf-8'});

/// Signed out, with the [answers] of the server's account calls.
Future<AppDriver> _signedOut(WidgetTester tester, Map<String, Object?> answers) async {
  final app = AppDriver(tester);
  for (final MapEntry(key: call, value: answer) in answers.entries) {
    app.routes['POST /api/auth/$call'] = (_) => answer;
  }
  await app.boot(token: null);
  expect(find.byType(Onboarding1Screen), findsOneWidget);
  return app;
}

Future<void> _tap(AppDriver app, String label) async {
  await app.tester.ensureVisible(find.text(label));
  await app.tester.pump();
  await app.tap(label);
}

Future<void> _fill(AppDriver app, List<String> fields) async {
  for (final (i, text) in fields.indexed) {
    await app.tester.enterText(find.byType(EditableText).at(i), text);
    await app.tester.pump();
  }
}

void main() {
  testWidgets('what has gone wrong is an error', (tester) async {
    final app = AppDriver(tester);
    await app.boot();

    await app.receive('error', {'code': 'not_friends', 'message': "Avval do'st bo'lish kerak"});
    _expectNotice(tester, "Avval do'st bo'lish kerak", _Kind.error);

    app.channel.die();
    await tester.pump();
    _expectNotice(tester, 'Aloqa uzildi — qayta ulanmoqda…', _Kind.error);
    await app.close();
  });

  testWidgets('a new password is good news, a wrong one is not', (tester) async {
    final app = await _signedOut(tester, {
      'password-reset/request': {'deliveryAvailable': true},
      'password-reset/complete': null,
      'login': _refusal(400, {'code': 'bad_credentials', 'message': "Taxallus yoki parol noto'g'ri"}),
    });

    await _tap(app, 'Parolni unutdingizmi?');
    await _fill(app, ['jasur@example.com']);
    await _tap(app, 'Tiklash kodini yuborish');
    _expectNotice(tester, 'Agar email tasdiqlangan bo‘lsa, tiklash kodi yuborildi.', _Kind.success);

    await _fill(app, ['jasur@example.com', '12345678', 'yangi1parol']);
    await _tap(app, 'Parolni yangilash');
    _expectNotice(tester, 'Parol yangilandi. Endi yangi parol bilan kiring.', _Kind.success);

    await app.tap('Parol yangilandi. Endi yangi parol bilan kiring.');
    await _fill(app, ['jasur_07', 'eski1parol']);
    await _tap(app, 'Kirish');
    _expectNotice(tester, "Taxallus yoki parol noto'g'ri", _Kind.error);
    await app.close();
  });

  testWidgets('a code that could not be sent is not good news', (tester) async {
    final app = await _signedOut(tester, {
      'password-reset/request': {'deliveryAvailable': false},
    });

    await _tap(app, 'Parolni unutdingizmi?');
    await _fill(app, ['jasur@example.com']);
    await _tap(app, 'Tiklash kodini yuborish');

    _expectNotice(tester, 'Pochta xizmati sozlanmagan — emailga kod yuborilmadi.', _Kind.error);
    await app.close();
  });

  for (final (sent, notice) in [
    (true, 'Emailni tasdiqlash kodi yuborildi — profilga kirib tasdiqlang.'),
    (false, 'Akkaunt yaratildi. Emailni Profil bo‘limidan tasdiqlashingiz mumkin.'),
  ]) {
    testWidgets('a new account is good news, its code ${sent ? 'sent' : 'not sent yet'}', (tester) async {
      final app = await _signedOut(tester, {
        'register': {'token': 'token', 'user': me, 'recoveryEmailSent': sent},
      });

      await _tap(app, "Akkountingiz yo'qmi? Ro'yxatdan o'tish");
      await _fill(app, ['jasur_07', 'jasur@example.com', 'parol123']);
      await tester.ensureVisible(find.byType(WBCheckBox));
      await tester.tap(find.byType(WBCheckBox));
      await tester.pump();
      await _tap(app, "Ro'yxatdan o'tish");
      for (var i = 0; i < 10 && find.byType(LobbyScreen).evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.byType(LobbyScreen), findsOneWidget);
      _expectNotice(tester, notice, _Kind.success);
      await app.close();
    });
  }

  // Nothing has failed and nothing was achieved: it is what somebody else did,
  // or what the server decided.
  for (final (what, lead, type, payload, notice)
      in <(String, List<(String, Map<String, Object?>)>, String, Map<String, Object?>, String)>[
    (
      'a challenge that is turned down',
      [
        ('invite.sent', {'inviteId': 'i-1', 'to': friend, 'expiresInSeconds': 12}),
      ],
      'invite.declined',
      {'inviteId': 'i-1'},
      'Chaqiruv rad etildi',
    ),
    (
      'a challenge that is taken back',
      [
        ('invite.incoming', {'inviteId': 'i-1', 'from': friend, 'expiresInSeconds': 12}),
      ],
      'invite.declined',
      {'inviteId': 'i-1'},
      'Chaqiruv bekor qilindi',
    ),
    (
      'a team invite that is turned down',
      [
        ('team_invite.sent', {'inviteId': 'i-1', 'to': friend, 'expiresInSeconds': 12}),
      ],
      'team_invite.declined',
      {'inviteId': 'i-1'},
      'Jamoa taklifi rad etildi',
    ),
    (
      'a team that breaks up',
      [
        ('team.formed', {'teamId': 1, 'partner': partner}),
      ],
      'team.disbanded',
      {'reason': 'cancelled'},
      'sardor_b jamoani bekor qildi',
    ),
    ('a duel that is called off', [], 'duel.aborted', {}, 'Jang bekor qilindi'),
    ('a 2v2 duel that is called off', [], 'team_duel.aborted', {}, 'Jamoa jangi bekor qilindi'),
    (
      'a tournament that is called off',
      [],
      'tournament.cancelled',
      {'tournamentId': 7, 'name': 'Kuz kubogi'},
      "'Kuz kubogi' turniri bekor qilindi",
    ),
  ]) {
    testWidgets('$what is only news', (tester) async {
      final app = AppDriver(tester);
      await app.boot();
      for (final (type, payload) in lead) {
        await app.receive(type, payload);
      }

      await app.receive(type, payload);

      _expectNotice(tester, notice, _Kind.info);
      await app.close();
    });
  }

  testWidgets('a watched duel that is called off is only news', (tester) async {
    final app = AppDriver(tester);
    app.routes['GET /api/friends'] = (_) => [
          {'user': friend, 'online': true, 'inBattle': true},
        ];
    await app.boot();
    await app.tab("Do'stlar");
    await app.tap('Kuzatish');
    await app.receive('duel.spectate_state', {'duelId': 'watched', 'playerOne': friend, 'playerTwo': stranger});

    await app.receive('duel.spectate_ended', {'reason': 'aborted'});

    _expectNotice(tester, 'Kuzatilayotgan jang bekor qilindi', _Kind.info);
    await app.close();
  });
}
