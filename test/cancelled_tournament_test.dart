import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:word_battle/screens/lobby_screen.dart';
import 'package:word_battle/screens/tournament_bracket_screen.dart';
import 'package:word_battle/screens/tournament_invite_screen.dart';
import 'package:word_battle/theme.dart';
import 'package:word_battle/widgets/tournament_parts.dart';

import 'app_driver.dart';

/// A tournament called off while somebody is looking at it. Its bracket used to
/// be taken off the screen with nothing put in its place, and turned over the
/// loader until the player gave up.
const _link = 'https://wordbattle.uz/t/7';
const _calledOff = 'Turnir bekor qilindi';
const _news = "'Kuz kubogi' turniri bekor qilindi";
const _frame = {'tournamentId': 7, 'name': 'Kuz kubogi'};
const _invite = {'tournamentId': 7, 'name': 'Kuz kubogi', 'size': 4, 'status': 'invited'};

Map<String, Object?> _bracket(String status) => {
      'id': 7,
      'name': 'Kuz kubogi',
      'size': 4,
      'status': status,
      'totalRounds': 2,
      'organizer': me,
      'rounds': [
        {
          'round': 1,
          'matches': [
            for (var slot = 0; slot < 2; slot++)
              {'slot': slot, 'id': slot + 1, 'playerOne': me, 'playerTwo': friend, 'status': 'ready'},
          ],
        },
        {
          'round': 2,
          'matches': [
            {'slot': 0, 'id': 3, 'status': 'pending'},
          ],
        },
      ],
    };

/// The app with the bracket open, as the server last told of it.
Future<AppDriver> _watching(WidgetTester tester, {String status = 'in_progress'}) async {
  final app = AppDriver(tester);
  app.routes['GET /api/tournaments/7'] = (_) => _bracket(status);
  await app.boot();
  await app.hello({});
  await app.openLink(_link);
  await tester.pump();
  expect(find.byType(TournamentBracketScreen), findsOneWidget);
  return app;
}

void _saidPlainly() {
  expect(find.byType(TournamentBracketScreen), findsOneWidget);
  expect(find.text(_calledOff), findsOneWidget);
  expect(find.byType(TournamentLoading), findsNothing, reason: 'nothing more is coming');
  expect(find.text('Bracket hali tayyor emas'), findsNothing, reason: 'nor will it ever be');
  expect(find.text('Bekor qilish'), findsNothing, reason: 'it has been already');
}

Future<void> _leadsBack(AppDriver app) async {
  await app.back();
  expect(find.byType(LobbyScreen), findsOneWidget);
  await app.close();
}

