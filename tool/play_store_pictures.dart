import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';

import 'package:word_battle/api/duel_models.dart';
import 'package:word_battle/api/models.dart';
import 'package:word_battle/screens/board_screen.dart';
import 'package:word_battle/screens/duel_screen.dart';
import 'package:word_battle/screens/friends_screen.dart';
import 'package:word_battle/screens/lobby_screen.dart';
import 'package:word_battle/screens/profile_screen.dart';
import 'package:word_battle/screens/win_screen.dart';
import 'package:word_battle/theme.dart';
import 'package:word_battle/widgets/app_canvas.dart';
import 'package:word_battle/widgets/wb_tiles.dart';

import 'src/opaque_png.dart';

/// Draws the pictures of the Google Play listing into `docs/play/`, out of the
/// app's own screens and tiles. Run with:
///   flutter test --no-pub tool/play_store_pictures.dart
/// The icon beside them is drawn by `app_icon.dart`.
///
/// It lives here rather than in `test/` because it writes files that are
/// committed: a plain `flutter test` must not touch them.
///
/// Everybody in the pictures is made up, and no number in them says how many
/// people play.
const _out = 'docs/play';

/// What Play asks of a phone screenshot before it shows it large. The test
/// phone's own 1080×2460 is taller than that.
const _phone = Size(1080, 1920);
const _density = 2.5;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await _load('SpaceGrotesk', ['assets/fonts/SpaceGrotesk-VariableFont_wght.ttf']);
    await _load('JetBrainsMono', [
      for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) 'assets/fonts/JetBrainsMono-$weight.ttf',
    ]);
    final sdk = Platform.environment['FLUTTER_ROOT'] ?? '';
    await _load('MaterialIcons', ['$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    // The reactions are emoji and name no font, which leaves them to the one an
    // Android phone has for everything. Nothing else in the pictures is.
    await _load('Roboto', [
      Platform.environment['WB_EMOJI_FONT'] ?? '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf',
    ]);
    Directory(_out).createSync(recursive: true);
  });

  testWidgets('feature graphic', (tester) async {
    await _draw(tester, const _FeatureGraphic(), 'feature-graphic', const Size(1024, 500));
  });

  for (final MapEntry(key: name, value: screen) in _screens.entries) {
    testWidgets(name, (tester) async {
      await _draw(tester, _onThePhone(screen, canvas: _canvas[name] ?? 732), name, _phone, density: _density);
    });
  }
}

Future<void> _load(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final file in files) {
    // Without its font a picture comes out full of empty boxes.
    expect(File(file).existsSync(), isTrue, reason: '$file is missing');
    loader.addFont(File(file).readAsBytes().then((b) => ByteData.view(Uint8List.fromList(b).buffer)));
  }
  await loader.load();
}

Future<void> _draw(
  WidgetTester tester,
  Widget picture,
  String name,
  Size size, {
  double density = 1,
}) async {
  WBTheme.followPlatform(Brightness.dark);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = density;
  addTearDown(tester.view.reset);

  final key = GlobalKey();
  await tester.pumpWidget(RepaintBoundary(key: key, child: picture));
  // Bars fill, numbers count up and confetti falls: long enough for the first
  // two to be done, and for the last not to be.
  for (var i = 0; i < 18; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(tester.takeException(), isNull);

  // toImage needs the real event loop, not fake_async.
  await tester.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: density);
    expect((image.width, image.height), (size.width.round(), size.height.round()));
    final pixels = (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.buffer.asUint8List();
    final png = opaquePng(pixels, image.width, image.height);
    File('$_out/$name.png').writeAsBytesSync(png);
    image.dispose();
  });
}

// ---- the banner ----

/// The name set in the app's own letter tiles, with room to spare on every
/// side: Play trims the edges on some screens.
class _FeatureGraphic extends StatelessWidget {
  const _FeatureGraphic();

  static const _turns = [-.06, .04, -.03, .06, -.05, .03];

