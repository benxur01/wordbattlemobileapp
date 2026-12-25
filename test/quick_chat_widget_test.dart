import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:word_battle/api/duel_models.dart';
import 'package:word_battle/api/models.dart';
import 'package:word_battle/audio/sound_effects.dart';
import 'package:word_battle/screens/duel_screen.dart';
import 'package:word_battle/screens/team_duel_screen.dart';
import 'package:word_battle/theme.dart';
import 'package:word_battle/widgets/quick_chat_bubbles.dart';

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

const _me = UserDto(
  id: 1,
  nickname: 'jasur_07',
  displayName: 'jasur_07',
  initial: 'J',
  city: 'Andijon',
  rating: 1284,
  streakDays: 7,
);

const _opponent = UserDto(
  id: 2,
  nickname: 'malika_x',
  displayName: 'malika_x',
  initial: 'M',
  city: 'Toshkent',
  rating: 1301,
  streakDays: 0,
);

const _partner = UserDto(
  id: 3,
  nickname: 'sherik_a',
  displayName: 'sherik_a',
  initial: 'S',
  city: 'Buxoro',
  rating: 1350,
  streakDays: 2,
);

const _oppTwo = UserDto(
  id: 4,
  nickname: 'raqib_ikki',
  displayName: 'raqib_ikki',
  initial: 'R',
  city: null,
  rating: 1410,
  streakDays: 0,
);

DuelView _sampleDuel() => const DuelView(
      duelId: 'duel-1',
      opponent: _opponent,
      rated: true,
      theme: null,
      chain: [
        ChainWord(word: 'battle', mine: false, spentMs: 1800),
        ChainWord(word: 'elephant', mine: true, spentMs: 2100),
      ],
      yourTurn: true,
      needLetter: 'T',
      substitutedFrom: null,
      substitutionReason: null,
      timeLeftMs: 12000,
      turnSeconds: 15,
      yourWords: 1,
      opponentWords: 1,
      opponentThinking: false,
    );

TeamDuelView _sampleTeamDuel() => const TeamDuelView(
      duelId: 'team-duel-1',
      partner: _partner,
      opponentOne: _opponent,
      opponentTwo: _oppTwo,
      rated: true,
      seedWord: 'battle',
      chain: [
        TeamChainWord(word: 'elephant', playerId: 2, mine: false, ally: false, spentMs: 1800),
        TeamChainWord(word: 'tomorrow', playerId: 1, mine: true, ally: false, spentMs: 2100),
      ],
      yourTurn: true,
      turnPlayerId: 1,
      needLetter: 'W',
      substitutedFrom: null,
      timeLeftMs: 12000,
      turnSeconds: 15,
      yourWords: 1,
      partnerWords: 0,
      opponentOneWords: 1,
      opponentTwoWords: 0,
    );

