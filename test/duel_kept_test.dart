import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:word_battle/screens/duel_screen.dart';
import 'package:word_battle/screens/lobby_screen.dart';
import 'package:word_battle/screens/lose_screen.dart';
import 'package:word_battle/screens/team_duel_screen.dart';
import 'package:word_battle/screens/team_lose_screen.dart';
import 'package:word_battle/screens/tournament_bracket_screen.dart';

import 'app_driver.dart';

/// Nothing but the player's own "Ha, taslim bo'lish" forfeits a duel.
///
/// Leaving the board for any other screen is a forfeit to the server, and the
/// app used to do that by itself: a tournament link tapped in a chat during a
/// duel opened its bracket and lost the duel, and so did a request sent before
/// the duel that was answered in the middle of it. The bracket now waits until
/// the player has seen how the duel ended.

const _link = 'https://wordbattle.uz/t/7';
const _forfeits = ['duel.forfeit', 'team_duel.forfeit'];

Map<String, Object?> _tournament({String status = 'open'}) => {
      'id': 7,
      'name': 'Kuz kubogi',
      'size': 4,
      'status': status,
      'visibility': 'public',
      'kind': 'friend',
      'acceptedCount': 1,
      'organizer': me,
    };

Future<AppDriver> _boot(WidgetTester tester) async {
  final app = AppDriver(tester);
  app.routes['GET /api/tournaments/7'] = (_) => _tournament();
  await app.boot();
  return app;
}

void main() {
  final duels = <String, (Future<void> Function(AppDriver), Type, String, Map<String, Object?>, Type)>{
    'a duel': (
      (app) => app.startDuel(),
      DuelScreen,
      'duel.finished',
      {'duelId': 'duel-1', 'result': 'lose'},
      LoseScreen,
    ),
    'a team duel': (
      (app) => app.startTeamDuel(),
      TeamDuelScreen,
      'team_duel.finished',
      {
        'duelId': 'team-duel-1',
        'result': 'lose',
        'partner': partner,
        'opponentOne': friend,
        'opponentTwo': stranger,
      },
      TeamLoseScreen,
    ),
  };

  for (final MapEntry(key: what, value: (start, board, finished, result, resultScreen)) in duels.entries) {
    testWidgets('a tournament link tapped during $what waits for its end', (tester) async {
      final app = await _boot(tester);
      await start(app);

      await app.openLink(_link);
      expect(find.byType(board), findsOneWidget);
      expect(app.sent, isEmpty);

      await app.receive(finished, result);
      expect(find.byType(resultScreen), findsOneWidget, reason: 'the result comes before the bracket');

      await app.tap('Bosh sahifaga');
      expect(find.byType(TournamentBracketScreen), findsOneWidget);
      expect(find.text('Kuz kubogi'), findsWidgets);

      // Once: the way back is not into the bracket again.
      await app.back();
      expect(find.byType(LobbyScreen), findsOneWidget);
      await app.close();
    });

    testWidgets('a bracket request overtaken by the start of $what waits as well', (tester) async {
      final app = await _boot(tester);
      final joined = Completer<Object?>();
      app.routes['GET /api/tournaments'] = (_) => [_tournament()];
      app.routes['POST /api/tournaments/7/join'] = (_) => joined.future;
      await tester.ensureVisible(find.text("Barchasini ko'rish"));
      await app.tap("Barchasini ko'rish");
      await app.tap("Qo'shilish");

      await start(app);
      joined.complete(_tournament());
      await tester.pump();
      await tester.pump();
      expect(find.byType(board), findsOneWidget);
      expect(app.sent, isEmpty);

      await app.receive(finished, result);
      await app.tap('Bosh sahifaga');
      expect(find.byType(TournamentBracketScreen), findsOneWidget);
      await app.close();
    });

    testWidgets('a request that ends in the lobby does not end $what', (tester) async {
      final app = await _boot(tester);
      final cancelled = Completer<Object?>();
      app.routes['GET /api/tournaments/7'] = (_) => _tournament(status: 'in_progress');
      app.routes['POST /api/tournaments/7/cancel'] = (_) => cancelled.future;
      await app.openLink(_link);
      await tester.ensureVisible(find.text('Bekor qilish'));
      await app.tap('Bekor qilish');
      await tester.ensureVisible(find.text('Ha, bekor qilish'));
      await app.tap('Ha, bekor qilish');

      await start(app);
      cancelled.complete(null);
      await tester.pump();
      await tester.pump();

      expect(find.byType(board), findsOneWidget);
      expect(app.sent, isEmpty);
      await app.close();
    });
  }

  testWidgets('the player can still give a duel up, and sees its result before the link', (tester) async {
    final app = await _boot(tester);
    await app.startDuel();
    await app.openLink(_link);

    await app.back();
    await tester.pump(const Duration(milliseconds: 400));
    await app.tap("Ha, taslim bo'lish");
    await tester.pump(const Duration(milliseconds: 400));
    expect(app.sent.where(_forfeits.contains), ['duel.forfeit']);
    expect(find.byType(LobbyScreen), findsOneWidget);

    await app.receive('duel.finished', {'duelId': 'duel-1', 'result': 'lose', 'reason': 'forfeit'});
    expect(find.byType(LoseScreen), findsOneWidget);
    await app.tap('Bosh sahifaga');
    expect(find.byType(TournamentBracketScreen), findsOneWidget);
    await app.close();
  });

  testWidgets('a duel the server called off says so, and keeps the link for the next time in the lobby',
      (tester) async {
    final app = await _boot(tester);
    await app.startDuel();
    await app.openLink(_link);

    await app.receive('duel.aborted', {'message': 'Server yangilanmoqda'});
    expect(find.byType(LobbyScreen), findsOneWidget);
    expect(find.text('Server yangilanmoqda'), findsOneWidget);

    await tester.tap(find.text('Server yangilanmoqda'));
    await tester.pump();
    await app.tap('Mashq');
    await app.back();
    expect(find.byType(TournamentBracketScreen), findsOneWidget);
    await app.close();
  });

  testWidgets('a link tapped at any other time opens at once', (tester) async {
    final app = await _boot(tester);

    await app.openLink(_link);

    expect(find.byType(TournamentBracketScreen), findsOneWidget);
    await app.close();
  });
}