  static Widget _word(String word, List<WBTone> tones) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, letter) in word.split('').indexed)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Transform.translate(
                offset: Offset(0, i.isEven ? -4 : 4),
                child: Transform.rotate(
                  angle: _turns[i],
                  child: LetterTile(letter: letter, tone: tones[i], size: 118),
                ),
              ),
            ),
        ],
      );

  @override
  Widget build(BuildContext context) => _Plain(
        child: Stack(
          alignment: Alignment.center,
          children: [
            for (final (letter, tone, x, y, size, turn) in [
              ('A', WBTone.teal, 60.0, 80.0, 92.0, -.3),
              ('Z', WBTone.purple, 190.0, 118.0, 64.0, .25),
              ('E', WBTone.orange, 66.0, 400.0, 84.0, .22),
              ('K', WBTone.rose, 965.0, 92.0, 88.0, .28),
              ('G', WBTone.blue, 838.0, 116.0, 62.0, -.22),
              ('Y', WBTone.yellow, 958.0, 412.0, 90.0, -.26),
            ])
              Positioned(
                left: x - size / 2,
                top: y - size / 2,
                child: Opacity(
                  opacity: .38,
                  child: Transform.rotate(
                    angle: turn,
                    child: LetterTile(letter: letter, tone: tone, size: size),
                  ),
                ),
              ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _word('WORD', [WBTone.green, WBTone.yellow, WBTone.rose, WBTone.blue]),
                const SizedBox(height: 16),
                _word('BATTLE', [
                  WBTone.purple,
                  WBTone.orange,
                  WBTone.green,
                  WBTone.teal,
                  WBTone.yellow,
                  WBTone.rose,
                ]),
                const SizedBox(height: 30),
                Text("Ingliz so'zlari jangi", style: WBText.grotesk(size: 46, weight: FontWeight.w700)),
              ],
            ),
          ],
        ),
      );
}

class _Plain extends StatelessWidget {
  const _Plain({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.ltr,
        child: ColoredBox(color: WBColors.bg, child: child),
      );
}

// ---- the screens ----

/// [screen] in the app's own frame. No status bar is drawn, only a little of
/// the room one would take.
///
/// [canvas] is how tall that frame is in the app's own units, of which it has
/// 412 across. 732 fill the picture to its sides; more show more of a long
/// screen, a little smaller and with a margin, so that the bar at the bottom
/// does not lie over half a line of it.
Widget _onThePhone(Widget screen, {double canvas = 732}) {
  final height = _phone.height / _density;
  final width = math.min(_phone.width / _density, height * 412 / canvas);
  return ColoredBox(
    color: WBColors.bg,
    child: Center(child: SizedBox(width: width, child: _frame(screen, Size(width, height)))),
  );
}

Widget _frame(Widget screen, Size size) => MediaQuery(
      data: MediaQueryData(
        size: size,
        devicePixelRatio: _density,
        padding: const EdgeInsets.only(top: 12),
        viewPadding: const EdgeInsets.only(top: 12),
      ),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(brightness: Brightness.dark, scaffoldBackgroundColor: WBColors.bg),
        home: Scaffold(resizeToAvoidBottomInset: false, body: AppCanvas(child: screen)),
      ),
    );

UserDto _player(int id, String nickname, int rating, {int streak = 0}) => UserDto(
      id: id,
      nickname: nickname,
      displayName: nickname,
      initial: nickname.substring(0, 1).toUpperCase(),
      // The app has nowhere to enter one.
      city: null,
      rating: rating,
      streakDays: streak,
    );

final _me = _player(4, 'zukko_soz', 1284, streak: 6);
final _rival = _player(6, 'tezkor_harf', 1301);

void _nothing() {}

const _canvas = {'screenshot-1-lobby': 850.0, 'screenshot-6-profile': 806.0};