Widget _phoneCanvas(Widget screen, {double keyboardInset = 0, Key? appKey}) {
  const designWidth = 412.0;
  return MediaQuery(
    data: MediaQueryData(
      size: const Size(360, 784),
      padding: const EdgeInsets.only(top: 36),
      viewPadding: const EdgeInsets.only(top: 36),
      viewInsets: EdgeInsets.only(bottom: keyboardInset),
    ),
    child: MaterialApp(
      key: appKey,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: WBTheme.isLight ? Brightness.light : Brightness.dark,
        scaffoldBackgroundColor: WBColors.bg,
      ),
      home: Scaffold(
        resizeToAvoidBottomInset: false,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final scale = constraints.maxWidth / designWidth;
              final height = (constraints.maxHeight - keyboardInset) / scale;
              return FittedBox(
                fit: BoxFit.fitWidth,
                alignment: Alignment.topLeft,
                child: SizedBox(width: designWidth, height: height, child: screen),
              );
            },
          ),
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SoundEffects.instance.resetForTesting();
    SoundEffects.instance.testPlaybackHandler = (_, _) async {};
  });

  group('QuickChatBubbles widget', () {
    testWidgets('renders semantic labels, fires haptics/audio, and enforces cooldown', (tester) async {
      final semantics = tester.ensureSemantics();
      var now = DateTime(2026, 12, 2, 11, 0, 0);
      final sent = <String>[];
      var haptics = 0;
      var audio = 0;

      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: QuickChatBubbles(
                  clock: () => now,
                  onSend: sent.add,
                  onHapticFeedback: () => haptics++,
                  onAudioFeedback: () => audio++,
                ),
              ),
            ),
          ),
        );

        expect(find.bySemanticsLabel('Tezkor xabar yuborish: Omad!'), findsOneWidget);
        expect(find.text("Sherik, zo'r!"), findsNothing);

        await tester.tap(find.byKey(const ValueKey('quick_chat_good_luck')));
        await tester.pump();
        expect(sent, ['Omad!']);
        expect(haptics, 1);
        expect(audio, 1);

        // Rapid tap within cooldown is dropped cleanly.
        now = now.add(const Duration(milliseconds: 200));
        await tester.tap(find.byKey(const ValueKey('quick_chat_great_word')));
        await tester.pump();
        expect(sent, ['Omad!']);

        // Advance past cooldown and let timer complete.
        now = now.add(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 500));

        await tester.tap(find.byKey(const ValueKey('quick_chat_great_word')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(sent, ['Omad!', "Ajoyib so'z!"]);
        expect(haptics, 2);
        expect(audio, 2);
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('suppresses feedback hooks when disabled and includes team phrases when isTeam is true', (tester) async {
      var haptics = 0;
      var audio = 0;
      final sent = <String>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: QuickChatBubbles(
                isTeam: true,
                enableHaptics: false,
                enableAudio: false,
                onSend: sent.add,
                onHapticFeedback: () => haptics++,
                onAudioFeedback: () => audio++,
              ),
            ),
          ),
        ),
      );

      expect(find.text("Sherik, zo'r!"), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('quick_chat_team_partner')));
      await tester.pump(const Duration(milliseconds: 500));

      expect(sent, ["Sherik, zo'r!"]);
      expect(haptics, 0);
      expect(audio, 0);
    });
  });

  group('DuelScreen & TeamDuelScreen quick chat integration', () {
    testWidgets('1v1 DuelScreen opens chat drawer, sends quick message, and lays out on 360x784 light & dark', (tester) async {
      addTearDown(() {
        WBTheme.followPlatform(Brightness.dark);
        tester.view.reset();
      });

      for (final brightness in [Brightness.dark, Brightness.light]) {
        WBTheme.followPlatform(brightness);
        tester.view.physicalSize = const Size(1080, 2352);
        tester.view.devicePixelRatio = 3.0;

        final sent = <String>[];
        final scroll = ScrollController();
        addTearDown(scroll.dispose);

        await tester.pumpWidget(
          _phoneCanvas(
            DuelScreen(
              duel: _sampleDuel(),
              clock: const AlwaysStoppedAnimation(Duration(seconds: 12)),
              me: _me,
              error: '',
              scrollController: scroll,
              onSubmit: (_) {},
              chatLog: const [DuelChatMessage(text: 'Salom!', mine: false)],
              onSendChat: sent.add,
              onSendReaction: (_) {},
              reaction: null,
              powerUps: const DuelPowerUps(),
              onPowerUp: (_) {},
              onLeave: () {},
              onOpponentActions: (_) {},
            ),
            keyboardInset: 320,
            appKey: ValueKey('1v1_$brightness'),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        await tester.tap(find.bySemanticsLabel('Xabar'));
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byKey(const ValueKey('quick_chat_bubbles_bar')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('quick_chat_good_luck')));
        await tester.pump(const Duration(milliseconds: 500));

        expect(sent, ['Omad!']);
        expect(SoundEffects.instance.lastPlayedEffect, SoundEffect.tap);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('2v2 TeamDuelScreen opens chat drawer, sends team quick message, and lays out on 360x784 light & dark', (tester) async {
      addTearDown(() {
        WBTheme.followPlatform(Brightness.dark);
        tester.view.reset();
      });

      for (final brightness in [Brightness.dark, Brightness.light]) {
        WBTheme.followPlatform(brightness);
        tester.view.physicalSize = const Size(1080, 2352);
        tester.view.devicePixelRatio = 3.0;

        final sent = <String>[];
        final scroll = ScrollController();
        addTearDown(scroll.dispose);

        await tester.pumpWidget(
          _phoneCanvas(
            TeamDuelScreen(
              duel: _sampleTeamDuel(),
              clock: const AlwaysStoppedAnimation(Duration(seconds: 12)),
              me: _me,
              error: '',
              scrollController: scroll,
              onSubmit: (_) {},
              chatLog: const [TeamChatMessage(text: 'Boshladik', senderId: 3, sender: 'sherik_a')],
              onSendChat: sent.add,
              onSendReaction: (_) {},
              reaction: null,
              onLeave: () {},
              onPlayerActions: (_, _) {},
            ),
            keyboardInset: 320,
            appKey: ValueKey('2v2_$brightness'),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        await tester.tap(find.bySemanticsLabel('Xabar'));
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byKey(const ValueKey('quick_chat_bubbles_bar')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('quick_chat_team_partner')));
        await tester.pump(const Duration(milliseconds: 500));

        expect(sent, ["Sherik, zo'r!"]);
        expect(SoundEffects.instance.lastPlayedEffect, SoundEffect.tap);
        expect(tester.takeException(), isNull);
      }
    });
  });
}
