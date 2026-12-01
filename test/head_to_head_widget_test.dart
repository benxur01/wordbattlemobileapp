import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:word_battle/api/api_exception.dart';
import 'package:word_battle/api/models.dart';
import 'package:word_battle/audio/sound_effects.dart';
import 'package:word_battle/screens/friends_screen.dart';
import 'package:word_battle/theme.dart';
import 'package:word_battle/widgets/friend_head_to_head_sheet.dart';
import 'package:word_battle/widgets/player_actions.dart';
import 'package:word_battle/widgets/shimmer.dart';
import 'package:word_battle/widgets/tug_of_war_ratio_bar.dart';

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

const _aziza = UserDto(
  id: 7,
  nickname: 'aziza_m',
  displayName: 'Aziza',
  initial: 'A',
  city: 'Toshkent',
  rating: 1420,
  streakDays: 4,
);

final _azizaFriend = FriendDto(user: _aziza, online: true, inBattle: false);

HeadToHeadDto _sampleStats({
  int wins = 4,
  int losses = 1,
  int myStreak = 3,
  int opponentStreak = 0,
  int bestChain = 21,
  List<MatchSummaryDto>? recent,
}) {
  final now = DateTime.now();
  return HeadToHeadDto(
    opponent: _aziza,
    totalMatches: wins + losses,
    wins: wins,
    losses: losses,
    myStreak: myStreak,
    opponentStreak: opponentStreak,
    bestChain: bestChain,
    recentMatches: recent ??
        [
          MatchSummaryDto(
            id: 1,
            opponent: _aziza,
            botOpponent: false,
            won: true,
            rated: true,
            delta: 16,
            ratingAfter: 1340,
            chainLength: 21,
            endReason: 'words_limit',
            finishedAt: now.subtract(const Duration(hours: 2)),
          ),
          MatchSummaryDto(
            id: 2,
            opponent: _aziza,
            botOpponent: false,
            won: false,
            rated: true,
            delta: -15,
            ratingAfter: 1324,
            chainLength: 14,
            endReason: 'timeout',
            finishedAt: now.subtract(const Duration(days: 1)),
          ),
        ],
  );
}

