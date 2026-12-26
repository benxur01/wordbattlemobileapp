import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderEditable, RenderParagraph;
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';

import 'package:word_battle/api/duel_models.dart';
import 'package:word_battle/api/models.dart';
import 'package:word_battle/api/tournament_models.dart';
import 'package:word_battle/screens/incoming_screen.dart';
import 'package:word_battle/screens/organize_tournament_screen.dart';
import 'package:word_battle/screens/tournaments_browse_screen.dart';
import 'package:word_battle/theme.dart';
import 'package:word_battle/widgets/duel_chat_shell.dart';
import 'package:word_battle/widgets/player_actions.dart';
import 'package:word_battle/widgets/practice_parts.dart';
import 'package:word_battle/widgets/sound_settings_card.dart';

import 'layout_harness.dart';

/// Without this the test binding measures every string in its placeholder
/// font, where each glyph is a full em square — text comes out ~80% wider than
/// Space Grotesk and every row reports a false overflow.
Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> paths) async {
    final loader = FontLoader(family);
    for (final path in paths) {
      loader.addFont(File(path).readAsBytes().then((b) => ByteData.view(Uint8List.fromList(b).buffer)));
    }
    await loader.load();
  }

  await load('SpaceGrotesk', ['assets/fonts/SpaceGrotesk-VariableFont_wght.ttf']);
  await load('JetBrainsMono', [
    'assets/fonts/JetBrainsMono-Regular.ttf',
    'assets/fonts/JetBrainsMono-Medium.ttf',
    'assets/fonts/JetBrainsMono-SemiBold.ttf',
    'assets/fonts/JetBrainsMono-Bold.ttf',
  ]);
}

/// The phone the game was drawn on and a short one, each as it comes and with
/// the largest type Android offers.
const _phones = [phone, Size(360, 640)];
const _textScales = [1.0, 2.0];

/// The lines on screen with less height than their letters take. A box of a
/// fixed size does that to large type, and a field to whatever is longer than it
/// is wide; nothing is thrown for either, the letters are just cut through.
Iterable<String> _cutThrough(WidgetTester tester) sync* {
  for (final object in tester.allRenderObjects.toSet()) {
    if (object is RenderParagraph && object.hasSize && object.size.width > 0) {
      final needed = object.getMaxIntrinsicHeight(object.size.width);
      if (object.size.height < needed * .95) {
        yield '"${object.text.toPlainText()}" has ${object.size.height.round()} of ${needed.round()}';
      }
    } else if (object is RenderEditable && object.size.height < object.preferredLineHeight - 1) {
      yield 'a field has ${object.size.height.round()} of ${object.preferredLineHeight.round()}';
    }
  }
}

final _word = RegExp(r"[\p{L}\p{N}_'’%/]+", unicode: true);

