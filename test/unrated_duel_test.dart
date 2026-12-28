import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:word_battle/screens/duel_screen.dart';
import 'package:word_battle/screens/history_screen.dart';
import 'package:word_battle/screens/lose_screen.dart';
import 'package:word_battle/screens/profile_screen.dart';
import 'package:word_battle/screens/team_duel_screen.dart';
import 'package:word_battle/screens/team_lose_screen.dart';
import 'package:word_battle/screens/win_screen.dart';
import 'package:word_battle/widgets/player_actions.dart';

import 'app_driver.dart';

/// Duels that count for nothing although a person sits across the board: from
/// the fourth against the same one in a day, and past the other daily limits. `rated` used to be how the app
/// told the bot, so such a person was given the bot's look and power-ups, and
/// could not be reported.

const _bot = {'id': -1, 'nickname': 'Bot', 'displayName': 'Bot', 'initial': 'B', 'rating': 900, 'streakDays': 0};
/// Which of the day's limits it was is not said by the server, nor whose.
const _note = 'Reytingsiz jang: bugungi reytingli janglar chegarasiga yetildi';
const _person = "Reytingsiz jang · reyting o'zgarmadi";
const _practice = "Mashq jangi · reyting o'zgarmadi";

final _report = find.byType(PlayerReportButton);
const _powerUps = ['+10s', "O'tkaz", 'Maslahat', 'Shoshir'];

Map<String, Object?> _match(Map<String, Object?> opponent, {required bool rated}) => {
      'id': 50,
      'opponent': opponent,
      'botOpponent': opponent == _bot,
      'won': false,
      'rated': rated,
      'delta': 0,
      'finishedAt': '2026-01-02T10:00:00Z',
    };

void main() {
  testWidgets('against a person it is a duel with a person', (tester) async {
    final app = AppDriver(tester);
    await app.boot();
    await app.startDuel(rated: false);
    await tester.pump();

    expect(find.byType(DuelScreen), findsOneWidget);
    expect(find.text(_note), findsOneWidget);
    expect(_report, findsOneWidget);
    for (final powerUp in _powerUps) {
      expect(find.text(powerUp), findsNothing);
    }

    await app.receive('duel.finished', {
      'duelId': 'duel-1',
      'result': 'lose',
      'rated': false,
      'ratingDelta': 0,
      'opponentId': 2,
      'opponentIsBot': false,
    });
    expect(find.byType(LoseScreen), findsOneWidget);
    expect(find.text(_person), findsOneWidget);
    expect(find.text(_practice), findsNothing);
    await app.close();
  });

  testWidgets('against the bot it is practice, as before', (tester) async {
    final app = AppDriver(tester);
    await app.boot();
    await app.startDuel(bot: true);
    await tester.pump();

    expect(find.text(_note), findsNothing);
    expect(_report, findsNothing);
    for (final powerUp in _powerUps) {
      expect(find.text(powerUp), findsOneWidget);
    }

    await app.receive('duel.finished', {
      'duelId': 'duel-1',
      'result': 'win',
      'rated': false,
      'ratingDelta': 0,
      'opponentId': -1,
      'opponentIsBot': true,
    });
    expect(find.byType(WinScreen), findsOneWidget);
    expect(find.text(_practice), findsOneWidget);
    await app.close();
  });

  testWidgets('one that counts says nothing of the kind', (tester) async {
    final app = AppDriver(tester);
    await app.boot();
    await app.startDuel();
    await tester.pump();

    expect(find.text(_note), findsNothing);
    expect(_report, findsOneWidget);
    await app.close();
  });

  testWidgets('two against two it is said as well, at the start and at the end', (tester) async {
    final app = AppDriver(tester);
    await app.boot();
    await app.startTeamDuel();
    await tester.pump();
    expect(find.text(_note), findsNothing, reason: 'nothing has said yet that it does not count');

    await app.receive('team_duel.match_found', {
      'duelId': 'team-duel-1',
      'partner': partner,
      'opponentOne': friend,
      'opponentTwo': stranger,
      'rated': false,
      'yourTurn': true,
      'turnPlayerId': 1,
      'needLetter': 'e',
      'turnSeconds': 15,
    });
    await tester.pump();
    expect(find.byType(TeamDuelScreen), findsOneWidget);
    expect(find.text(_note), findsOneWidget);
    expect(_report, findsOneWidget);

    await app.receive('team_duel.finished', {
      'duelId': 'team-duel-1',
      'result': 'lose',
      'rated': false,
      'ratingDelta': 0,
      'partner': partner,
      'opponentOne': friend,
      'opponentTwo': stranger,
    });
    expect(find.byType(TeamLoseScreen), findsOneWidget);
    expect(find.text(_person), findsOneWidget);
    await app.close();
  });

  testWidgets('the history tells one from the other', (tester) async {
    final app = AppDriver(tester);
    app.routes['GET /api/users/me/profile'] = (_) => {'user': me};
    app.routes['GET /api/auth/recovery-email/status'] = (_) => const <String, Object?>{};
    app.routes['GET /api/matches'] = (_) => [
          _match(friend, rated: false),
          _match(_bot, rated: false),
          _match(stranger, rated: true),
        ];
    await app.boot();
    await app.tab('Profil');
    await tester.scrollUntilVisible(
      find.text('Janglar tarixi'),
      200,
      scrollable: find.descendant(of: find.byType(ProfileScreen), matching: find.byType(Scrollable)).first,
    );
    await tester.ensureVisible(find.text('Janglar tarixi'));
    await tester.pump();
    await app.tap('Janglar tarixi');
    await tester.pump();

    expect(find.byType(HistoryScreen), findsOneWidget);
    expect(find.text('Reytingsiz jang'), findsOneWidget);
    expect(find.text('Mashq jangi · reytingsiz'), findsOneWidget);
    await app.close();
  });
}
