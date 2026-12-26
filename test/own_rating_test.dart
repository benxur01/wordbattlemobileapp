import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:word_battle/screens/duel_screen.dart';
import 'package:word_battle/screens/lobby_screen.dart';
import 'package:word_battle/screens/team_duel_screen.dart';

import 'app_driver.dart';

/// The player's own rating and streak after a duel.
///
/// The result says what they are now, and only the result screen read it: the
/// lobby and the header of the next duel went on with the numbers from before,
/// until a new connection brought the player whole.

final _before = {...me, 'rating': 468, 'streakDays': 2};
const _after = {'result': 'win', 'rated': true, 'delta': 40, 'ratingBefore': 468, 'ratingAfter': 508, 'streakDays': 3};
const _team = {'partner': partner, 'opponentOne': friend, 'opponentTwo': stranger};

/// Both numbers as the lobby has them.
void _expectLobby(WidgetTester tester, {required int rating, required int streak}) {
  final user = tester.widget<LobbyScreen>(find.byType(LobbyScreen)).user!;
  expect((user.rating, user.streakDays), (rating, streak));
  expect(find.text('$rating'), findsOneWidget);
}

Finder _inDuel(String text) => find.descendant(of: find.byType(DuelScreen), matching: find.text(text));

Future<AppDriver> _boot(WidgetTester tester) async {
  final app = AppDriver(tester);
  app.routes['GET /api/users/me'] = (_) => _before;
  app.routes['GET /api/auth/recovery-email/status'] = (_) => const <String, Object?>{};
  await app.boot();
  _expectLobby(tester, rating: 468, streak: 2);
  return app;
}

void main() {
  final duels = <String, (Future<void> Function(AppDriver), String, Map<String, Object?>)>{
    'a duel': ((app) => app.startDuel(), 'duel.finished', {..._after, 'duelId': 'duel-1'}),
    'a team duel': (
      (app) => app.startTeamDuel(),
      'team_duel.finished',
      {..._after, ..._team, 'duelId': 'team-duel-1'},
    ),
  };

  for (final MapEntry(key: what, value: (start, finished, result)) in duels.entries) {
    testWidgets('the result of $what reaches the lobby and the next header', (tester) async {
      final app = await _boot(tester);
      var asked = 0;
      app.routes['GET /api/users/me'] = (_) => {..._before, 'asked': asked++};
      app.routes['GET /api/users/me/profile'] = (_) => {'user': _before, 'asked': asked++};

      await start(app);
      await app.receive(finished, result);
      await app.back();
      _expectLobby(tester, rating: 508, streak: 3);

      await app.startDuel();
      expect(_inDuel('508'), findsOneWidget);
      expect(_inDuel('468'), findsNothing);
      expect(asked, 0, reason: 'the result has said it');
      await app.close();
    });

    testWidgets('a profile asked for before $what does not bring the old rating back', (tester) async {
      final app = await _boot(tester);
      final late = Completer<Object?>();
      app.routes['GET /api/users/me/profile'] = (_) => late.future;
      await app.tab('Profil');

      await start(app);
      await app.receive(finished, result);
      await app.back();
      late.complete({'user': _before});
      await tester.pump();
      await tester.pump();

      _expectLobby(tester, rating: 508, streak: 3);
      await app.close();
    });

    testWidgets('a result of $what that was never written down changes nothing', (tester) async {
      final app = await _boot(tester);
      await start(app);
      await app.receive(finished, {
        ...result,
        'delta': 0,
        'ratingBefore': 0,
        'ratingAfter': 0,
        'streakDays': 0,
      });
      await app.back();

      _expectLobby(tester, rating: 468, streak: 2);
      await app.close();
    });
  }

  testWidgets('a result that comes during the next duel moves the header, not the board', (tester) async {
    final app = await _boot(tester);
    await app.startDuel();
    await app.receive('duel.finished', {..._after, 'duelId': 'duel-0'});

    expect(find.byType(DuelScreen), findsOneWidget);
    expect(_inDuel('508'), findsOneWidget);
    await app.close();

    await app.boot();
    await app.startTeamDuel();
    await app.receive('team_duel.finished', {..._after, ..._team, 'duelId': 'team-duel-0'});
    expect(tester.widget<TeamDuelScreen>(find.byType(TeamDuelScreen)).me?.rating, 508);
    await app.close();
  });

  testWidgets('a profile opened later is believed', (tester) async {
    final app = await _boot(tester);
    await app.startDuel();
    await app.receive('duel.finished', {..._after, 'duelId': 'duel-1'});
    await app.back();

    app.routes['GET /api/users/me/profile'] = (_) => {
          'user': {..._before, 'rating': 530, 'streakDays': 4},
        };
    await app.tab('Profil');
    await tester.pump();
    await app.back();

    _expectLobby(tester, rating: 530, streak: 4);
    await app.close();
  });
}