/// The words that start on one line and end on the next, which is what a text
/// does with a word wider than itself.
Iterable<String> _brokenWords(WidgetTester tester) sync* {
  for (final object in tester.allRenderObjects.toSet()) {
    if (object is! RenderParagraph || !object.hasSize) continue;
    final text = object.text.toPlainText();
    for (final word in _word.allMatches(text)) {
      final parts = object.getBoxesForSelection(TextSelection(baseOffset: word.start, extentOffset: word.end));
      if (parts.isEmpty) continue;
      // Half a letter down is another line: in a heading they overlap.
      if (parts.last.top - parts.first.top > (parts.first.bottom - parts.first.top) / 2) {
        yield '"${word[0]}" in "$text"';
      }
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);

  for (final size in _phones) {
    for (final textScale in _textScales) {
      final where = 'on a ${size.width.round()}×${size.height.round()}dp phone'
          '${textScale == 1 ? '' : ' at ${textScale.round()}× type'}';

      Future<void> layOut(WidgetTester tester, String key, {double keyboardInset = 0}) async {
        tester.view.physicalSize = size * 3;
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          canvas(buildScreens()[key]!, size: size, keyboardInset: keyboardInset, textScale: textScale),
        );
        await tester.pump(const Duration(milliseconds: 400));
        await reach(tester, key);
        expect(tester.takeException(), isNull);
        expect(_cutThrough(tester), isEmpty);
        expect(_brokenWords(tester), isEmpty);
      }

      for (final key in buildScreens().keys) {
        testWidgets('$key lays out $where', (tester) => layOut(tester, key));
      }

      // The screens with a text field, with the keyboard covering 320dp.
      for (final key in [
        'onb1',
        'onb1-dev',
        'onb1-sign-up',
        'onb1-sign-up-refused',
        'onb2-locked',
        'onb2-idle',
        'onb2-taken',
        'duel',
        'duel-error',
        'duel-substituted',
        'duel-bot',
        'duel-unrated',
        'duel-chat-refused',
        'practice',
        'practice-no-hints',
        'friends',
        'team-duel',
        'team-duel-error',
        'team-duel-substituted',
        'team-duel-unrated',
        'team-duel-chat-refused',
      ]) {
        testWidgets('$key lays out $where with the keyboard open',
            (tester) => layOut(tester, key, keyboardInset: keyboard));
      }
    }
  }

  // The chat lies over the board and the two fields share what the keyboard
  // leaves of it, which is little more or less with every phone.
  for (final key in ['duel', 'team-duel']) {
    for (final textScale in _textScales) {
      testWidgets('$key has room for its chat on a phone of any height'
          '${textScale == 1 ? '' : ' at ${textScale.round()}× type'}', (tester) async {
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        for (final keyboardInset in [0.0, keyboard]) {
          for (var height = 640.0; height <= 800; height += 8) {
            final size = Size(360, height);
            tester.view.physicalSize = size * 3;
            await tester.pumpWidget(
              canvas(buildScreens()[key]!, size: size, keyboardInset: keyboardInset, textScale: textScale),
            );
            await tester.pump(const Duration(milliseconds: 400));
            if (find.byType(DuelChatShell).evaluate().isEmpty) {
              await tester.tap(find.bySemanticsLabel('Xabar'));
              await tester.pump(const Duration(milliseconds: 400));
              await tester.pump(const Duration(milliseconds: 400));
            }
            final where = '${height.round()}dp high, the keyboard ${keyboardInset.round()}dp';
            expect(tester.takeException(), isNull, reason: where);
            expect(_cutThrough(tester), isEmpty, reason: where);
          }
        }
      });
    }
  }

  // A box of a fixed size draws no stripes when its text is too large for it: it
  // breaks a number in two, or cuts the sides off a letter.
  Future<RenderParagraph> atTwiceTheType(WidgetTester tester, String key, String text) async {
    tester.view.physicalSize = phone * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(canvas(buildScreens()[key]!, textScale: 2));
    await tester.pump(const Duration(milliseconds: 400));
    return tester.renderObject(find.text(text));
  }

  for (final (key, what, text) in [
    ('duel', 'the seconds left', '12'),
    ('duel', 'the letter to begin with', 'W'),
    ('duel', 'the reactions', '🔥'),
    ('bot-setup', "the bot's rating", '1400'),
  ]) {
    testWidgets('$key shows $what whole at 2× type', (tester) async {
      final paragraph = await atTwiceTheType(tester, key, text);
      expect(paragraph.size.width, greaterThanOrEqualTo(paragraph.getMaxIntrinsicWidth(double.infinity) - .01));
    });
  }

  // The names and words on the screens above are short ones. A nickname can have
  // sixteen letters, and it goes into headings of all sizes.
  const player = UserDto(
    id: 2,
    nickname: 'shahzod_the_best',
    displayName: 'shahzod_the_best',
    initial: 'S',
    city: null,
    rating: 1188,
    streakDays: 0,
  );
  for (final (what, screen, taps) in <(String, Widget, List<String>)>[
    (
      'an invitation',
      IncomingScreen(
        invite: PendingInvite(inviteId: 'inv-1', user: player, secondsLeft: 12),
        clock: const AlwaysStoppedAnimation(Duration(seconds: 9)),
        onAccept: () {},
        onDismiss: () {},
      ),
      const [],
    ),
    (
      'a tournament on the list',
      TournamentsBrowseScreen(
        tournaments: const [
          TournamentSummary(
            id: 7,
            name: 'shahzod_the_best turniri',
            size: 8,
            status: 'in_progress',
            visibility: 'public',
            kind: 'friend',
            acceptedCount: 8,
            minRating: null,
            format: 'solo',
          ),
        ],
        loading: false,
        loadingMore: false,
        busy: false,
        meRating: 1284,
        onBack: () {},
        onRefresh: () {},
        onLoadMore: null,
        onSpectate: (_) {},
        onJoin: (_) {},
      ),
      const [],
    ),
    (
      'the size of a tournament',
      OrganizeTournamentScreen(
        friends: const [],
        busy: false,
        onBack: () {},
        onSubmit: (_, _, _) {},
        onSubmitTeams: (_, _) {},
      ),
      const ['Ommaviy'],
    ),
    (
      'a question',
      Builder(
        builder: (context) => TextButton(onPressed: () => confirmBlock(context, player), child: const Text('Bloklash')),
      ),
      const ['Bloklash'],
    ),
    (
      'a word to practise',
      PracticeWordCard(tone: WBTone.teal, word: 'understanding', ipa: '', meaning: 'tushunish', goal: null),
      const [],
    ),
    ('the volume', const SoundSettingsCard(), const []),
  ]) {
    testWidgets('$what keeps its words whole at 2× type', (tester) async {
      // As wide as the phone, and tall enough to have it all in view.
      const size = Size(360, 1600);
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(canvas(screen, size: size, textScale: 2));
      await tester.pump(const Duration(milliseconds: 400));
      for (final tap in taps) {
        await tester.tap(find.text(tap));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }
      expect(tester.takeException(), isNull);
      expect(_brokenWords(tester), isEmpty);
    });
  }

  testWidgets('blocked-users leaves room for the name at 2× type', (tester) async {
    final name = await atTwiceTheType(tester, 'blocked-users', 'shahzod_the_best');
    expect(name.size.width, greaterThan(80));
  });
}
