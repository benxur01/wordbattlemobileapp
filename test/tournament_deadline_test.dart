import 'package:flutter_test/flutter_test.dart';

import 'package:word_battle/screens/duel_screen.dart';
import 'package:word_battle/screens/lobby_screen.dart';
import 'package:word_battle/screens/tournament_bracket_screen.dart';
import 'package:word_battle/screens/tournament_invite_screen.dart';
import 'package:word_battle/utils/match_format.dart';

import 'app_driver.dart';

/// A tournament match waits for so long, and then the server decides it itself.

Map<String, Object?> _match({int id = 41, int round = 1, Object? deadline}) => {
      'tournamentMatchId': id,
      'tournamentId': 7,
      'tournamentName': 'Kuz kubogi',
      'round': round,
      'totalRounds': 2,
      'opponent': friend,
      'deadline': ?deadline,
    };

Map<String, Object?> _walkover({bool advanced = true}) => {
      'match': {..._match(), 'walkover': true},
      'winnerUserId': advanced ? 1 : 2,
      'advanced': advanced,
      'reason': 'no_show',
      'message': advanced ? _through : _out,
    };

const _through = 'Raqibingiz jangga kelmadi — siz keyingi bosqichga chiqdingiz';
const _out = 'Siz jangga kelmadingiz — keyingi bosqichga raqib tomon chiqdi';

/// The last second of today.
DateTime get _tonight {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day, 23, 59, 59);
}

Map<String, Object?> _bracket({
  Map<String, Object?> first = const {'status': 'ready'},
  Map<String, Object?> last = const {'status': 'pending'},
  String status = 'in_progress',
}) =>
    {
      'id': 7,
      'name': 'Kuz kubogi',
      'size': 4,
      'status': status,
      'totalRounds': 2,
      'rounds': [
        {
          'round': 1,
          'matches': [
            {'slot': 0, 'id': 41, 'playerOne': me, 'playerTwo': friend, ...first},
            {'slot': 1, 'id': 42, 'playerOne': partner, 'playerTwo': stranger, 'status': 'done', 'winnerUserId': 4},
          ],
        },
        {
          'round': 2,
          'matches': [
            {'slot': 0, 'id': 43, 'playerTwo': stranger, ...last},
          ],
        },
      ],
    };

Future<AppDriver> _boot(WidgetTester tester) async {
  final app = AppDriver(tester);
  await app.boot();
  await app.hello(const {});
  return app;
}

Future<void> _openBracket(AppDriver app) async {
  await app.openLink('https://wordbattle.uz/t/7');
  await app.tester.pump();
  expect(find.byType(TournamentBracketScreen), findsOneWidget);
}

