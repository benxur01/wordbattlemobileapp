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
import 'package:word_battle/screens/friends_screen.dart';
import 'package:word_battle/screens/lobby_screen.dart';
import 'package:word_battle/screens/profile_screen.dart';
import 'package:word_battle/theme.dart';
import 'package:word_battle/widgets/app_canvas.dart';
import 'package:word_battle/widgets/bottom_nav.dart';
import 'package:word_battle/widgets/nav_icons.dart';
import 'package:word_battle/widgets/primary_button.dart' show Pressable;
import 'package:word_battle/widgets/profile_skeleton.dart';
import 'package:word_battle/widgets/tab_scaffold.dart';
import 'package:word_battle/widgets/wb_card.dart';
import 'package:word_battle/widgets/wb_empty_state.dart';

import 'app_driver.dart' show AppDriver;

const _phone = Size(360, 780);
const _labels = ['Bosh', "Do'stlar", 'Reyting', 'Profil'];

UserDto _user(int id, String nickname, {int rating = 1284, String? city}) => UserDto(
      id: id,
      nickname: nickname,
      displayName: nickname,
      initial: nickname.substring(0, 1).toUpperCase(),
      city: city,
      rating: rating,
      streakDays: id == 1 ? 7 : 0,
    );

final _me = _user(1, 'jasur_07', city: 'Andijon');

LeaderboardDto _board(int rows, {bool own = true}) => LeaderboardDto(
      rows: [
        for (var i = 1; i <= rows; i++)
          LeaderboardRow(
            rank: i,
            user: _user(100 + i, 'oyinchi_$i', rating: 1900 - i * 7, city: 'Toshkent'),
            self: false,
          ),
      ],
      me: own ? LeaderboardRow(rank: 247, user: _me, self: true) : null,
    );

final _profile = ProfileDto(
  user: _me,
  globalRank: 247,
  battles: 128,
  wins: 91,
  winPercent: 71,
  longestChain: 24,
  wordsLearned: 412,
  streakDays: 7,
  weeklyDelta: 42,
  ratingHistory: [for (var i = 0; i < 10; i++) RatingPoint(DateTime(2026, 7, 1 + i * 3), 1200 + i * 9)],
  badges: const [
    BadgeDto(code: 'first_battle', label: 'Ilk jang', unlocked: true, progress: 1, target: 1),
    BadgeDto(code: 'streak_7', label: '7 kun', unlocked: true, progress: 7, target: 7),
    BadgeDto(code: 'wins_50', label: "50 g'alaba", unlocked: true, progress: 50, target: 50),
    BadgeDto(code: 'chain_20', label: '20 zanjir', unlocked: true, progress: 24, target: 20),
  ],
);

/// The four screens, each telling [onTab] which tab was tapped. The one the
/// player is on says nothing.
Map<String, Widget> _screens({void Function(String)? onTab, WBTab? previous}) {
  VoidCallback to(String label) => () => onTab?.call(label);
  return {
    'lobby': LobbyScreen(
      user: _me,
      onlineCount: 1248,
      friendRequestCount: 2,
      friendsOnlineCount: 2,
      incoming: PendingInvite(inviteId: 'inv-1', user: _user(6, 'otabek_z'), secondsLeft: 12),
      teamPartner: _user(7, 'sherik_a'),
      previousTab: previous,
      onStartMatch: () {},
      onBotBattle: () {},
      onPractice: () {},
      onIncoming: () {},
      onFriends: to("Do'stlar"),
      onBoard: to('Reyting'),
      onProfile: to('Profil'),
    ),
    'friends': FriendsScreen(
      search: '',
      searchResults: const [],
      isRequestSent: (_) => false,
      requests: [
        FriendRequestDto(id: 1, user: _user(9, 'nodira_w', rating: 1703), mutualFriends: 2),
        FriendRequestDto(id: 2, user: _user(10, 'sardor.eng', rating: 1740), mutualFriends: 3),
      ],
      friends: [
        for (var i = 0; i < 12; i++)
          FriendDto(user: _user(20 + i, 'dost_$i', rating: 1100 + i * 13), online: i < 6, inBattle: i == 2),
      ],
      previousTab: previous,
      onSearchChanged: (_) {},
      onSendRequest: (_) {},
      onAccept: (_) {},
      onDecline: (_) {},
      onChallenge: (_) {},
      onSpectate: (_) {},
      onTeamInvite: (_) {},
      onPlayerActions: (_) {},
      onOrganizeTournament: () {},
      onHome: to('Bosh'),
      onBoard: to('Reyting'),
      onProfile: to('Profil'),
    ),
    'board': _boardScreen(_board(30), onTab: onTab, previous: previous),
    'profile': _profileScreen(_profile, onTab: onTab, previous: previous),
  };
}

