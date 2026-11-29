import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:word_battle/api/models.dart';
import 'package:word_battle/audio/sound_effects.dart';
import 'package:word_battle/screens/friends_screen.dart';
import 'package:word_battle/theme.dart';
import 'package:word_battle/widgets/friend_search_bar.dart';
import 'package:word_battle/widgets/friend_search_empty_state.dart';
import 'package:word_battle/widgets/spinner_ring.dart';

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

Widget _wrapBox(Widget child, {Size size = const Size(390, 844), double bottomInset = 0}) {
  return MaterialApp(
    theme: ThemeData(
      brightness: WBTheme.isLight ? Brightness.light : Brightness.dark,
      scaffoldBackgroundColor: WBColors.bg,
    ),
    home: Scaffold(
      backgroundColor: WBColors.bg,
      body: MediaQuery(
        data: MediaQueryData(
          size: size,
          viewInsets: EdgeInsets.only(bottom: bottomInset),
        ),
        child: child,
      ),
    ),
  );
}

FriendsScreen _buildFriendsScreen({
  required String search,
  List<UserDto> searchResults = const [],
  bool searchLoading = false,
  String? searchError,
  required ValueChanged<String> onSearchChanged,
  VoidCallback? onClearSearch,
  FocusNode? searchFocusNode,
}) {
  return FriendsScreen(
    search: search,
    searchResults: searchResults,
    searchLoading: searchLoading,
    searchError: searchError,
    isRequestSent: (_) => false,
    requests: const [],
    friends: const [
      FriendDto(
        user: UserDto(
          id: 7,
          nickname: 'aziza_m',
          displayName: 'Aziza',
          initial: 'A',
          city: 'Toshkent',
          rating: 1291,
          streakDays: 3,
        ),
        online: true,
        inBattle: false,
      ),
    ],
    onSearchChanged: onSearchChanged,
    onClearSearch: onClearSearch,
    searchFocusNode: searchFocusNode,
    onSendRequest: (_) {},
    onAccept: (_) {},
    onDecline: (_) {},
    onChallenge: (_) {},
    onSpectate: (_) {},
    onTeamInvite: (_) {},
    onPlayerActions: (_) {},
    onHome: () {},
    onBoard: () {},
    onProfile: () {},
    onOrganizeTournament: () {},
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

  group('FriendSearchBar active state and instant clear', () {
    testWidgets('expands height on focus and manages clear button semantics cleanly', (tester) async {
      final semantics = tester.ensureSemantics();
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);

      try {
        var query = '';
        await tester.pumpWidget(
          _wrapBox(
            StatefulBuilder(
              builder: (context, setState) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: FriendSearchBar(
                    value: query,
                    focusNode: focusNode,
                    onChanged: (v) => setState(() => query = v),
                    onClear: () => setState(() => query = ''),
                  ),
                ),
              ),
            ),
          ),
        );

        final containerFinder = find.byKey(const ValueKey('friend_search_container'));
        expect(tester.getSize(containerFinder).height, closeTo(48.0, 0.5));
        expect(find.byKey(const ValueKey('friend_search_clear_button')), findsNothing);
        expect(find.bySemanticsLabel('Qidiruvni tozalash'), findsNothing);

        // Focus expands the search bar to its active height (52dp).
        focusNode.requestFocus();
        await tester.pumpAndSettle();
        expect(focusNode.hasFocus, isTrue);
        expect(tester.getSize(containerFinder).height, closeTo(52.0, 0.5));

        // Typing reveals the clear button and its accessibility label.
        await tester.enterText(find.byType(TextField), 'diyor');
        await tester.pumpAndSettle();
        expect(query, 'diyor');
        expect(find.byKey(const ValueKey('friend_search_clear_button')), findsOneWidget);
        expect(find.bySemanticsLabel('Qidiruvni tozalash'), findsOneWidget);

        // Tapping clear resets query immediately, plays tap SFX, and retains focus.
        await tester.tap(find.byKey(const ValueKey('friend_search_clear_button')));
        await tester.pumpAndSettle();
        expect(query, '');
        expect(focusNode.hasFocus, isTrue);
        expect(SoundEffects.instance.lastPlayedEffect, SoundEffect.tap);
        expect(find.byKey(const ValueKey('friend_search_clear_button')), findsNothing);
        expect(find.bySemanticsLabel('Qidiruvni tozalash'), findsNothing);
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('clear button remains interactive for whitespace and while loading', (tester) async {
      var cleared = false;
      await tester.pumpWidget(
        _wrapBox(
          Padding(
            padding: const EdgeInsets.all(16),
            child: FriendSearchBar(
              value: '   ',
              loading: true,
              onChanged: (_) {},
              onClear: () => cleared = true,
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 220));
      // SpinnerRing swaps in while loading with non-empty raw input.
      expect(find.byType(SpinnerRing), findsOneWidget);
      expect(find.byKey(const ValueKey('friend_search_clear_button')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('friend_search_clear_button')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(cleared, isTrue);
    });
  });

  group('FriendSearchEmptyState and FriendsScreen integration', () {
    testWidgets('renders lively empty state with formatted query and clears on CTA tap', (tester) async {
      var query = '@unknown_player';
      var clearCalls = 0;

      await tester.pumpWidget(
        _wrapBox(
          StatefulBuilder(
            builder: (context, setState) => _buildFriendsScreen(
              search: query,
              searchResults: const [],
              onSearchChanged: (v) => setState(() => query = v),
              onClearSearch: () => setState(() {
                clearCalls++;
                query = '';
              }),
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(FriendSearchEmptyState), findsOneWidget);
      expect(find.text('Hech kim topilmadi'), findsOneWidget);
      expect(
        find.text("«unknown_player» bo'yicha o'yinchi topilmadi. Boshqa taxallus bilan urinib ko'ring."),
        findsOneWidget,
      );

      await tester.ensureVisible(find.byKey(const ValueKey('friend_search_empty_clear_button')));
      await tester.tap(find.byKey(const ValueKey('friend_search_empty_clear_button')));
      await tester.pumpAndSettle();

      expect(clearCalls, 1);
      expect(query, '');
      expect(find.byType(FriendSearchEmptyState), findsNothing);
      expect(SoundEffects.instance.lastPlayedEffect, SoundEffect.tap);
      expect(tester.takeException(), isNull);
    });

    testWidgets('lays out active search and empty state cleanly on 360x784 light & dark with keyboard', (tester) async {
      addTearDown(() {
        WBTheme.followPlatform(Brightness.dark);
        tester.view.reset();
      });

      for (final brightness in [Brightness.dark, Brightness.light]) {
        WBTheme.followPlatform(brightness);
        tester.view.physicalSize = const Size(360, 784);
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          _wrapBox(
            _buildFriendsScreen(
              search: 'very_long_nickname_exceeding_width',
              searchResults: const [],
              onSearchChanged: (_) {},
            ),
            size: const Size(360, 784),
            bottomInset: 320,
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byType(FriendSearchBar), findsOneWidget);
        expect(find.byType(FriendSearchEmptyState), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  });
}
