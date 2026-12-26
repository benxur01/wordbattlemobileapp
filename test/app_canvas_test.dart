import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';

import 'package:word_battle/screens/practice_screen.dart';
import 'package:word_battle/widgets/bottom_nav.dart';
import 'package:word_battle/widgets/chain_bubble.dart';
import 'package:word_battle/widgets/duel_chat_shell.dart';
import 'package:word_battle/widgets/duel_parts.dart';
import 'package:word_battle/widgets/favorite_words_sheet.dart';
import 'package:word_battle/widgets/practice_test_input.dart';
import 'package:word_battle/widgets/wb_sheet.dart';

import 'app_driver.dart';

/// Where the app's canvas stands on the phone, and what is left of it above the
/// keyboard.
///
/// The app takes the keyboard off the canvas itself — `main.dart` tells the
/// Scaffold not to — so a mistake there hides the one thing a duel is played
/// with. It did: the canvas had the right height and was then centred in the
/// whole window, half a keyboard too low. The layout tests could not see it,
/// having a frame of their own, so these go through the real app.

const _phones = [Size(360, 640), Size(360, 784), Size(393, 852), Size(430, 932), Size(800, 1280)];
const _keyboard = 320.0;

String _name(Size size) => '${size.width.round()}×${size.height.round()}';