BoardScreen _boardScreen(LeaderboardDto? board, {void Function(String)? onTab, WBTab? previous}) => BoardScreen(
      board: board,
      tabGlobal: true,
      friendRequestCount: 2,
      previousTab: previous,
      onGlobalTab: () {},
      onClassTab: () {},
      onHome: () => onTab?.call('Bosh'),
      onFriends: () => onTab?.call("Do'stlar"),
      onProfile: () => onTab?.call('Profil'),
    );

ProfileScreen _profileScreen(ProfileDto? profile, {void Function(String)? onTab, WBTab? previous}) => ProfileScreen(
      profile: profile,
      friendRequestCount: 2,
      previousTab: previous,
      onHome: () => onTab?.call('Bosh'),
      onFriends: () => onTab?.call("Do'stlar"),
      onBoard: () => onTab?.call('Reyting'),
      onHistory: () {},
      onBlockedUsers: () {},
      onPrivacyPolicy: () {},
      onTerms: () {},
      onLogout: () {},
      onDeleteAccount: () {},
    );

final _shot = GlobalKey();

/// Puts [screen] on a phone the way the app does. Called again with another
/// screen it is what a tab switch or an answer from the server does.
Future<void> _show(
  WidgetTester tester,
  Widget screen, {
  Size size = _phone,
  bool still = false,
  double textScale = 1,
  double keyboard = 0,
}) async {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = size * 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: WBTheme.isLight ? Brightness.light : Brightness.dark,
        scaffoldBackgroundColor: WBColors.bg,
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          padding: const EdgeInsets.only(top: 30),
          viewInsets: EdgeInsets.only(bottom: keyboard),
          disableAnimations: still,
          textScaler: TextScaler.linear(textScale),
        ),
        child: RepaintBoundary(key: _shot, child: child),
      ),
      home: Scaffold(resizeToAvoidBottomInset: false, body: AppCanvas(child: screen)),
    ),
  );
  await tester.pump();
}

/// Past the end of every animation of the bar. Not `pumpAndSettle`: the lobby
/// and the skeletons never settle.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

final _bar = find.byType(BottomNav);

Finder _inBar(Finder what) => find.descendant(of: _bar, matching: what);

Finder _part(String type) => _inBar(find.byWidgetPredicate((w) => '${w.runtimeType}' == type));

/// The pill, on the screen.
Rect _pill(WidgetTester tester) => tester.getRect(_part('_BarSurface'));

/// The list of the screen: the first vertical one, the search field being
/// another.
ScrollPosition _list(WidgetTester tester) => tester
    .stateList<ScrollableState>(find.byType(Scrollable))
    .firstWhere((s) => s.axisDirection == AxisDirection.down)
    .position;

