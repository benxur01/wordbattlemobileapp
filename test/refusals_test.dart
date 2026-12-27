import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:word_battle/screens/lobby_screen.dart';
import 'package:word_battle/screens/onboarding1_screen.dart';
import 'package:word_battle/screens/onboarding2_screen.dart';
import 'package:word_battle/theme.dart';
import 'package:word_battle/widgets/duel_chat_shell.dart';
import 'package:word_battle/widgets/wb_controls.dart';

import 'app_driver.dart';

/// What the server will not have: a nickname, a chat message, the name of a
/// tournament. Its reason belongs where the player can do something about it.

const _badMessage = "Xabarda odobsiz yoki haqoratli so'z bor, u yuborilmadi";
const _badNickname = "Taxallusda odobsiz yoki haqoratli so'z bor, boshqasini tanlang";
const _badName = "Turnir nomida odobsiz yoki haqoratli so'z bor, boshqa nom tanlang";

http.Response _refusal(int status, String code, String message) => http.Response(
      jsonEncode({'code': code, 'message': message}),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

/// The field of the chat, the first on the board from the top.
Finder get _chatField => find.descendant(of: find.byType(DuelChatShell), matching: find.byType(EditableText));

String _draft(WidgetTester tester) => tester.widget<EditableText>(_chatField).controller.text;

/// The lines of the chat, without what is being written.
Finder _line(String text) =>
    find.descendant(of: find.byType(DuelChatShell), matching: find.byWidgetPredicate((w) => w is Text && w.data == text));

Future<void> _write(AppDriver app, String text) async {
  await app.tester.enterText(_chatField, text);
  await app.tester.pump();
}

Future<void> _send(AppDriver app, String text) async {
  await _write(app, text);
  await app.tester.tap(find.bySemanticsLabel('Xabarni yuborish'));
  await app.tester.pump();
}

/// Longer than the server wants between two messages.
Future<void> _wait(AppDriver app) => app.tester.pump(const Duration(milliseconds: 500));

void main() {
  for (final (name, start, id, other) in [
    ('a duel', (AppDriver app) => app.startDuel(), 'duel-1', 'duel'),
    ('a 2v2 duel', (AppDriver app) => app.startTeamDuel(), 'team-duel-1', 'team_duel'),
  ]) {
    group('the chat of $name', () {
      Future<AppDriver> chatting(WidgetTester tester) async {
        final app = AppDriver(tester);
        await app.boot();
        await start(app);
        await tester.tap(find.bySemanticsLabel('Xabar'));
        await tester.pump();
        expect(_chatField, findsOneWidget);
        return app;
      }

      for (final (code, reason) in [
        ('message_offensive', _badMessage),
        ('message_too_long', 'Xabar juda uzun (200 belgigacha)'),
        ('too_fast', 'Sekinroq'),
      ]) {
        testWidgets('takes a message back on $code', (tester) async {
          final app = await chatting(tester);
          await _send(app, 'salom');
          await _wait(app);
          await _send(app, 'yomon gap');
          expect(_line('yomon gap'), findsOneWidget);
          expect(_draft(tester), isEmpty);

          await app.receive('error', {'code': code, 'message': reason});

          expect(_line('yomon gap'), findsNothing);
          expect(_line('salom'), findsOneWidget);
          expect(_draft(tester), 'yomon gap');
          expect(_line(reason), findsOneWidget);
          expect(find.text(reason), findsOneWidget, reason: 'and not in a banner over the board as well');

          await _wait(app);
          await _send(app, 'yaxshi gap');
          expect(_line(reason), findsNothing);
          expect(_line('yaxshi gap'), findsOneWidget);
          await app.close();
        });
      }

      testWidgets('takes back the one that was too fast, not the one before it', (tester) async {
        final app = await chatting(tester);
        await _send(app, 'birinchi');
        await _send(app, 'ikkinchi');
        await app.receive('error', {'code': 'message_offensive', 'message': _badMessage});
        expect(_line('birinchi'), findsNothing);
        expect(_line('ikkinchi'), findsOneWidget);

        await app.receive('error', {'code': 'too_fast', 'message': 'Sekinroq'});
        expect(_line('ikkinchi'), findsNothing);
        expect(_draft(tester), 'ikkinchi birinchi', reason: 'neither is lost');
        await app.close();
      });

      testWidgets('keeps what has been written meanwhile', (tester) async {
        final app = await chatting(tester);
        await _send(app, 'yomon gap');
        await _write(app, 'yana');

        await app.receive('error', {'code': 'message_offensive', 'message': _badMessage});

        expect(_draft(tester), 'yomon gap yana');
        await app.close();
      });

      testWidgets('opens again if it was closed', (tester) async {
        final app = await chatting(tester);
        await _send(app, 'yomon gap');
        await tester.tap(find.bySemanticsLabel('Xabar'));
        await tester.pump();
        expect(_chatField, findsNothing);

        await app.receive('error', {'code': 'message_offensive', 'message': _badMessage});

        expect(_draft(tester), 'yomon gap');
        expect(_line(_badMessage), findsOneWidget);
        await app.close();
      });

      testWidgets('does not blame a message for a reaction sent too soon', (tester) async {
        final app = await chatting(tester);
        await _send(app, 'salom');
        await tester.tap(find.bySemanticsLabel('Xabar'));
        await tester.pump();
        await tester.tap(find.text('👏').first);
        await tester.pump();
        expect(app.sent.last, '$other.reaction');

        await app.receive('error', {'code': 'too_fast', 'message': 'Sekinroq'});

        expect(find.text('Sekinroq'), findsOneWidget);
        expect(_chatField, findsNothing);
        await app.close();
      });

      testWidgets('does not show what never left the phone as sent', (tester) async {
        final app = await chatting(tester);
        app.channel.die();
        await tester.pump();

        await _send(app, 'salom');

        expect(_line('salom'), findsNothing);
        expect(_draft(tester), 'salom');
        expect(_line("Aloqa yo'q — xabar yuborilmadi"), findsOneWidget);
        await app.close();
      });

      for (final (height, textScale, banner) in [(640.0, 1.0, 1), (680.0, 1.2, 1), (784.0, 1.0, 0)]) {
        testWidgets('says why above the keyboard, ${height.round()}dp high at $textScale× type', (tester) async {
          final app = AppDriver(tester);
          await app.boot(size: Size(360, height), textScale: textScale);
          await start(app);
          await tester.tap(find.bySemanticsLabel('Xabar'));
          await app.keyboard(320);
          await _send(app, 'yomon gap');

          await app.receive('error', {'code': 'message_offensive', 'message': _badMessage});

          expect(_draft(tester), 'yomon gap');
          expect(find.byIcon(Icons.error_rounded), findsNWidgets(banner));
          expect(find.text(_badMessage), findsAtLeast(1));
          await app.close();
        });
      }

      testWidgets('an error of something else leaves it alone', (tester) async {
        final app = await chatting(tester);
        await _send(app, 'salom');

        await app.receive('error', {'code': 'frame_failed', 'message': 'Xatolik'});

        expect(_line('salom'), findsOneWidget);
        expect(_draft(tester), isEmpty);
        expect(find.text('Xatolik'), findsOneWidget);
        await app.receive('$other.finished', {'duelId': id, 'result': 'lose', 'partner': partner});
        await app.close();
      });
    });
  }

  group('a nickname', () {
    for (final (code, status, message) in [
      ('nickname_invalid', 400, _badNickname),
      ('nickname_taken', 409, 'Bu taxallus band'),
    ]) {
      testWidgets('of a new account that is refused as $code is marked in its field', (tester) async {
        final app = AppDriver(tester);
        app.routes['POST /api/auth/register'] = (_) => _refusal(status, code, message);
        await app.boot(token: null);
        Future<void> press(Finder what) async {
          await tester.ensureVisible(what);
          await tester.tap(what);
          await tester.pump();
          await tester.pump();
        }

        await press(find.text("Akkountingiz yo'qmi? Ro'yxatdan o'tish"));
        for (final (i, text) in ['yomon', 'jasur@example.com', 'abcdefg1'].indexed) {
          await tester.enterText(find.byType(EditableText).at(i), text);
        }
        await press(find.byType(WBCheckBox));
        await press(find.text("Ro'yxatdan o'tish"));

        WBFieldBox field() => tester.widgetList<WBFieldBox>(find.byType(WBFieldBox)).first;
        expect(find.text(message), findsOneWidget);
        expect(field().tone, same(WBTone.red));
        final below = tester.getTopLeft(find.text(message)).dy - tester.getBottomLeft(find.byType(WBFieldBox).first).dy;
        expect(below, inInclusiveRange(0, 12));

        await tester.enterText(find.byType(EditableText).first, 'yaxshi');
        await tester.pump();
        expect(find.text(message), findsNothing);
        expect(find.byType(Onboarding1Screen), findsOneWidget);
        await app.close();
      });
    }

    Future<AppDriver> choosing(WidgetTester tester, http.Response refusal) async {
      final app = AppDriver(tester);
      app.routes.addAll({
        'GET /api/users/me': (_) => {...me, 'nickname': null},
        'GET /api/users/nickname/check': (_) => {'available': true, 'suggestions': <String>[]},
        'PUT /api/users/me/nickname': (_) => refusal,
      });
      await app.boot();
      expect(find.byType(Onboarding2Screen), findsOneWidget);
      await tester.enterText(find.byType(EditableText), 'jasur_07');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      return app;
    }

    testWidgets('that cannot be had says why under its field', (tester) async {
      final app = await choosing(tester, _refusal(400, 'nickname_invalid', _badNickname));
      await app.tap('Arenaga kirish');
      await tester.pump();

      expect(find.text(_badNickname), findsOneWidget);
      expect(find.textContaining('band'), findsNothing);
      await app.close();
    });

    const locked = "Taxallusingizni administrator almashtirgan, uni 25-yanvardan keyin o'zgartira olasiz";

    testWidgets('that may not be changed yet is not said to be taken or bad', (tester) async {
      final app = await choosing(tester, _refusal(403, 'nickname_locked', locked));
      await app.tap('Arenaga kirish');
      await tester.pump();

      expect(find.text(locked), findsOneWidget);
      expect(find.textContaining('band'), findsNothing);
      expect(tester.widget<WBFieldBox>(find.byType(WBFieldBox)).tone, isNull);
      await app.close();
    });

    testWidgets('that an administrator has given meanwhile lets the player in', (tester) async {
      final app = await choosing(tester, _refusal(403, 'nickname_locked', locked));
      app.routes['GET /api/users/me'] = (_) => me;
      await app.tap('Arenaga kirish');
      await tester.pump();
      await tester.pump();

      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(find.text(locked), findsOneWidget);
      await app.close();
    });
  });

  testWidgets('a tournament that cannot be named after the player says why', (tester) async {
    final app = AppDriver(tester);
    app.routes['POST /api/tournaments'] = (_) => _refusal(400, 'name_offensive', _badName);
    await app.boot();
    await app.tab("Do'stlar");
    await app.tap('Turnir tashkil qilish');
    await app.tap('Ommaviy');
    await app.tap('4 kishi');
    await app.tap('Turnir yaratish');
    await tester.pump();

    expect(find.text('$_badName. Turnir taxallusingiz bilan nomlanadi.'), findsOneWidget);
    await app.close();
  });
}