Widget _wrap(Widget child, {Size size = const Size(390, 844), Key? appKey}) {
  return MaterialApp(
    key: appKey,
    theme: ThemeData(
      brightness: WBTheme.isLight ? Brightness.light : Brightness.dark,
      scaffoldBackgroundColor: WBColors.bg,
    ),
    home: Scaffold(
      backgroundColor: WBColors.bg,
      body: MediaQuery(
        data: MediaQueryData(size: size),
        child: child,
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

  group('TugOfWarRatioBar', () {
    testWidgets('shifts tug knot toward winner side and exposes semantic score summary', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _wrap(
            const Center(
              child: SizedBox(
                width: 340,
                child: TugOfWarRatioBar(
                  wins: 4,
                  losses: 1,
                  opponentLabel: 'aziza_m',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final leadingKnotX = tester.getCenter(find.byKey(const ValueKey('tug_of_war_knot'))).dx;

        expect(
          find.bySemanticsLabel(
            "O'zaro hisob: Siz 4, aziza_m 1. Siz +3 g'alaba oldindasiz",
          ),
          findsOneWidget,
        );

        await tester.pumpWidget(
          _wrap(
            const Center(
              child: SizedBox(
                width: 340,
                child: TugOfWarRatioBar(
                  wins: 1,
                  losses: 4,
                  opponentLabel: 'aziza_m',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final trailingKnotX = tester.getCenter(find.byKey(const ValueKey('tug_of_war_knot'))).dx;
        expect(leadingKnotX, greaterThan(trailingKnotX + 120));
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    });
  });

  group('FriendHeadToHeadSheet', () {
    testWidgets('shows shimmer skeleton while loading, then renders scoreline and duels', (tester) async {
      final completer = Completer<HeadToHeadDto>();

      await tester.pumpWidget(
        _wrap(
          FriendHeadToHeadSheet(
            friend: _azizaFriend,
            loadStats: () => completer.future,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.byType(ShimmerScope), findsOneWidget);

      completer.complete(_sampleStats());
      await tester.pumpAndSettle();

      expect(find.byType(ShimmerScope), findsNothing);
      expect(find.byType(TugOfWarRatioBar), findsOneWidget);
      expect(find.text('5 jang'), findsOneWidget);
      expect(find.text('21 zanjir'), findsOneWidget);
      expect(find.text('+3'), findsOneWidget);
      expect(find.text("OXIRGI O'ZARO JANGLAR"), findsOneWidget);
      expect(find.text("G'alaba · So'z chegarasi"), findsOneWidget);
      expect(find.text("Mag'lubiyat · Vaqt tugadi"), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('handles API errors with retry and empty state with first challenge CTA', (tester) async {
      var attempts = 0;
      var challenged = 0;
      var reported = 0;

      Future<HeadToHeadDto> loadFn() async {
        attempts++;
        if (attempts == 1) {
          throw ApiException('network', 'Tarmoq ulanmadi');
        }
        return _sampleStats(
          wins: 0,
          losses: 0,
          myStreak: 0,
          opponentStreak: 0,
          bestChain: 0,
          recent: const [],
        );
      }

      await tester.pumpWidget(
        _wrap(
          Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => FriendHeadToHeadSheet.show(
                  context,
                  friend: _azizaFriend,
                  loadStats: loadFn,
                  onChallenge: () => challenged++,
                  onPlayerActions: () => reported++,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Tarmoq ulanmadi'), findsOneWidget);
      expect(find.text('Qayta urinish'), findsOneWidget);

      await tester.tap(find.text('Qayta urinish'));
      await tester.pumpAndSettle();

      expect(attempts, 2);
      expect(find.text("Birinchi o'zaro duelga tayyormisiz?"), findsOneWidget);
      expect(find.text('Birinchi jangni boshlash'), findsOneWidget);

      await tester.tap(find.byType(PlayerReportButton));
      await tester.pumpAndSettle();
      expect(reported, 1);

      // Re-open sheet and verify challenge CTA scrolls into view, pops sheet, and invokes onChallenge.
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final ctaFinder = find.text('Birinchi jangni boshlash');
      await tester.ensureVisible(ctaFinder);
      await tester.pumpAndSettle();
      await tester.tap(ctaFinder);
      await tester.pumpAndSettle();
      expect(challenged, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('opens from FriendsScreen tap and lays out cleanly on 360x784 light & dark', (tester) async {
      addTearDown(() {
        WBTheme.followPlatform(Brightness.dark);
        tester.view.reset();
      });

      for (final brightness in [Brightness.dark, Brightness.light]) {
        WBTheme.followPlatform(brightness);
        tester.view.physicalSize = const Size(360, 784);
        tester.view.devicePixelRatio = 1.0;

        FriendDto? openedFor;
        await tester.pumpWidget(
          _wrap(
            Builder(
              builder: (context) => FriendsScreen(
                search: '',
                searchResults: const [],
                isRequestSent: (_) => false,
                requests: const [],
                friends: [_azizaFriend],
                onSearchChanged: (_) {},
                onSendRequest: (_) {},
                onAccept: (_) {},
                onDecline: (_) {},
                onChallenge: (_) {},
                onSpectate: (_) {},
                onTeamInvite: (_) {},
                onPlayerActions: (_) {},
                onHeadToHead: (friend) {
                  openedFor = friend;
                  FriendHeadToHeadSheet.show(
                    context,
                    friend: friend,
                    loadStats: () async => _sampleStats(),
                    onChallenge: () {},
                    onPlayerActions: () {},
                  );
                },
                onHome: () {},
                onBoard: () {},
                onProfile: () {},
                onOrganizeTournament: () {},
              ),
            ),
            size: const Size(360, 784),
            appKey: ValueKey(brightness),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('aziza_m'));
        await tester.pumpAndSettle();

        expect(openedFor?.user.id, _aziza.id);
        expect(find.byKey(const ValueKey('friend_head_to_head_sheet')), findsOneWidget);
        expect(find.byType(TugOfWarRatioBar), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.bySemanticsLabel('Yopish'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('friend_head_to_head_sheet')), findsNothing);
      }
    });
  });
}
