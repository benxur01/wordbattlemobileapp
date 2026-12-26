import 'dart:async';

import 'package:flutter/material.dart' show AppLifecycleState, Icons;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:word_battle/screens/duel_screen.dart';
import 'package:word_battle/screens/lobby_screen.dart';
import 'package:word_battle/screens/lose_screen.dart';
import 'package:word_battle/screens/organize_tournament_manage_screen.dart';
import 'package:word_battle/screens/organize_tournament_screen.dart';
import 'package:word_battle/screens/tournament_bracket_screen.dart';

import 'app_driver.dart';

/// A tournament of the player's own, created just as a duel begins.
///
/// The duel comes first, so the screen the tournament is run from — who has
/// accepted, and the only button that starts it — did not open over it. Nothing
/// opened it later either, and no other screen leads there.

const _own = {'id': 9, 'name': 'jasur_07 turniri', 'size': 4, 'status': 'open', 'visibility': 'public'};

/// A duel that has started while the server was still creating the tournament,
/// which is there by now.
Future<AppDriver> _createdDuringADuel(WidgetTester tester) async {
  final app = AppDriver(tester);
  final created = Completer<Object?>();
  app.routes.addAll({
    'POST /api/tournaments': (_) => created.future,
    'GET /api/tournaments/9': (_) => _own,
    'GET /api/tournaments/7': (_) => {'id': 7, 'name': 'Kuz kubogi', 'size': 4, 'status': 'in_progress'},
  });
  await app.boot();
  await app.tab("Do'stlar");
  await app.tap('Turnir tashkil qilish');
  await app.tap('Ommaviy');
  await app.tap('4 kishi');
  await app.tap('Turnir yaratish');
  expect(find.byType(OrganizeTournamentScreen), findsOneWidget);

  await app.startDuel();
  created.complete(_own);
  await tester.pump();
  await tester.pump();
  expect(find.byType(DuelScreen), findsOneWidget);
  expect(app.sent, isEmpty);
  return app;
}

Future<void> _lose(AppDriver app) async {
  await app.receive('duel.finished', {'duelId': 'duel-1', 'result': 'lose'});
  expect(find.byType(LoseScreen), findsOneWidget, reason: 'the result comes first');
}

/// The setup screen of a tournament created just now, by way of the app itself.
Future<AppDriver> _managing(WidgetTester tester) async {
  final app = AppDriver(tester);
  app.routes.addAll({
    'POST /api/tournaments': (_) => _own,
    'GET /api/tournaments/9': (_) => _own,
  });
  await app.boot();
  await app.tab("Do'stlar");
  await app.tap('Turnir tashkil qilish');
  await app.tap('Ommaviy');
  await app.tap('4 kishi');
  await app.tap('Turnir yaratish');
  await tester.pump();
  expect(find.byType(OrganizeTournamentManageScreen), findsOneWidget);
  return app;
}

const _calledOff = "'jasur_07 turniri' turniri bekor qilindi";