void main() {
  group('the time a match waits until', () {
    final now = DateTime(2026, 12, 27, 14, 5);
    for (final (at, label) in [
      (DateTime(2026, 12, 27, 19, 45), 'bugun 19:45 gacha'),
      (DateTime(2026, 12, 28, 0, 5), 'ertaga 00:05 gacha'),
      (DateTime(2027, 1, 3, 9, 0), '3-yanvar 09:00 gacha'),
      (DateTime(2026, 12, 27, 14, 4), 'muddati tugadi'),
    ]) {
      test(label, () => expect(MatchFormat.deadline(at.toUtc(), now: now), label));
    }
  });

  testWidgets('a match that is ready says until when', (tester) async {
    final app = await _boot(tester);

    await app.receive('tournament.match_ready', _match(deadline: _tonight.toUtc().toIso8601String()));

    expect(find.text('bugun 23:59 gacha'), findsOneWidget);
    expect(find.text('Boshlash'), findsOneWidget);
    await app.close();
  });

  testWidgets('a match without a deadline says nothing of one', (tester) async {
    final app = await _boot(tester);
    app.routes['GET /api/tournaments/7'] = (_) => _bracket();

    await app.receive('tournament.match_ready', _match());

    expect(find.text('Boshlash'), findsOneWidget);
    expect(find.textContaining('gacha'), findsNothing);
    await _openBracket(app);
    expect(find.textContaining('gacha'), findsNothing);
    expect(find.text("o'yinsiz"), findsNothing);
    expect(find.text('ANIQLANMAGAN'), findsOneWidget);
    await app.close();
  });

  testWidgets('the bracket says it of the matches that wait', (tester) async {
    final app = await _boot(tester);
    app.routes['GET /api/tournaments/7'] =
        (_) => _bracket(first: {'status': 'ready', 'deadline': _tonight.toUtc().toIso8601String()});

    await _openBracket(app);

    expect(find.text('bugun 23:59 gacha'), findsOneWidget);
    await app.close();
  });

  testWidgets('the bracket marks what was decided without a duel', (tester) async {
    final app = await _boot(tester);
    app.routes['GET /api/tournaments/7'] =
        (_) => _bracket(first: {'status': 'done', 'winnerUserId': 1, 'walkover': true});

    await _openBracket(app);

    expect(find.text("o'yinsiz"), findsOneWidget);
    await app.close();
  });

  testWidgets('a tournament that ended with nobody left says so', (tester) async {
    final app = await _boot(tester);
    app.routes['GET /api/tournaments/7'] = (_) => _bracket(
          status: 'completed',
          first: {'status': 'done', 'winnerUserId': 1},
          last: {'playerOne': me, 'status': 'done', 'walkover': true},
        );

    await _openBracket(app);

    expect(find.text("G'olib aniqlanmadi"), findsOneWidget);
    expect(find.text('ANIQLANMAGAN'), findsNothing);
    expect(find.text('final tugagach'), findsNothing);
    await app.close();
  });

  for (final (code, message) in [
    ('opponent_offline', "Aziza hozir onlayn emas. Kelganingiz belgilab qo'yildi — jang ertaga 19:45 gacha kutadi."),
    ('duel_unavailable', "Aziza hozir boshqa jangda. Kelganingiz belgilab qo'yildi — jang ertaga 19:45 gacha kutadi."),
  ]) {
    testWidgets('$code is shown as it is, and the button can be pressed again', (tester) async {
      final app = await _boot(tester);
      await app.receive('tournament.match_ready', _match());

      for (var press = 1; press <= 2; press++) {
        await app.tap('Boshlash');
        await app.receive('error', {'code': code, 'message': message});
        expect(find.text(message), findsOneWidget);
        expect(find.text('Boshlash'), findsOneWidget);
        expect(app.sent, hasLength(press));
        await app.tap(message);
      }
      await app.close();
    });
  }

  group('a match decided without a duel', () {
    testWidgets('is told once, and takes its button away', (tester) async {
      final app = await _boot(tester);
      await app.receive('tournament.match_ready', _match());

      await app.receive('tournament.match_walkover', _walkover());
      expect(find.text(_through), findsOneWidget);
      expect(find.text('Boshlash'), findsNothing);
      await app.tap(_through);

      await app.reconnect();
      await app.hello(const {});
      await app.receive('tournament.match_walkover', _walkover());
      expect(find.text(_through), findsNothing);
      await app.close();
    });

    testWidgets('can be the answer to the start', (tester) async {
      final app = await _boot(tester);
      await app.receive('tournament.match_ready', _match());
      await app.tap('Boshlash');

      await app.receive('tournament.match_walkover', _walkover(advanced: false));
      await app.tap(_out);
      await app.receive('error', {'code': 'too_many_frames', 'message': 'Biroz kuting'});

      expect(find.text('Boshlash'), findsNothing, reason: 'there is no match to go back to');
      await app.close();
    });

    testWidgets('leaves the match of the next round alone', (tester) async {
      final app = await _boot(tester);
      await app.receive('tournament.match_walkover', _walkover());
      await app.receive('tournament.match_ready', _match(id: 43, round: 2));
      await app.tap(_through);

      await app.receive('tournament.match_walkover', _walkover());

      expect(find.text('Boshlash'), findsOneWidget);
      await app.close();
    });

    testWidgets('is read again on an open bracket', (tester) async {
      final app = await _boot(tester);
      app.routes['GET /api/tournaments/7'] = (_) => _bracket();
      await _openBracket(app);
      app.routes['GET /api/tournaments/7'] =
          (_) => _bracket(first: {'status': 'done', 'winnerUserId': 1, 'walkover': true});

      await app.receive('tournament.match_walkover', _walkover());
      await tester.pump();

      expect(find.text("o'yinsiz"), findsOneWidget);
      expect(find.text(_through), findsOneWidget);
      await app.close();
    });

    testWidgets('waits for the end of a duel to be told, and for the last news to be read', (tester) async {
      final app = await _boot(tester);
      await app.startDuel();
      await app.receive('tournament.match_walkover', _walkover());
      await app.receive('tournament.removed', {'tournamentId': 9, 'name': 'Bahor', 'message': 'Taklif qaytarib olindi'});
      expect(find.byType(DuelScreen), findsOneWidget);
      expect(find.text(_through), findsNothing);

      await app.receive('duel.finished', {'duelId': 'duel-1', 'result': 'lose'});
      await app.tap('Bosh sahifaga');
      expect(find.text(_through), findsOneWidget);
      expect(find.text('Taklif qaytarib olindi'), findsNothing);
      await app.tap(_through);
      expect(find.text('Taklif qaytarib olindi'), findsOneWidget);
      await app.close();
    });
  });

  group('a seat taken back', () {
    const removed = {'tournamentId': 7, 'name': 'Kuz kubogi', 'message': '«Kuz kubogi» turniriga taklif qaytarib olindi'};
    const invite = {'tournamentId': 7, 'name': 'Kuz kubogi', 'size': 4, 'status': 'invited', 'organizer': friend};

    testWidgets('takes the invite with it', (tester) async {
      final app = await _boot(tester);
      await app.receive('tournament.invite', invite);
      expect(find.text('Kuz kubogi'), findsOneWidget);

      await app.receive('tournament.removed', removed);

      expect(find.text('Kuz kubogi'), findsNothing);
      expect(find.text('«Kuz kubogi» turniriga taklif qaytarib olindi'), findsOneWidget);
      await app.close();
    });

    testWidgets('closes the invite the player is reading', (tester) async {
      final app = await _boot(tester);
      await app.receive('tournament.invite', invite);
      await app.tap('Kuz kubogi');
      expect(find.byType(TournamentInviteScreen), findsOneWidget);

      await app.receive('tournament.removed', removed);

      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(find.text('«Kuz kubogi» turniriga taklif qaytarib olindi'), findsOneWidget);
      expect(app.sent, isEmpty);
      await app.close();
    });

    testWidgets('leaves another tournament alone', (tester) async {
      final app = await _boot(tester);
      await app.receive('tournament.invite', invite);
      await app.receive('tournament.match_ready', {..._match(), 'tournamentId': 8});

      await app.receive('tournament.removed', {...removed, 'tournamentId': 9});

      expect(find.text('Kuz kubogi'), findsOneWidget);
      await app.close();
    });
  });
}