/// The whole of [field] lies between the status bar and the keyboard, and
/// nothing lies over it.
void _expectClear(WidgetTester tester, Finder field, Size phone) {
  final rect = tester.getRect(field);
  expect(rect.bottom, lessThanOrEqualTo(phone.height - _keyboard), reason: 'the keyboard starts there');
  expect(rect.top, greaterThanOrEqualTo(AppDriver.statusBar));
  expect(rect.left, greaterThanOrEqualTo(0));
  expect(rect.right, lessThanOrEqualTo(phone.width));
  expect(field.hitTestable(), findsOneWidget, reason: 'something covers it');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    Future<ByteData> font(String file) async =>
        ByteData.view(Uint8List.fromList(await File('assets/fonts/$file').readAsBytes()).buffer);
    await (FontLoader('SpaceGrotesk')..addFont(font('SpaceGrotesk-VariableFont_wght.ttf'))).load();
    final mono = FontLoader('JetBrainsMono');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      mono.addFont(font('JetBrainsMono-$weight.ttf'));
    }
    await mono.load();
  });

  group('the word field clears the keyboard', () {
    for (final phone in _phones) {
      testWidgets('1v1 at ${_name(phone)}', (tester) async {
        final app = AppDriver(tester);
        await app.boot(size: phone);
        await app.startDuel();
        await app.keyboard(_keyboard);

        _expectClear(tester, find.byType(DuelWordField), phone);
        await app.close();
      });

      testWidgets('2v2 at ${_name(phone)}', (tester) async {
        final app = AppDriver(tester);
        await app.boot(size: phone);
        await app.startTeamDuel();
        await app.keyboard(_keyboard);

        _expectClear(tester, find.byType(DuelWordField), phone);
        await app.close();
      });

      testWidgets('practice at ${_name(phone)}', (tester) async {
        final app = AppDriver(tester);
        app.routes['GET /api/practice/word'] =
            (_) => {'word': 'journey', 'ipa': '/ˈdʒɜːni/', 'meaning': 'sayohat', 'hints': <String>[]};
        await app.boot(size: phone);
        await tester.ensureVisible(find.text('Mashq'));
        await tester.tap(find.text('Mashq'));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(PracticeScreen), findsOneWidget);
        await app.keyboard(_keyboard);

        _expectClear(
          tester,
          find.descendant(of: find.byType(PracticeTestInput), matching: find.byType(TextField)),
          phone,
        );
        await app.close();
      });
    }
  });

  group('so does everything else that is typed into', () {
    for (final phone in const [Size(360, 640), Size(360, 784)]) {
      testWidgets('signing up, at ${_name(phone)}', (tester) async {
        final app = AppDriver(tester);
        await app.boot(size: phone, token: null);
        final toRegister = find.text("Akkountingiz yo'qmi? Ro'yxatdan o'tish");
        await tester.ensureVisible(toRegister);
        await tester.tap(toRegister);
        await tester.pump(const Duration(milliseconds: 400));

        for (var i = 0; i < 3; i++) {
          final field = find.byType(TextField).at(i);
          await tester.ensureVisible(field);
          await tester.pump();
          await tester.tap(field);
          await tester.pump();
          await app.keyboard(_keyboard);
          _expectClear(tester, field, phone);
          await app.keyboard(0);
        }
        await app.close();
      });

      testWidgets('the recovery email, at ${_name(phone)}: the tab bar does not stand over it', (tester) async {
        final app = AppDriver(tester);
        app.routes['GET /api/users/me/profile'] = (_) => {'user': me};
        app.routes['GET /api/auth/recovery-email/status'] =
            (_) => {'passwordResetAvailable': true, 'verified': false};
        await app.boot(size: phone);
        await tester.tap(find.descendant(of: find.byType(BottomNav), matching: find.text('Profil')));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));

        final field = find.widgetWithText(TextField, 'Tiklash emaili');
        await tester.scrollUntilVisible(field, 200, scrollable: find.byType(Scrollable).first);
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -120));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(field);
        await tester.pump();
        await app.keyboard(_keyboard);
        _expectClear(tester, field, phone);

        await app.keyboard(0);
        expect(find.byType(BottomNav), findsOneWidget, reason: 'back once the typing is done');
        await app.close();
      });

      testWidgets('the chat of a duel, at ${_name(phone)}', (tester) async {
        final app = AppDriver(tester);
        await app.boot(size: phone);
        await app.startDuel();
        await app.keyboard(_keyboard);
        await tester.tap(find.bySemanticsLabel('Xabar'));
        await tester.pump(const Duration(milliseconds: 400));

        final field = find.descendant(of: find.byType(DuelChatShell), matching: find.byType(TextField));
        _expectClear(tester, field, phone);
        _expectClear(tester, find.byType(DuelWordField), phone);
        await app.close();
      });

      testWidgets('what is wrong with a player, at ${_name(phone)}', (tester) async {
        final app = AppDriver(tester);
        await app.boot(size: phone);
        await app.startDuel();
        await tester.tap(find.bySemanticsLabel('Shikoyat qilish yoki bloklash'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.text('Shikoyat qilish'));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));

        final field = find.descendant(of: find.byType(WBDialog), matching: find.byType(EditableText));
        await tester.tap(field);
        await tester.pump();
        await app.keyboard(_keyboard);
        // The box may still reach under the buttons; the line being written may
        // not.
        final line = tester.getRect(field).topLeft & const Size(20, 18);
        final area = tester.getRect(find.ancestor(of: field, matching: find.byType(Scrollable)).last);
        expect(line.top, greaterThanOrEqualTo(area.top));
        expect(line.bottom, lessThanOrEqualTo(area.bottom));
        expect(line.bottom, lessThan(phone.height - _keyboard));
        await app.close();
      });

      for (final textScale in const [1.0, 2.0]) {
        final where = 'at ${_name(phone)}${textScale == 1 ? '' : ' and ${textScale.round()}× type'}';

        // A search is no use without a line of what it finds.
        testWidgets('a favourite word, $where, with the list in view', (tester) async {
          final app = AppDriver(tester);
          app.routes['GET /api/practice/word'] =
              (_) => {'word': 'journey', 'ipa': '/ˈdʒɜːni/', 'meaning': 'sayohat', 'hints': <String>[]};
          app.routes['GET /api/users/me/favorites'] = (_) => [
                for (final word in ['harbour', 'window', 'winter', 'zebra']) {'word': word, 'meaning': '…'},
              ];
          await app.boot(size: phone, textScale: textScale);
          await tester.ensureVisible(find.text('Mashq'));
          await tester.tap(find.text('Mashq'));
          await tester.pump(const Duration(milliseconds: 400));
          final link = find.bySemanticsLabel("Sevimli so'zlar lug'atini ochish");
          await tester.scrollUntilVisible(link, 150, scrollable: find.byType(Scrollable).first);
          await tester.pump();
          await tester.tap(link);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));

          final field = find.descendant(of: find.byType(FavoriteWordsSheet), matching: find.byType(TextField));
          await tester.tap(field);
          await tester.pump();
          await app.keyboard(_keyboard);
          _expectClear(tester, field, phone);
          _expectClear(tester, find.text('harbour'), phone);

          await tester.enterText(field, 'qqq');
          await tester.pump();
          expect(tester.takeException(), isNull);
          final nothing = tester.getRect(find.text("«qqq» bo'yicha sevimli so'z topilmadi"));
          expect(nothing.top, lessThan(phone.height - _keyboard - 20 * textScale));
          await app.close();
        });

        for (final team in [false, true]) {
          testWidgets('${team ? 'a team' : 'a player'} for a tournament, $where, up to the invitations',
              (tester) async {
            final app = AppDriver(tester);
            app.routes['GET /api/friends'] = (_) => [
                  for (var i = 1; i <= 8; i++)
                    {
                      'user': {'id': 10 + i, 'nickname': 'dost_$i', 'initial': 'D', 'rating': 1200},
                      'online': true,
                      'inBattle': false,
                    },
                ];
            var invitations = 0;
            app.routes['POST /api/tournaments'] = (_) => {'id': 7, 'size': 4};
            app.routes['POST /api/tournaments/7/invite${team ? '-team' : ''}'] = (_) => {'sent': ++invitations};
            await app.boot(size: phone, textScale: textScale);
            Future<void> choose(Finder option) async {
              await tester.tap(option);
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 400));
            }

            await choose(find.descendant(of: find.byType(BottomNav), matching: find.text("Do'stlar")));
            await choose(find.text('Turnir tashkil qilish'));
            for (final label in [
              "Do'stlar bilan",
              team ? 'Jamoaviy · 2v2' : 'Yakka · 1v1',
              team ? '4 jamoa' : '4 kishi',
            ]) {
              await tester.scrollUntilVisible(find.text(label), 60, scrollable: find.byType(Scrollable));
              await tester.pump();
              await choose(find.text(label));
            }

            final search = find.byType(TextField);
            await tester.tap(search);
            await tester.pump();
            await app.keyboard(_keyboard);
            expect(tester.takeException(), isNull);
            _expectClear(tester, search, phone);
            final list = find.byType(ListView);
            Finder friend(int i) => find.descendant(of: list, matching: find.text('dost_$i'));
            _expectClear(tester, friend(1), phone);
            expect(tester.getRect(friend(1)).bottom, lessThanOrEqualTo(tester.getRect(list).bottom));

            for (var i = 1; i <= (team ? 8 : 4); i++) {
              await tester.enterText(search, 'dost_$i');
              await tester.pump();
              await tester.scrollUntilVisible(
                friend(i),
                40,
                scrollable: find.descendant(of: list, matching: find.byType(Scrollable)),
              );
              await tester.pump();
              await choose(friend(i));
              if (team && i.isOdd) {
                expect(find.text("dost_$i kim bilan o'ynaydi?").hitTestable(), findsOneWidget);
              }
            }
            expect(tester.takeException(), isNull);
            final send = find.text('Taklif yuborish');
            _expectClear(tester, send, phone);
            await tester.tap(send);
            for (var i = 0; i < 10; i++) {
              await tester.pump();
            }
            expect(invitations, 4);
            await app.close();
          });

          // The header and the chat still stand at their full height when the
          // keyboard starts to take their room, at once or a frame at a time.
          testWidgets('a word under the open chat, ${team ? '2v2' : '1v1'} $where', (tester) async {
            final app = AppDriver(tester);
            await app.boot(size: phone, textScale: textScale);
            await (team ? app.startTeamDuel() : app.startDuel());
            await tester.tap(find.bySemanticsLabel('Xabar'));
            await tester.pump(const Duration(milliseconds: 400));

            for (final slides in [false, true]) {
              await app.keyboard(0);
              for (var ms = 0; ms <= 480; ms += 16) {
                final up = slides ? Curves.fastOutSlowIn.transform(math.min(1, ms / 285)) : 1.0;
                tester.view.viewInsets = FakeViewPadding(bottom: _keyboard * up * 3);
                await tester.pump(const Duration(milliseconds: 16));
                expect(tester.takeException(), isNull, reason: '$ms ms after it ${slides ? 'started' : 'came'} up');
              }
              _expectClear(tester, find.byType(DuelWordField), phone);
              _expectClear(
                tester,
                find.descendant(of: find.byType(DuelChatShell), matching: find.byType(TextField)),
                phone,
              );
            }
            await app.close();
          });
        }
      }
    }
  });

  testWidgets('a notice does not lie over the word field while it is typed into', (tester) async {
    final app = AppDriver(tester);
    await app.boot();
    await app.startDuel();
    await app.receive('error', {'message': "Juda ko'p xabar yuborildi"});
    final notice = find.text("Juda ko'p xabar yuborildi");
    expect(tester.getRect(notice).bottom, greaterThan(700), reason: 'at the foot of the screen');

    await app.keyboard(_keyboard);
    expect(notice.hitTestable(), findsOneWidget);
    expect(tester.getRect(notice).bottom, lessThan(tester.getRect(find.byType(DuelWordField)).top));
    _expectClear(tester, find.byType(DuelWordField), const Size(360, 784));

    await tester.tap(notice);
    await tester.pump();
    expect(notice, findsNothing);
    await app.close();
  });

  for (final phone in const [Size(360, 784), Size(393, 852), Size(430, 932)]) {
    testWidgets('the canvas goes from edge to edge at ${_name(phone)}', (tester) async {
      final app = AppDriver(tester);
      await app.boot(size: phone);

      for (final keyboard in [0.0, _keyboard]) {
        await app.startDuel();
        await app.keyboard(keyboard);
        final board = tester.getRect(find.byType(DuelBoardSpace));
        expect(board.left, moreOrLessEquals(0, epsilon: .01));
        expect(board.right, moreOrLessEquals(phone.width, epsilon: .01));
        expect(board.bottom, moreOrLessEquals(phone.height - keyboard, epsilon: .01));
        final header = tester.getRect(find.byType(DuelHeader));
        expect(header.top, moreOrLessEquals(AppDriver.statusBar, epsilon: .01));
      }
      await app.close();
    });
  }

  for (final team in [false, true]) {
    testWidgets('a ${team ? '2v2' : '1v1'} chain stays at its newest word whatever takes its room', (tester) async {
      final app = AppDriver(tester);
      final kind = team ? 'team_duel' : 'duel';
      final id = team ? 'team-duel-1' : 'duel-1';
      await app.boot(size: const Size(360, 640));
      await (team ? app.startTeamDuel() : app.startDuel());
      await app.receive('$kind.update', {
        'duelId': id,
        'yourTurn': true,
        'turnPlayerId': 1,
        'needLetter': 't',
        'timeLeftMs': 14000,
        'turnSeconds': 15,
        'chain': [
          for (final (i, word) in ['apple', 'elephant', 'tiger', 'rabbit', 'table', 'eagle', 'east'].indexed)
            {'word': word, 'mine': i.isEven, 'playerId': i.isEven ? 1 : 2, 'spentMs': 1800},
        ],
      });
      await tester.pump(const Duration(milliseconds: 400));

      final newest = find.byWidgetPredicate(
        (w) => (w is ChainBubble && w.word == 'east') || (w is TeamChainBubble && w.word == 'east'),
      );
      final list = find.ancestor(of: newest, matching: find.byType(ListView));
      final chain = tester.widget<ListView>(list).controller!;
      // Every frame of it, and past the time the header takes to close up.
      Future<void> expectAtTheEnd(String when) async {
        for (var ms = 0; ms < 500; ms += 16) {
          await tester.pump(Duration(milliseconds: ms == 0 ? 0 : 16));
          expect(
            chain.offset,
            moreOrLessEquals(chain.position.maxScrollExtent, epsilon: 1),
            reason: '$ms ms after $when',
          );
        }
      }

      // All at once, the way it comes on an older Android.
      tester.view.viewInsets = const FakeViewPadding(bottom: _keyboard * 3);
      await expectAtTheEnd('the keyboard came up');
      final word = tester.getRect(find.descendant(of: newest, matching: find.byType(Text)).first);
      expect(word.top, greaterThanOrEqualTo(tester.getRect(list).top));
      expect(word.bottom, lessThanOrEqualTo(tester.getRect(list).bottom));

      await app.receive('$kind.rejected', {'duelId': id, 'message': "«T» harfi bilan boshlanishi kerak"});
      await expectAtTheEnd('a refused word');
      await tester.tap(find.bySemanticsLabel('Xabar'));
      await expectAtTheEnd('the chat opened');
      tester.view.viewInsets = FakeViewPadding.zero;
      await expectAtTheEnd('the keyboard went away');
      await app.close();
    });
  }

  testWidgets('on a short phone the bot duel keeps its power-ups in reach while typing', (tester) async {
    final app = AppDriver(tester);
    await app.boot(size: const Size(360, 640));
    await app.startDuel(rated: false);
    await app.keyboard(_keyboard);
    expect(tester.takeException(), isNull);

    expect(find.bySemanticsLabel('Jangdan chiqish').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Maslahat'));
    await tester.pump();
    expect(app.sent, contains('duel.power_up'));
    // Not at the expense of the chain, which is what they are used on.
    final field = tester.getRect(find.byType(DuelInputArea));
    final bar = tester.getRect(find.byType(DuelSocialBar));
    expect(field.top - bar.bottom, greaterThan(40));
    await app.close();
  });
}