void main() {
  // An admin can call it off too, and the server tells only those who have a
  // seat in it. The organizer was left with a screen that led nowhere.
  group('called off by an admin', () {
    testWidgets('is found out when the app is opened again', (tester) async {
      final app = await _managing(tester);
      await app.lifecycle(AppLifecycleState.paused);
      app.routes['GET /api/tournaments/9'] = (_) => {..._own, 'status': 'cancelled'};

      await app.lifecycle(AppLifecycleState.resumed);
      await tester.pump();

      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(find.text(_calledOff), findsOneWidget);
      await app.close();
    });

    testWidgets('is found out when the bracket is said to have moved', (tester) async {
      final app = await _managing(tester);
      app.routes['GET /api/tournaments/9'] = (_) => {..._own, 'status': 'cancelled'};

      await app.receive('tournament.bracket_update', {'tournamentId': 9});
      await tester.pump();

      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(find.text(_calledOff), findsOneWidget);
      await app.close();
    });

    testWidgets('is told to an organizer who plays in it as well', (tester) async {
      final app = await _managing(tester);

      await app.receive('tournament.cancelled', {'tournamentId': 9, 'name': 'jasur_07 turniri'});

      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(find.text(_calledOff), findsOneWidget);
      await app.close();
    });

    testWidgets('is found out when its screen opens', (tester) async {
      final app = await _createdDuringADuel(tester);
      app.routes['GET /api/tournaments/9'] = (_) => {..._own, 'status': 'cancelled'};
      await _lose(app);

      await app.tap('Bosh sahifaga');
      await tester.pump();

      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(find.text(_calledOff), findsOneWidget);
      await app.close();
    });
  });

  testWidgets('says nothing when it cannot be read again on the way back', (tester) async {
    final app = await _managing(tester);
    app.routes['GET /api/tournaments/9'] = (_) => http.Response('{}', 500);

    await app.lifecycle(AppLifecycleState.paused);
    await app.lifecycle(AppLifecycleState.resumed);
    await tester.pump();

    expect(find.byType(OrganizeTournamentManageScreen), findsOneWidget);
    expect(find.byIcon(Icons.error_rounded), findsNothing);
    await app.close();
  });

  testWidgets('keeps saying which invitations did not go out', (tester) async {
    final app = AppDriver(tester);
    const fourth = {'id': 5, 'nickname': 'bekzod', 'displayName': 'B', 'initial': 'B', 'rating': 1100, 'streakDays': 0};
    app.routes.addAll({
      'GET /api/friends': (_) => [
            for (final user in [friend, partner, stranger, fourth]) {'user': user, 'online': true, 'inBattle': false},
          ],
      'POST /api/tournaments': (_) => _own,
      'GET /api/tournaments/9': (_) => _own,
      'GET /api/tournaments/9/participants': (_) => const [],
      'POST /api/tournaments/9/invite': (request) =>
          http.Response('{}', request.body.contains('"userId":2') ? 409 : 200),
    });
    await app.boot();
    await app.tab("Do'stlar");
    await app.tap('Turnir tashkil qilish');
    await app.tap("Do'stlar bilan");
    await app.tap('Yakka · 1v1');
    await app.tap('4 kishi');
    for (final name in ['malika_x', 'sardor_b', 'dilnoza', 'bekzod']) {
      await tester.ensureVisible(find.text(name));
      await app.tap(name);
    }
    await app.tap('Taklif yuborish');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(OrganizeTournamentManageScreen), findsOneWidget);
    expect(find.text("1 ta taklifni yuborib bo'lmadi"), findsOneWidget);
    await app.close();
  });

  testWidgets('opens after the duel and its result, once', (tester) async {
    final app = await _createdDuringADuel(tester);
    await _lose(app);

    await app.tap('Bosh sahifaga');
    expect(find.byType(OrganizeTournamentManageScreen), findsOneWidget);
    expect(find.text('jasur_07 turniri'), findsOneWidget);
    expect(find.text("0/4 qo'shildi · to'lgach avtomatik boshlanadi"), findsOneWidget);

    await app.back();
    expect(find.byType(LobbyScreen), findsOneWidget);
    await app.close();
  });

  testWidgets('opens after a duel that was given up as well', (tester) async {
    final app = await _createdDuringADuel(tester);
    await app.back();
    await tester.pump(const Duration(milliseconds: 400));
    await app.tap("Ha, taslim bo'lish");
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(LobbyScreen), findsOneWidget);
    await _lose(app);

    await app.tap('Bosh sahifaga');
    expect(find.byType(OrganizeTournamentManageScreen), findsOneWidget);
    await app.close();
  });

  testWidgets('and a link from the same duel both get their turn', (tester) async {
    final app = await _createdDuringADuel(tester);
    await app.openLink('https://wordbattle.uz/t/7');
    await _lose(app);

    await app.tap('Bosh sahifaga');
    expect(find.byType(TournamentBracketScreen), findsOneWidget);
    await app.back();
    expect(find.byType(OrganizeTournamentManageScreen), findsOneWidget);
    await app.back();
    expect(find.byType(LobbyScreen), findsOneWidget);
    await app.close();
  });

  testWidgets('does not open when it has begun meanwhile', (tester) async {
    final app = await _createdDuringADuel(tester);
    app.routes['GET /api/tournaments/9'] = (_) => {..._own, 'status': 'in_progress'};
    await app.receive('tournament.bracket_update', {'tournamentId': 9});
    await _lose(app);

    await app.tap('Bosh sahifaga');
    expect(find.byType(LobbyScreen), findsOneWidget);
    await app.close();
  });

  testWidgets('does not open when it has been called off meanwhile', (tester) async {
    final app = await _createdDuringADuel(tester);
    await app.receive('tournament.cancelled', {'tournamentId': 9, 'name': 'jasur_07 turniri'});
    await app.tap("'jasur_07 turniri' turniri bekor qilindi");
    await _lose(app);

    await app.tap('Bosh sahifaga');
    expect(find.byType(LobbyScreen), findsOneWidget);
    await app.close();
  });
}