/// A finger on the page, moving by [dy] of the canvas in small steps.
Future<void> _drag(WidgetTester tester, double dy, {double from = 480}) async {
  final finger = await tester.startGesture(Offset(180, from));
  // The first of it only tells the drag from a tap.
  await finger.moveBy(Offset(0, dy.sign * 20));
  for (var moved = 0.0; moved < dy.abs(); moved += 5) {
    await finger.moveBy(Offset(0, dy.sign * 5));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await tester.pump(const Duration(milliseconds: 200));
  await finger.up();
  await _settle(tester);
}

Future<void> _shrink(WidgetTester tester) async {
  await _drag(tester, -140);
  expect(_isSmall(tester), isTrue, reason: 'the bar is small to begin with');
}

double _scale(WidgetTester tester) => tester.getSize(find.byType(AppCanvas)).width / 412;

bool _isSmall(WidgetTester tester) {
  final height = tester.getSize(_part('_BarSurface')).height;
  if (height == BottomNav.smallHeight) return true;
  expect(height, BottomNav.fullHeight, reason: 'the bar has come to rest in one of its two sizes');
  return false;
}

double _labelOpacity(WidgetTester tester, String label) => tester
    .widget<FadeTransition>(find.ancestor(of: _inBar(find.text(label)), matching: find.byType(FadeTransition)).first)
    .opacity
    .value;

Future<void> _save(WidgetTester tester, String name) => tester.runAsync(() async {
      final boundary = _shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('build/screens/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      image.dispose();
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    Future<void> load(String family, List<String> files) async {
      final loader = FontLoader(family);
      for (final file in files) {
        loader.addFont(File(file).readAsBytes().then((b) => ByteData.view(Uint8List.fromList(b).buffer)));
      }
      await loader.load();
    }

    await load('SpaceGrotesk', ['assets/fonts/SpaceGrotesk-VariableFont_wght.ttf']);
    await load('JetBrainsMono', [
      for (final f in ['Regular', 'Medium', 'SemiBold', 'Bold']) 'assets/fonts/JetBrainsMono-$f.ttf',
    ]);
    final icons = File(
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (icons.existsSync()) await load('MaterialIcons', [icons.path]);
    Directory('build/screens').createSync(recursive: true);
  });

  for (final name in _screens().keys) {
    group('on the $name screen the bar', () {
      testWidgets('floats, large, clear of every edge', (tester) async {
        await _show(tester, _screens()[name]!);
        final scale = _scale(tester);
        final pill = _pill(tester);
        expect(_isSmall(tester), isFalse);
        expect(pill.left, closeTo(BottomNav.sideMargin * scale, .1));
        expect(pill.right, closeTo(_phone.width - BottomNav.sideMargin * scale, .1));
        expect(pill.bottom, closeTo(_phone.height - BottomNav.bottomMargin * scale, .1));
        // The page goes on under it, to the bottom of the screen.
        final page = tester.getRect(
          find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first,
        );
        expect(page.bottom, closeTo(_phone.height, .1));
      });

      testWidgets('shrinks on the way down and grows on the way up', (tester) async {
        await _show(tester, _screens()[name]!);
        final large = _pill(tester);

        await _shrink(tester);
        final small = _pill(tester);
        expect(small.width, lessThan(large.width));
        expect(small.center.dx, closeTo(large.center.dx, .1));
        expect(small.bottom, closeTo(large.bottom, .1));
        for (final label in _labels) {
          expect(_labelOpacity(tester, label), 0);
        }
        expect(_inBar(find.byType(NavIcon)), findsNWidgets(4));
        expect(_inBar(find.text('2')), findsOneWidget, reason: 'the friend requests');
        // Each icon in the middle of the bar, now that there is nothing under it.
        for (final icon in _inBar(find.byType(NavIcon)).evaluate()) {
          final box = icon.renderObject! as RenderBox;
          expect(box.localToGlobal(box.size.center(Offset.zero)).dy, closeTo(small.center.dy, .1));
        }

        await _drag(tester, 50, from: 300);
        expect(_list(tester).pixels, greaterThan(NavBarSize.topZone), reason: 'not at the top yet');
        expect(_pill(tester), large);
        for (final label in _labels) {
          expect(_labelOpacity(tester, label), 1);
        }
      });

      testWidgets('has four tabs to tap in either size, 48dp high at least', (tester) async {
        final tapped = <String>[];
        await _show(tester, _screens(onTab: tapped.add)[name]!, size: const Size(320, 640));
        for (final small in [false, true]) {
          if (small) await _shrink(tester);
          for (final label in _labels) {
            final tab = _inBar(find.bySemanticsLabel(RegExp('^$label')));
            final target = tester.getRect(find.ancestor(of: _inBar(find.text(label)), matching: find.byType(Pressable)));
            expect(target.height, greaterThanOrEqualTo(48));
            expect(target.width, greaterThanOrEqualTo(48));
            expect(target.bottom, lessThanOrEqualTo(640));
            if (tester.getSemantics(tab).flagsCollection.isSelected == ui.Tristate.isTrue) continue;
            // The middle, and both ends of what counts as the tab.
            for (final at in [target.center, target.topCenter + const Offset(0, 1), target.bottomCenter - const Offset(0, 1)]) {
              tapped.clear();
              await tester.tapAt(at);
              await tester.pump();
              expect(tapped, [label]);
            }
          }
          expect(_isSmall(tester), small, reason: 'tapping another tab is no reason to change size');
        }
      });

      testWidgets('keeps its names and the selected tab for a screen reader', (tester) async {
        final semantics = tester.ensureSemantics();
        await _show(tester, _screens()[name]!);
        List<(String, bool, bool)> read() => [
              for (final label in _labels)
                () {
                  final node = tester.getSemantics(_inBar(find.bySemanticsLabel(RegExp('^$label'))));
                  final flags = node.flagsCollection;
                  return (node.label, flags.isSelected == ui.Tristate.isTrue, flags.isButton);
                }(),
            ];
        final large = read();
        expect([for (final tab in large) tab.$1], ['Bosh', "Do'stlar, 2 ta taklif", 'Reyting', 'Profil']);
        expect([for (final tab in large) tab.$2], [for (final n in _screens().keys) n == name]);
        expect([for (final tab in large) tab.$3], everyElement(isTrue));

        await _shrink(tester);
        expect(read(), large);
        semantics.dispose();
      });

      testWidgets('grows again when the tab it is on is tapped', (tester) async {
        final tapped = <String>[];
        await _show(tester, _screens(onTab: tapped.add)[name]!);
        await _shrink(tester);
        final offset = _list(tester).pixels;

        final active = _labels[_screens().keys.toList().indexOf(name)];
        await tester.tap(_inBar(find.text(active)));
        await _settle(tester);
        expect(_isSmall(tester), isFalse);
        expect(_list(tester).pixels, offset);
        expect(tapped, isEmpty);

        // And from there it follows the page as before.
        await _drag(tester, -60);
        expect(_isSmall(tester), isTrue);
      });

      testWidgets('leaves the list where it is, and as long as it is', (tester) async {
        await _show(tester, _screens()[name]!);
        _list(tester).jumpTo(120);
        // A list only knows how long it is once it is laid out.
        await tester.pump();
        final before = (_list(tester).pixels, _list(tester).maxScrollExtent, _list(tester).viewportDimension);
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(
            (_list(tester).pixels, _list(tester).maxScrollExtent, _list(tester).viewportDimension),
            before,
          );
        }
        expect(_isSmall(tester), isTrue);
      });

      testWidgets('is clear of the last thing on the page', (tester) async {
        await _show(tester, _screens()[name]!);
        for (var i = 0; i < 5; i++) {
          _list(tester).jumpTo(_list(tester).maxScrollExtent);
          await tester.pump();
        }
        // Even large, which it is not down here until it is tapped.
        await tester.tap(_inBar(find.text(_labels[_screens().keys.toList().indexOf(name)])));
        await _settle(tester);
        expect(_isSmall(tester), isFalse);
        final last = switch (name) {
          'lobby' => find.text('Turnirlar'),
          'friends' => find.text('dost_11'),
          'board' => find.text('oyinchi_30'),
          _ => find.text("Akkauntni o'chirish"),
        };
        expect(tester.getRect(last.last).bottom, lessThan(_pill(tester).top));
      });
    });
  }

  group('the size of the bar', () {
    testWidgets('changes smoothly, the highlight with it, in a quarter of a second', (tester) async {
      await _show(tester, _screens()['board']!);
      final heights = <double>[];
      _list(tester).jumpTo(200);
      await tester.pump();
      for (var ms = 0; ms <= 280; ms += 20) {
        final pill = _pill(tester);
        final highlight = tester.getRect(_part('_Highlight'));
        heights.add(pill.height);
        expect(highlight.top - pill.top, closeTo(5 * _scale(tester), .1));
        expect(pill.bottom - highlight.bottom, closeTo(5 * _scale(tester), .1));
        final icon = tester.getRect(_inBar(find.byType(NavIcon)).at(WBTab.board.index));
        expect(highlight.center.dx, closeTo(icon.center.dx, .1));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(heights.toSet().length, greaterThan(6));
      for (var i = 1; i < heights.length; i++) {
        expect(heights[i], lessThanOrEqualTo(heights[i - 1]));
      }
      expect(heights.last, closeTo(BottomNav.smallHeight * _scale(tester), .1));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('turns back halfway without a jump', (tester) async {
      await _show(tester, _screens()['board']!);
      _list(tester).jumpTo(200);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final halfway = _pill(tester).height;
      _list(tester).jumpTo(150);
      await tester.pump();
      expect(_pill(tester).height, closeTo(halfway, 1));
      await _settle(tester);
      expect(_isSmall(tester), isFalse);
    });

    testWidgets('changes at once on a phone without animations', (tester) async {
      await _show(tester, _screens(previous: WBTab.home)['board']!, still: true);
      expect(tester.getCenter(_part('_Highlight')).dx, closeTo(tester.getCenter(_inBar(find.text('Reyting'))).dx, .1));
      _list(tester).jumpTo(200);
      await tester.pump();
      expect(_isSmall(tester), isTrue);
      expect(_labelOpacity(tester, 'Bosh'), 0);
      _list(tester).jumpTo(0);
      await tester.pump();
      expect(_isSmall(tester), isFalse);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('is the large one again at the top', (tester) async {
      await _show(tester, _screens()['board']!);
      await _shrink(tester);
      _list(tester).jumpTo(NavBarSize.topZone);
      await _settle(tester);
      expect(_isSmall(tester), isFalse);
    });

    testWidgets('does not answer a trembling finger', (tester) async {
      await _show(tester, _screens()['board']!);
      _list(tester).jumpTo(300);
      await _settle(tester);
      for (final small in [true, false]) {
        expect(_isSmall(tester), small);
        for (var i = 0; i < 20; i++) {
          _list(tester).jumpTo(_list(tester).pixels + (i.isEven ? 1 : -1) * (NavBarSize.threshold - 2));
          await tester.pump();
          expect(tester.hasRunningAnimations, isFalse);
        }
        await tester.tap(_inBar(find.text('Reyting')));
        await _settle(tester);
      }
    });

    group('on a page that hardly scrolls', () {
      /// A page with [travel] to scroll, the bar changing size at once so that
      /// every step can be read off it.
      Future<void> page(WidgetTester tester, double travel) async {
        Widget build(double end) => TabScaffold(
              body: ListView(
                padding: EdgeInsets.zero,
                children: [for (var i = 0; i < 5; i++) const SizedBox(height: 100), SizedBox(height: end)],
              ),
              bar: BottomNav(
                active: WBTab.home,
                friendRequestCount: 0,
                onHome: () {},
                onFriends: () {},
                onBoard: () {},
                onProfile: () {},
              ),
            );
        await _show(tester, build(0), still: true);
        final position = _list(tester);
        await _show(tester, build(travel + position.viewportDimension - 500), still: true);
        expect(_list(tester).maxScrollExtent, closeTo(travel, .01));
      }

      /// Goes to [offset] by [steps], over and over, a frame for each. Says how
      /// often the bar changed on the way.
      Future<int> scroll(WidgetTester tester, double offset, List<double> steps) async {
        var changes = 0;
        for (var i = 0; _list(tester).pixels != offset; i++) {
          final left = offset - _list(tester).pixels;
          final small = _isSmall(tester);
          _list(tester).jumpTo(_list(tester).pixels + left.sign * math.min(left.abs(), steps[i % steps.length]));
          await tester.pump();
          if (_isSmall(tester) != small) changes++;
        }
        return changes;
      }

      const ways = {
        'in one step': [1000.0],
        'a pixel at a time': [1.0],
        'in uneven steps': [7.0, .5, 11.0, 2.3],
        'in other uneven steps': [.7, 9.0, 23.0, 1.1, 4.0],
      };
      for (final (travel, shrinks) in [(12.0, false), (20.0, true), (33.0, true), (60.0, true)]) {
        for (final MapEntry(key: how, value: steps) in ways.entries) {
          testWidgets('${travel.round()}px, scrolled $how, it ${shrinks ? 'shrinks and grows' : 'stays large'}',
              (tester) async {
            await page(tester, travel);
            // The second time as the first.
            for (var i = 0; i < 2; i++) {
              expect(await scroll(tester, travel, steps), shrinks ? 1 : 0);
              expect(_isSmall(tester), shrinks);
              expect(await scroll(tester, 0, steps), shrinks ? 1 : 0);
              expect(_isSmall(tester), isFalse);
            }
          });
        }
      }

      testWidgets('it does not flicker under a finger that lingers near the top', (tester) async {
        for (var edge = 4.0; edge <= 40; edge += 2) {
          for (final by in [2.0, 5.0]) {
            for (final from in [0.0, 60.0]) {
              await page(tester, 60);
              await scroll(tester, 0, [1000]);
              await scroll(tester, from, [1000]);
              var changes = await scroll(tester, edge, [1]);
              for (var i = 0; i < 6; i++) {
                changes += await scroll(tester, edge + by, [1]);
                changes += await scroll(tester, edge, [1]);
              }
              expect(changes, lessThanOrEqualTo(1), reason: 'between $edge and ${edge + by}, from $from');
            }
          }
        }
      });

      testWidgets('it changes once for each fling', (tester) async {
        for (final speed in [300.0, 1000.0, 4000.0]) {
          await page(tester, 33);
          for (final way in [-1.0, 1.0]) {
            var changes = 0;
            var small = _isSmall(tester);
            await tester.fling(find.byType(ListView), Offset(0, way * 80), speed);
            for (var i = 0; i < 60; i++) {
              await tester.pump(const Duration(milliseconds: 11));
              if (_isSmall(tester) != small) changes++;
              small = _isSmall(tester);
            }
            expect(small, way < 0);
            expect(changes, lessThanOrEqualTo(1));
          }
        }
      });

      testWidgets('it is the large one again when the page gets too short to shrink it', (tester) async {
        await page(tester, 60);
        await scroll(tester, 60, [1000]);
        expect(_isSmall(tester), isTrue);
        await page(tester, 12);
        await tester.pump();
        expect(_isSmall(tester), isFalse);
      });
    });

    testWidgets('does not answer the bounce at either end', (tester) async {
      // The lobby is the one list that bounces on Android too.
      await _show(tester, _screens()['lobby']!);
      final finger = await tester.startGesture(const Offset(180, 300));
      await finger.moveBy(const Offset(0, 20));
      await finger.moveBy(const Offset(0, 200));
      await tester.pump();
      expect(_list(tester).pixels, lessThan(0));
      await finger.up();
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        expect(_isSmall(tester), isFalse);
      }

      _list(tester).jumpTo(_list(tester).maxScrollExtent);
      await _settle(tester);
      expect(_isSmall(tester), isTrue);
      final other = await tester.startGesture(const Offset(180, 500));
      await other.moveBy(const Offset(0, -20));
      await other.moveBy(const Offset(0, -200));
      await tester.pump();
      expect(_list(tester).pixels, greaterThan(_list(tester).maxScrollExtent + NavBarSize.threshold));
      await other.up();
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        expect(_isSmall(tester), isTrue);
      }
    });

    testWidgets('starts large on every tab that is opened', (tester) async {
      await _show(tester, _screens()['lobby']!);
      for (final (name, from) in [
        ('friends', WBTab.home),
        ('board', WBTab.friends),
        ('profile', WBTab.board),
        ('lobby', WBTab.profile),
      ]) {
        await _shrink(tester);
        await _show(tester, _screens(previous: from)[name]!);
        expect(_isSmall(tester), isFalse, reason: name);
        await _settle(tester);
        expect(_isSmall(tester), isFalse, reason: name);
      }
    });

    testWidgets('stays large over a list too short to scroll', (tester) async {
      await _show(tester, _boardScreen(_board(3)));
      expect(_list(tester).maxScrollExtent, 0);
      await _drag(tester, -200);
      await _drag(tester, 200, from: 300);
      await _drag(tester, -200);
      expect(_isSmall(tester), isFalse);
    });

    for (final (what, board) in [
      ('is left with too little to scroll', _board(3)),
      ('has nothing left in it', const LeaderboardDto(rows: [])),
      ('is on its way again', null),
    ]) {
      testWidgets('is the large one again when the list $what', (tester) async {
        await _show(tester, _boardScreen(_board(30)));
        await _shrink(tester);
        await _show(tester, _boardScreen(board));
        await _settle(tester);
        expect(find.byType(WBEmptyState), board != null && board.rows.isEmpty ? findsOneWidget : findsNothing);
        expect(_isSmall(tester), isFalse);
      });
    }

    testWidgets('is not changed by a list that only got shorter', (tester) async {
      await _show(tester, _boardScreen(_board(30)));
      for (var i = 0; i < 5; i++) {
        _list(tester).jumpTo(_list(tester).maxScrollExtent);
        await tester.pump();
      }
      await _settle(tester);
      expect(_isSmall(tester), isTrue);
      await _show(tester, _boardScreen(_board(20)));
      await _settle(tester);
      expect(_list(tester).pixels, _list(tester).maxScrollExtent);
      expect(_isSmall(tester), isTrue);
    });

    testWidgets('has nothing to do with what scrolls sideways or inside the page', (tester) async {
      final sideways = ScrollController();
      final inner = ScrollController();
      addTearDown(sideways.dispose);
      addTearDown(inner.dispose);
      Widget rows(ScrollController controller, Axis axis) => SizedBox(
            height: 100,
            child: ListView(
              controller: controller,
              scrollDirection: axis,
              children: [for (var i = 0; i < 20; i++) const SizedBox.square(dimension: 80)],
            ),
          );
      await _show(
        tester,
        TabScaffold(
          body: Column(
            children: [
              rows(sideways, Axis.horizontal),
              Expanded(child: ListView(children: [rows(inner, Axis.vertical), const SizedBox(height: 2000)])),
            ],
          ),
          bar: BottomNav(
            active: WBTab.home,
            friendRequestCount: 0,
            onHome: () {},
            onFriends: () {},
            onBoard: () {},
            onProfile: () {},
          ),
        ),
      );
      sideways.jumpTo(300);
      inner.jumpTo(300);
      await _settle(tester);
      expect(_isSmall(tester), isFalse);
    });

    testWidgets('changes without building the page again', (tester) async {
      var builds = 0;
      await _show(
        tester,
        TabScaffold(
          body: Builder(
            builder: (context) {
              builds++;
              return ListView(
                children: [for (var i = 0; i < 30; i++) SizedBox(height: 90, child: Text('$i'))],
              );
            },
          ),
          bar: BottomNav(
            active: WBTab.home,
            friendRequestCount: 0,
            onHome: () {},
            onFriends: () {},
            onBoard: () {},
            onProfile: () {},
          ),
        ),
      );
      final bar = tester.element(_part('_BarSurface'));
      await _drag(tester, -200);
      expect(_isSmall(tester), isTrue);
      await _drag(tester, 100, from: 300);
      expect(_isSmall(tester), isFalse);
      expect(builds, 1);
      expect(tester.element(_part('_BarSurface')), same(bar));
    });
  });

  testWidgets('the page can be tapped and scrolled on either side of the small bar', (tester) async {
    await _show(tester, _screens()['board']!);
    await _shrink(tester);
    final before = _list(tester).pixels;
    await _drag(tester, -60, from: _pill(tester).center.dy);
    expect(_list(tester).pixels, before, reason: 'a finger on the bar is not on the page');

    final finger = await tester.startGesture(Offset(12, _pill(tester).center.dy));
    await finger.moveBy(const Offset(0, -20));
    await finger.moveBy(const Offset(0, -100));
    await finger.up();
    await _settle(tester);
    expect(_list(tester).pixels, greaterThan(before));
  });

  group("the player's own row", () {
    final card = find.byWidgetPredicate((w) => w is DecoratedBox && _isShadowOf(w, 18));

    for (final (size, textScale) in [(_phone, 1.0), (_phone, 2.0), (const Size(320, 640), 1.0)]) {
      testWidgets('goes down with the bar and never touches it, at ${size.width.round()}dp and $textScale× type',
          (tester) async {
        await _show(tester, _screens()['board']!, size: size, textScale: textScale);
        final gap = 8 * _scale(tester);
        final high = tester.getRect(card);
        expect(find.descendant(of: card, matching: find.textContaining('jasur_07')), findsOneWidget);
        expect(_pill(tester).top - high.bottom, closeTo(gap, .1));

        _list(tester).jumpTo(200);
        for (var i = 0; i < 25; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(_pill(tester).top - tester.getRect(card).bottom, closeTo(gap, .1));
        }
        expect(_isSmall(tester), isTrue);
        expect(tester.getRect(card).size, high.size);
        expect(tester.getRect(card).top, greaterThan(high.top));
      });

      testWidgets('is clear of the last row, at ${size.width.round()}dp and $textScale× type', (tester) async {
        await _show(tester, _screens()['board']!, size: size, textScale: textScale);
        for (var i = 0; i < 8; i++) {
          _list(tester).jumpTo(_list(tester).maxScrollExtent);
          await tester.pump();
        }
        await tester.tap(_inBar(find.text('Reyting')));
        await _settle(tester);
        expect(_isSmall(tester), isFalse);
        final last = find.ancestor(of: find.text('oyinchi_30'), matching: find.byType(Row)).first;
        expect(tester.getRect(last).bottom, lessThan(tester.getRect(card).top));
      });
    }

    testWidgets('is said once to a screen reader', (tester) async {
      final semantics = tester.ensureSemantics();
      await _show(tester, _boardScreen(_board(3)));
      expect(find.semantics.byLabel(RegExp('jasur_07')), findsOne);
      semantics.dispose();
    });
  });

  group('the profile', () {
    testWidgets('arrives under a bar that does not move', (tester) async {
      await _show(tester, _profileScreen(null, previous: WBTab.board));
      expect(find.byType(ProfileSkeletonLoader), findsOneWidget);
      expect(tester.getRect(find.byType(ProfileSkeletonLoader)).bottom, closeTo(_phone.height, .1));
      await tester.pump(const Duration(milliseconds: 100));
      final pill = _pill(tester);
      final highlight = tester.getRect(_part('_Highlight'));

      await _show(tester, _profileScreen(_profile, previous: WBTab.board));
      expect(find.byType(ProfileSkeletonLoader), findsNothing);
      expect(_pill(tester), pill);
      expect(tester.getRect(_part('_Highlight')), highlight, reason: 'the slide goes on from where it was');
      await _settle(tester);
      expect(_pill(tester), pill);
    });

    testWidgets('has no bar over the keyboard, and the same one after it', (tester) async {
      await _show(tester, _profileScreen(_profile));
      await _shrink(tester);
      await _show(tester, _profileScreen(_profile), keyboard: 300);
      expect(_bar, findsNothing);
      await _show(tester, _profileScreen(_profile));
      await _settle(tester);
      expect(_bar, findsOneWidget);
      expect(_isSmall(tester), isTrue);
    });
  });

  testWidgets('a notice takes the place of the bar, and gives it back', (tester) async {
    final app = AppDriver(tester);
    await app.boot(size: _phone);
    await app.receive('error', {'code': 'too_many_frames', 'message': 'Sekinroq'});
    final notice = find.ancestor(of: find.text('Sekinroq'), matching: find.byType(WBCard));
    final box = tester.getRect(notice);
    final pill = _pill(tester);
    // Nothing of the bar shows around it.
    for (final corner in [pill.centerLeft, pill.centerRight, pill.topCenter, pill.bottomCenter]) {
      expect(box.inflate(.1).contains(corner), isTrue);
    }
    // And no more of the page is taken than the bar takes.
    expect(box.top, closeTo(pill.top, .1));

    await app.tap('Sekinroq');
    expect(notice, findsNothing);
    await app.tab('Reyting');
    expect(find.byType(BoardScreen), findsOneWidget);
    await app.close();
  });

  testWidgets('the bar floats inside the phone drawn in a wide window', (tester) async {
    await _show(tester, _screens()['board']!, size: const Size(1400, 1000));
    final screen = tester.getRect(find.byType(BoardScreen));
    for (final small in [false, true]) {
      if (small) {
        _list(tester).jumpTo(200);
        await _settle(tester);
      }
      final pill = _pill(tester);
      expect(_isSmall(tester), small);
      expect(pill.center.dx, closeTo(screen.center.dx, .1));
      expect(screen.deflate(5).expandToInclude(pill), screen.deflate(5));
    }
    await _save(tester, 'floating-board-wide');
  });

  // For looking them over: every screen in both sizes, in both palettes.
  for (final palette in Brightness.values) {
    final suffix = palette == Brightness.dark ? '' : '-light';
    for (final (size, where) in [(_phone, ''), (const Size(320, 640), '-320')]) {
      for (final name in _screens().keys) {
        testWidgets('render $name$where$suffix in both sizes', (tester) async {
          WBTheme.followPlatform(palette);
          addTearDown(() => WBTheme.followPlatform(Brightness.dark));
          // Tests draw a shadow as a hard edge unless told not to.
          debugDisableShadows = false;
          await _show(tester, _screens()[name]!, size: size);
          await _settle(tester);
          await _save(tester, 'floating-$name$where-large$suffix');
          await _shrink(tester);
          await _save(tester, 'floating-$name$where-small$suffix');
          await tester.tap(_inBar(find.text(_labels[_screens().keys.toList().indexOf(name)])));
          await _settle(tester);
          await _save(tester, 'floating-$name$where-over-text$suffix');
          debugDisableShadows = true;
          expect(tester.takeException(), isNull);
        });
      }
    }
  }
}

bool _isShadowOf(DecoratedBox box, double radius) {
  final decoration = box.decoration;
  return decoration is BoxDecoration &&
      decoration.color == null &&
      decoration.boxShadow != null &&
      decoration.borderRadius == BorderRadius.circular(radius);
}