void main() {
  setUpAll(() async {
    Future<ByteData> read(String path) async => ByteData.sublistView(await File(path).readAsBytes());
    await (FontLoader('SpaceGrotesk')..addFont(read('assets/fonts/SpaceGrotesk-VariableFont_wght.ttf'))).load();
    final icons = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
    if (File(icons).existsSync()) await (FontLoader('MaterialIcons')..addFont(read(icons))).load();
    Directory('build/screens').createSync(recursive: true);
  });

  group('its open bracket', () {
    testWidgets('says so, and leads back', (tester) async {
      final app = await _watching(tester);

      await app.receive('tournament.cancelled', _frame);

      _saidPlainly();
      expect(find.text('Kuz kubogi'), findsOneWidget, reason: 'and still says which');
      await _leadsBack(app);
    });

    testWidgets('says so when it had not even loaded', (tester) async {
      final app = await _watching(tester);
      await app.back();
      final late = tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      app.routes['GET /api/tournaments/7'] = (_) async {
        await late;
        return _bracket('in_progress');
      };
      await app.openLink(_link);
      expect(find.byType(TournamentLoading), findsOneWidget);

      await app.receive('tournament.cancelled', _frame);
      _saidPlainly();

      // Read before it was called off, and arriving after.
      await late;
      await tester.pump();
      await tester.pump();
      _saidPlainly();
      await _leadsBack(app);
    });

    testWidgets('is left alone when it is another one', (tester) async {
      final app = await _watching(tester);

      await app.receive('tournament.cancelled', {'tournamentId': 8, 'name': 'Boshqasi'});

      expect(find.text(_calledOff), findsNothing);
      expect(find.text('Bekor qilish'), findsOneWidget);
      await app.close();
    });

    testWidgets('finds it out when the app comes back from the background', (tester) async {
      final app = await _watching(tester);
      await app.lifecycle(AppLifecycleState.paused);
      app.routes['GET /api/tournaments/7'] = (_) => _bracket('cancelled');

      await app.lifecycle(AppLifecycleState.resumed);
      await tester.pump();

      _saidPlainly();
      await _leadsBack(app);
    });

    testWidgets('finds it out when the connection comes back', (tester) async {
      final app = await _watching(tester);
      app.routes['GET /api/tournaments/7'] = (_) => _bracket('cancelled');

      await app.reconnect();
      await app.hello({});
      await tester.pump();

      _saidPlainly();
      await _leadsBack(app);
    });
  });

  testWidgets('one that is over already is opened as that, by a link', (tester) async {
    final app = await _watching(tester, status: 'cancelled');
    _saidPlainly();
    await _leadsBack(app);
  });

  testWidgets('and fits a small phone with large type', (tester) async {
    final app = AppDriver(tester);
    app.routes['GET /api/tournaments/7'] = (_) => _bracket('cancelled');
    await app.boot(link: _link, size: const Size(320, 568), textScale: 2);
    await tester.pump();

    _saidPlainly();
    expect(tester.takeException(), isNull);
    await app.close();
  });

  for (final palette in Brightness.values) {
    testWidgets('and is drawn on a ${palette.name} background', (tester) async {
      WBTheme.followPlatform(palette);
      addTearDown(() => WBTheme.followPlatform(Brightness.dark));
      final app = AppDriver(tester);
      app.routes['GET /api/tournaments/7'] = (_) => _bracket('in_progress');
      await app.boot(size: const Size(360, 780));
      await app.openLink(_link);
      await tester.pump();
      await app.receive('tournament.cancelled', _frame);
      _saidPlainly();

      final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.ancestor(of: find.byType(TournamentBracketScreen), matching: find.byType(RepaintBoundary)).last);
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('build/screens/tournament-cancelled-${palette.name}.png').writeAsBytesSync(bytes!.buffer.asUint8List());
        image.dispose();
      });
      await app.close();
    });
  }

  testWidgets('the answer about one bracket is not shown on another', (tester) async {
    final app = await _watching(tester);
    final late = tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    app.routes['GET /api/tournaments/7'] = (_) async {
      await late;
      return _bracket('in_progress');
    };
    app.routes['GET /api/tournaments/8'] = (_) => {..._bracket('in_progress'), 'id': 8, 'name': 'Qish kubogi'};
    await app.receive('tournament.bracket_update', {'tournamentId': 7});
    await app.openLink('https://wordbattle.uz/t/8');
    await tester.pump();
    expect(find.text('Qish kubogi'), findsOneWidget);

    await late;
    await tester.pump();
    await tester.pump();

    expect(find.text('Qish kubogi'), findsOneWidget);
    await app.close();
  });

  // The screen was left with nothing on it at all.
  group('its open invite', () {
    Future<AppDriver> invited(WidgetTester tester) async {
      final app = AppDriver(tester);
      app.routes['GET /api/tournaments/7'] = (_) => _bracket('open');
      await app.boot();
      await app.hello({});
      await app.receive('tournament.invite', _invite);
      await app.tap('Kuz kubogi');
      expect(find.byType(TournamentInviteScreen), findsOneWidget);
      return app;
    }

    Future<void> gone(AppDriver app) async {
      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(find.text(_news), findsOneWidget);
      expect(find.text('Kuz kubogi'), findsNothing);
      await app.close();
    }

    testWidgets('gives way to the lobby', (tester) async {
      final app = await invited(tester);
      await app.receive('tournament.cancelled', _frame);
      await gone(app);
    });

    testWidgets('does so when the app comes back from the background', (tester) async {
      final app = await invited(tester);
      await app.lifecycle(AppLifecycleState.paused);
      app.routes['GET /api/tournaments/7'] = (_) => _bracket('cancelled');
      await app.lifecycle(AppLifecycleState.resumed);
      await tester.pump();
      await gone(app);
    });

    testWidgets('does so when the connection comes back', (tester) async {
      final app = await invited(tester);
      app.routes['GET /api/tournaments/7'] = (_) => _bracket('cancelled');
      await app.reconnect();
      await app.hello({});
      await tester.pump();
      await gone(app);
    });

    testWidgets('and is not called that when only the seat was taken back', (tester) async {
      final app = await invited(tester);
      app.routes['GET /api/tournaments/7'] = (_) => http.Response(
          '{"code":"tournament_not_found","message":"Turnir topilmadi"}', 404,
          headers: {'content-type': 'application/json; charset=utf-8'});
      await app.reconnect();
      await app.hello({});
      await tester.pump();
      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(find.text(_news), findsNothing);
      expect(find.text("'Kuz kubogi' turniriga taklif endi amalda emas"), findsOneWidget);
      await app.close();
    });

    testWidgets('stays while the tournament does', (tester) async {
      final app = await invited(tester);
      await app.lifecycle(AppLifecycleState.paused);
      await app.lifecycle(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.byType(TournamentInviteScreen), findsOneWidget);
      expect(find.text('Qatnashaman'), findsOneWidget);
      await app.close();
    });
  });

  testWidgets('its match is not offered after the frame was missed', (tester) async {
    final app = AppDriver(tester);
    app.routes['GET /api/tournaments/7'] = (_) => _bracket('in_progress');
    await app.boot();
    await app.hello({});
    await app.receive('tournament.match_ready', {
      'tournamentMatchId': 1,
      'tournamentId': 7,
      'tournamentName': 'Kuz kubogi',
      'round': 1,
      'totalRounds': 2,
      'opponent': friend,
    });
    expect(find.text('Boshlash'), findsOneWidget);
    app.routes['GET /api/tournaments/7'] = (_) => _bracket('cancelled');

    await app.reconnect();
    await app.hello({});
    await tester.pump();

    expect(find.text('Boshlash'), findsNothing);
    await app.close();
  });

  testWidgets('news of one in the middle of a duel does not touch the duel', (tester) async {
    final app = await _watching(tester);
    await app.startDuel();
    await app.receive('tournament.cancelled', _frame);
    expect(find.byType(TournamentBracketScreen), findsNothing);
    await app.receive('duel.finished', {'duelId': 'duel-1', 'result': 'lose'});
    await app.close();
  });
}
