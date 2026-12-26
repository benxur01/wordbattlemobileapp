import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart' show Icons;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:word_battle/screens/duel_screen.dart';
import 'package:word_battle/screens/lobby_screen.dart';
import 'package:word_battle/screens/lose_screen.dart';
import 'package:word_battle/screens/win_screen.dart';

import 'app_driver.dart';

/// "Boshlash", the only way into a tournament match.
///
/// The button goes as soon as it is tapped, and the server offers a match once
/// per connection. So one that would not start — the opponent still finishing
/// another duel, say — used to take the player out of the tournament until they
/// restarted the app.

Future<AppDriver> _ready(WidgetTester tester) async {
  final app = AppDriver(tester);
  await app.boot();
  await app.receive('tournament.match_ready', {
    'tournamentMatchId': 31,
    'tournamentId': 7,
    'tournamentName': 'Kuz kubogi',
    'round': 1,
    'totalRounds': 2,
    'opponent': friend,
  });
  expect(find.text('Boshlash'), findsOneWidget);
  return app;
}

/// The bracket as the server draws it, by the status of the match on offer.
Map<String, Object?> _bracket(String status) => {
      'id': 7,
      'name': 'Kuz kubogi',
      'size': 4,
      'status': 'in_progress',
      'totalRounds': 2,
      'rounds': [
        {
          'round': 1,
          'matches': [
            {'slot': 0, 'id': 31, 'playerOne': me, 'playerTwo': friend, 'status': status},
            {'slot': 1, 'id': 32, 'playerOne': partner, 'playerTwo': stranger, 'status': 'done', 'winnerUserId': 4},
          ],
        },
        {
          'round': 2,
          'matches': [
            {'slot': 0, 'id': 33, 'playerTwo': stranger, 'status': 'pending'},
          ],
        },
      ],
    };

/// The bracket has moved, as the server says it: by its number alone.
Future<void> _moved(AppDriver app, {int id = 7}) async {
  await app.receive('tournament.bracket_update', {'tournamentId': id});
  await app.tester.pump();
}

Future<void> _finish(AppDriver app, {bool won = false}) =>
    app.receive('duel.finished', {'duelId': 'duel-1', 'result': won ? 'win' : 'lose'});

Future<void> _start(AppDriver app) async {
  await app.tap('Boshlash');
  expect(app.sent, ['tournament.match_start']);
  expect(find.text('Boshlash'), findsNothing, reason: 'one tap is enough');
}

