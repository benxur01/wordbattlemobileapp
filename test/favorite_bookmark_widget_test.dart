import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:word_battle/api/models.dart';
import 'package:word_battle/audio/sound_effects.dart';
import 'package:word_battle/screens/practice_screen.dart';
import 'package:word_battle/screens/profile_screen.dart';
import 'package:word_battle/theme.dart';
import 'package:word_battle/widgets/favorite_bookmark_button.dart';
import 'package:word_battle/widgets/favorite_words_sheet.dart';

ProfileDto _sampleProfile() => ProfileDto(
      user: const UserDto(
        id: 1,
        nickname: 'kamola',
        displayName: 'Kamola',
        initial: 'K',
        city: 'Samarqand',
        rating: 1350,
        streakDays: 5,
      ),
      globalRank: 18,
      battles: 24,
      wins: 16,
      winPercent: 67,
      longestChain: 19,
      wordsLearned: 88,
      streakDays: 5,
      weeklyDelta: 24,
      ratingHistory: const [],
      badges: const [],
    );

Widget _wrapPractice({PracticeWordDto? word, double bottomInset = 0}) {
  return MaterialApp(
    theme: ThemeData(
      brightness: WBTheme.isLight ? Brightness.light : Brightness.dark,
      scaffoldBackgroundColor: WBColors.bg,
    ),
    home: Scaffold(
      backgroundColor: WBColors.bg,
      body: MediaQuery(
        data: MediaQueryData(
          size: const Size(360, 784),
          viewInsets: EdgeInsets.only(bottom: bottomInset),
        ),
        child: PracticeScreen(
          word: word ??
              const PracticeWordDto(
                word: 'harbour',
                ipa: '/ˈhɑːbə/',
                meaning: 'bandargoh — kemalar maskani',
              ),
          hints: const ['river', 'rocket'],
          onHint: () {},
          onBack: () {},
        ),
      ),
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SoundEffects.instance.resetForTesting();
  });

  group('FavoriteBookmarkButton & FavoriteWordsSheet', () {
    testWidgets('animates elastic bounce and toggles semantics label on bookmark', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        var fav = false;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => Center(
                  child: FavoriteBookmarkButton(
                    isFavorite: fav,
                    wordLabel: 'harbour',
                    onTap: () => setState(() => fav = !fav),
                  ),
                ),
              ),
            ),
          ),
        );

        expect(
          find.bySemanticsLabel("harbour so'zini sevimlilarga saqlash"),
          findsOneWidget,
        );

        await tester.tap(find.byType(FavoriteBookmarkButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));
        await tester.pumpAndSettle();

        expect(
          find.bySemanticsLabel("harbour so'zini sevimlilardan olish"),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('bookmarks PracticeScreen word, opens FavoriteWordsSheet, filters, and removes', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_wrapPractice());
      await tester.pump();

      expect(find.text('0 ta'), findsOneWidget);

      await tester.tap(find.byType(FavoriteBookmarkButton));
      await tester.pumpAndSettle();

      expect(find.text('1 ta'), findsOneWidget);

      // Bookmark inside X · Q drill card too.
      await tester.tap(find.text('X · Q'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FavoriteBookmarkButton));
      await tester.pumpAndSettle();

      expect(find.text('2 ta'), findsOneWidget);

      // Open the personal dictionary sheet.
      await tester.ensureVisible(find.text("Sevimli so'zlar"));
      await tester.tap(find.text("Sevimli so'zlar"));
      await tester.pumpAndSettle();

      expect(find.byType(FavoriteWordsSheet), findsOneWidget);
      expect(find.text('2 ta saqlangan so\'z'), findsOneWidget);

      // Filter inside sheet to harbour and remove it.
      await tester.enterText(find.descendant(of: find.byType(FavoriteWordsSheet), matching: find.byType(TextField)), 'harb');
      await tester.pumpAndSettle();
      expect(find.text('bandargoh — kemalar maskani'), findsOneWidget);

      await tester.tap(
        find.descendant(of: find.byType(FavoriteWordsSheet), matching: find.byType(FavoriteBookmarkButton)),
      );
      await tester.pumpAndSettle();

      expect(find.text('1 ta saqlangan so\'z'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders favorites row on ProfileScreen and lays out sheet on 360x784 light mode', (tester) async {
      WBTheme.followPlatform(Brightness.light);
      addTearDown(() => WBTheme.followPlatform(Brightness.dark));

      tester.view.physicalSize = const Size(360, 784);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var opened = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: Brightness.light, scaffoldBackgroundColor: WBColors.bg),
          home: Scaffold(
            backgroundColor: WBColors.bg,
            body: ProfileScreen(
              profile: _sampleProfile(),
              onHome: () {},
              onFriends: () {},
              onBoard: () {},
              friendRequestCount: 0,
              onHistory: () {},
              favoritesCount: 4,
              onFavorites: () => opened = true,
              onBlockedUsers: () {},
              onPrivacyPolicy: () {},
              onTerms: () {},
              onLogout: () {},
              onDeleteAccount: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.ensureVisible(find.text("Sevimli so'zlar"));
      expect(find.text("4 ta saqlangan so'z"), findsOneWidget);
      await tester.tap(find.text("Sevimli so'zlar"));
      await tester.pump();

      expect(opened, isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