final _screens = <String, Widget>{
  'screenshot-1-lobby': LobbyScreen(
    user: _me,
    onlineCount: 24,
    friendRequestCount: 1,
    friendsOnlineCount: 3,
    incoming: null,
    onStartMatch: _nothing,
    onBotBattle: _nothing,
    onFriends: _nothing,
    onPractice: _nothing,
    onIncoming: _nothing,
    onBoard: _nothing,
    onProfile: _nothing,
  ),
  'screenshot-2-duel': DuelScreen(
    duel: DuelView(
      duelId: 'duel-1',
      opponent: _rival,
      rated: true,
      theme: null,
      chain: const [
        ChainWord(word: 'battle', mine: false, spentMs: 0),
        ChainWord(word: 'elephant', mine: true, spentMs: 2400),
        ChainWord(word: 'tiger', mine: false, spentMs: 3100),
        ChainWord(word: 'rainbow', mine: true, spentMs: 1900),
        ChainWord(word: 'winter', mine: false, spentMs: 2700),
      ],
      yourTurn: true,
      needLetter: 'R',
      substitutedFrom: null,
      substitutionReason: null,
      timeLeftMs: 12000,
      turnSeconds: 15,
      yourWords: 2,
      opponentWords: 2,
      opponentThinking: false,
    ),
    clock: const AlwaysStoppedAnimation(Duration(seconds: 12)),
    me: _me,
    error: '',
    scrollController: ScrollController(),
    onSubmit: (_) {},
    chatLog: const [],
    onSendChat: (_) {},
    onSendReaction: (_) {},
    reaction: null,
    powerUps: const DuelPowerUps(),
    onPowerUp: (_) {},
    onLeave: _nothing,
    onOpponentActions: (_) {},
  ),
  'screenshot-3-win': const WinScreen(
    result: FinishedDuel(
      duelId: 'duel-1',
      won: true,
      reason: 'words_limit',
      rated: true,
      delta: 24,
      ratingBefore: 1284,
      ratingAfter: 1308,
      chainLength: 17,
      yourWords: 9,
      averageMs: 2400,
      newWords: 3,
      streakDays: 7,
      stuckLetter: null,
      hints: [],
      opponentId: 6,
      opponentIsBot: false,
    ),
    onRematch: _nothing,
    onHome: _nothing,
  ),
  'screenshot-4-leaderboard': BoardScreen(
    board: LeaderboardDto(
      rows: [
        for (final (i, user) in [
          _player(1, 'bilimdon_x', 1642),
          _player(3, 'chaqmoq.7', 1587),
          _player(2, 'soz_ustasi', 1533),
          _player(5, 'kitobxon_a', 1476),
          _player(8, 'zanjirchi', 1420),
        ].indexed)
          LeaderboardRow(rank: i + 1, user: user, self: false),
      ],
      me: LeaderboardRow(rank: 12, user: _me, self: true),
    ),
    tabGlobal: true,
    onGlobalTab: _nothing,
    onClassTab: _nothing,
    onHome: _nothing,
    onFriends: _nothing,
    onProfile: _nothing,
    friendRequestCount: 1,
  ),
  'screenshot-5-friends': FriendsScreen(
    search: '',
    searchResults: const [],
    isRequestSent: (_) => false,
    requests: [FriendRequestDto(id: 1, user: _player(8, 'zanjirchi', 1420), mutualFriends: 2)],
    friends: [
      FriendDto(user: _player(3, 'chaqmoq.7', 1587), online: true, inBattle: false),
      FriendDto(user: _player(2, 'soz_ustasi', 1533), online: true, inBattle: true),
      FriendDto(user: _player(7, 'lugatchi', 1198), online: true, inBattle: false),
    ],
    onSearchChanged: (_) {},
    onSendRequest: (_) {},
    onAccept: (_) {},
    onDecline: (_) {},
    onChallenge: (_) {},
    onSpectate: (_) {},
    onTeamInvite: (_) {},
    onPlayerActions: (_) {},
    onHome: _nothing,
    onBoard: _nothing,
    onProfile: _nothing,
    onOrganizeTournament: _nothing,
  ),
  'screenshot-6-profile': ProfileScreen(
    profile: ProfileDto(
      user: _me,
      globalRank: 12,
      battles: 86,
      wins: 52,
      winPercent: 60,
      longestChain: 17,
      wordsLearned: 214,
      streakDays: 6,
      weeklyDelta: 42,
      ratingHistory: [
        for (final (i, rating) in [1108, 1131, 1119, 1156, 1190, 1174, 1212, 1242, 1229, 1284].indexed)
          RatingPoint(DateTime(2026, 11, 2 + i * 3), rating),
      ],
      badges: const [
        BadgeDto(code: 'first_battle', label: 'Ilk jang', unlocked: true, progress: 1, target: 1),
        BadgeDto(code: 'streak_7', label: '7 kun', unlocked: false, progress: 6, target: 7),
        BadgeDto(code: 'wins_50', label: "50 g'alaba", unlocked: true, progress: 50, target: 50),
        BadgeDto(code: 'chain_20', label: '20 zanjir', unlocked: false, progress: 17, target: 20),
        BadgeDto(code: 'rating_1500', label: '1500', unlocked: false, progress: 1284, target: 1500),
        BadgeDto(code: 'streak_30', label: '30 kun', unlocked: false, progress: 6, target: 30),
        BadgeDto(code: 'friend_top', label: "Do'st №1", unlocked: false, progress: 0, target: 1),
        BadgeDto(code: 'words_1000', label: "1000 so'z", unlocked: false, progress: 214, target: 1000),
      ],
    ),
    onHome: _nothing,
    onFriends: _nothing,
    onBoard: _nothing,
    friendRequestCount: 1,
    onHistory: _nothing,
    onBlockedUsers: _nothing,
    onPrivacyPolicy: _nothing,
    onTerms: _nothing,
    onLogout: _nothing,
    onDeleteAccount: _nothing,
  ),
};