void main() {
  for (final code in ['duel_unavailable', 'frame_failed', 'too_many_frames', null]) {
    testWidgets('comes back when the start is refused with ${code ?? 'no code'}', (tester) async {
      final app = await _ready(tester);
      await _start(app);

      await app.receive('error', {'code': ?code, 'message': 'Jang boshlanmadi'});

      expect(find.text('Jang boshlanmadi'), findsOneWidget);
      expect(find.text('Boshlash'), findsOneWidget);
      await app.close();
    });
  }

  for (final code in ['match_not_ready', 'match_not_found', 'not_your_match', 'tournament_cancelled']) {
    testWidgets('stays away when the match itself is gone: $code', (tester) async {
      final app = await _ready(tester);
      await _start(app);

      await app.receive('error', {'code': code, 'message': 'Jang hali tayyor emas'});

      expect(find.text('Jang hali tayyor emas'), findsOneWidget);
      expect(find.text('Boshlash'), findsNothing);
      await app.close();
    });
  }

  testWidgets('stays, and says why, when the tap never left the phone', (tester) async {
    final app = await _ready(tester);
    app.channel.die();
    await tester.pump();

    await app.tap('Boshlash');

    expect(app.sent, isEmpty);
    expect(find.text("Aloqa yo'q — jang boshlanmadi"), findsOneWidget);
    expect(find.text('Boshlash'), findsOneWidget);
    await app.close();
  });

  testWidgets('does not come back once the match has started', (tester) async {
    final app = await _ready(tester);
    await _start(app);
    await app.startDuel();
    expect(find.byType(DuelScreen), findsOneWidget);

    await app.receive('error', {'code': 'too_many_frames', 'message': 'Sekinroq'});
    await app.receive('duel.finished', {'duelId': 'duel-1', 'result': 'lose'});
    // The notice lies over the button until it is put away.
    await app.tap('Sekinroq');
    await app.tap('Bosh sahifaga');

    expect(find.byType(LobbyScreen), findsOneWidget);
    expect(find.text('Boshlash'), findsNothing);
    await app.close();
  });

  testWidgets('does not come back for a tournament that is called off meanwhile', (tester) async {
    final app = await _ready(tester);
    await _start(app);

    await app.receive('tournament.cancelled', {'tournamentId': 7, 'name': 'Kuz kubogi'});
    await app.receive('error', {'code': 'frame_failed', 'message': 'Xatolik'});

    expect(find.text('Boshlash'), findsNothing);
    await app.close();
  });

  // Either of the two may press it. `match.found` opens the duel for the other
  // and does not say what it is played for, so their button stayed behind and
  // offered a match that was over.
  group('goes once the opponent has started the match', () {
    testWidgets('as soon as the bracket says that it is being played', (tester) async {
      final app = await _ready(tester);
      app.routes['GET /api/tournaments/7'] = (_) => _bracket('live');
      await app.startDuel();
      await _moved(app);

      await _finish(app);
      await app.tap('Bosh sahifaga');

      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(find.text('Boshlash'), findsNothing);
      await app.close();
    });

    // The news of the start leaves the server before the start is on record.
    testWidgets('or that it has been played, if the first answer came too early', (tester) async {
      final app = await _ready(tester);
      app.routes['GET /api/tournaments/7'] = (_) => _bracket('ready');
      await app.startDuel();
      await _moved(app);

      app.routes['GET /api/tournaments/7'] = (_) => _bracket('done');
      await _moved(app);
      await _finish(app);
      await app.tap('Bosh sahifaga');

      expect(find.text('Boshlash'), findsNothing);
      await app.close();
    });

    testWidgets('even when all the player hears of it is the result', (tester) async {
      final app = await _ready(tester);
      await app.startDuel();
      app.routes['GET /api/tournaments/7'] = (_) => _bracket('done');

      await _finish(app);
      await tester.pump();
      await app.tap('Bosh sahifaga');

      expect(find.text('Boshlash'), findsNothing);
      await app.close();
    });

    testWidgets('or it was decided without a duel', (tester) async {
      final app = await _ready(tester);
      app.routes['GET /api/tournaments/7'] = (_) => _bracket('done');

      await _moved(app);

      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(find.text('Boshlash'), findsNothing);
      await app.close();
    });
  });

  group('stays for a match that is still to be played', () {
    // The next round is offered before the result of this one is known.
    testWidgets('the final, once the semi-final is won', (tester) async {
      final app = await _ready(tester);
      expect(find.textContaining('YARIM FINAL'), findsOneWidget);
      app.routes['GET /api/tournaments/7'] = (_) => _bracket('live');
      await app.startDuel();
      await _moved(app);

      // And before either is on record: the final still says that it is pending.
      await app.receive('tournament.match_ready', {
        'tournamentMatchId': 33,
        'tournamentId': 7,
        'tournamentName': 'Kuz kubogi',
        'round': 2,
        'totalRounds': 2,
        'opponent': stranger,
      });
      await _moved(app);
      await _finish(app, won: true);
      expect(find.byType(WinScreen), findsOneWidget);
      await app.back();

      expect(find.text('Boshlash'), findsOneWidget);
      expect(find.textContaining('YARIM FINAL'), findsNothing);
      await app.close();
    });

    testWidgets('an answer from before it was offered again does not take it', (tester) async {
      final app = await _ready(tester);
      final answer = Completer<Object?>();
      app.routes['GET /api/tournaments/7'] = (_) => answer.future;
      await app.startDuel();
      await _moved(app);

      // The server went down in the middle of the duel, and offers it anew.
      app.routes['GET /api/tournaments/7'] = (_) => _bracket('ready');
      await app.receive('duel.aborted', {'message': 'Server yangilanmoqda'});
      await app.receive('tournament.match_ready', {
        'tournamentMatchId': 31,
        'tournamentId': 7,
        'tournamentName': 'Kuz kubogi',
        'round': 1,
        'totalRounds': 2,
        'opponent': friend,
      });
      answer.complete(_bracket('live'));
      await tester.pump();
      await tester.pump();

      expect(find.text('Boshlash'), findsOneWidget);
      await app.close();
    });

    testWidgets('whatever other duel the two of them play first', (tester) async {
      final app = await _ready(tester);
      app.routes['GET /api/tournaments/7'] = (_) => _bracket('ready');

      await app.startDuel(rated: false);
      await _finish(app);
      await tester.pump();
      expect(find.byType(LoseScreen), findsOneWidget);
      await app.tap('Bosh sahifaga');

      expect(find.text('Boshlash'), findsOneWidget);
      await app.close();
    });

    testWidgets('whatever happens in another tournament', (tester) async {
      final app = await _ready(tester);
      app.routes['GET /api/tournaments/7'] = (_) => _bracket('live');

      await _moved(app, id: 8);

      expect(find.text('Boshlash'), findsOneWidget);
      await app.close();
    });

    testWidgets('when the bracket cannot be read, and without a word', (tester) async {
      final app = await _ready(tester);
      app.routes['GET /api/tournaments/7'] = (_) => http.Response(
            jsonEncode({'code': 'server_error', 'message': 'Server xatosi'}),
            500,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );

      await _moved(app);

      expect(find.text('Boshlash'), findsOneWidget);
      expect(find.byIcon(Icons.error_rounded), findsNothing);
      await app.close();
    });
  });
}
