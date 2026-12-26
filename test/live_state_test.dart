import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:word_battle/screens/duel_screen.dart';
import 'package:word_battle/screens/lobby_screen.dart';
import 'package:word_battle/screens/lose_screen.dart';
import 'package:word_battle/screens/matchmaking_screen.dart';
import 'package:word_battle/screens/team_duel_screen.dart';
import 'package:word_battle/screens/team_lose_screen.dart';
import 'package:word_battle/screens/team_queue_screen.dart';

import 'app_driver.dart';

/// What `hello` says the player is in, against what the app shows.
///
/// Duels, teams and searches live in the server's memory, and only changes to
/// them are announced. One that ended while nobody was there to be told stayed
/// on the screen: a board nobody would ever move on, a partner who was no
/// longer one, a search nobody was making.

const _over = "Aloqa yo'qligida jang tugadi";
const _teamLost = 'Aloqa uzilgani uchun jamoa tarqadi';

/// One kind of duel: how it begins, what it is called in `state` and how it ends.
class _Kind {
  const _Kind(this.name, this.start, this.id, this.field, this.board, this.result, this.channel);

  final String name;
  final Future<void> Function(AppDriver app) start;
  final String id;
  final String field;
  final Type board;
  final Type result;
  final String channel;

  Future<void> update(AppDriver app, {String? duelId}) => app.receive('$channel.update', {
        'duelId': duelId ?? id,
        'opponent': friend,
        'partner': partner,
        'opponentOne': friend,
        'opponentTwo': stranger,
        'rated': true,
        'yourTurn': true,
        'turnPlayerId': 1,
        'needLetter': 'e',
        'turnSeconds': 15,
        'timeLeftMs': 9000,
        'chain': [
          {'word': 'resumed', 'mine': false, 'playerId': 2, 'spentMs': 1000},
        ],
      });

  Future<void> finish(AppDriver app, {String? duelId}) => app.receive('$channel.finished', {
        'duelId': duelId ?? id,
        'result': 'lose',
        'partner': partner,
        'opponentOne': friend,
        'opponentTwo': stranger,
      });
}

final _solo = _Kind('a duel', (app) => app.startDuel(), 'duel-1', 'duelId', DuelScreen, LoseScreen, 'duel');
final _pair = _Kind(
  'a 2v2 duel',
  (app) => app.startTeamDuel(),
  'team-duel-1',
  'teamDuelId',
  TeamDuelScreen,
  TeamLoseScreen,
  'team_duel',
);

Map<String, Object?> _team({String state = 'formed', int seconds = 45, Map<String, Object?> other = partner}) => {
      'teamId': 7,
      'members': [other, me],
      'state': state,
      'queuedSince': state == 'queued' ? _ago(seconds) : null,
    };

String _ago(int seconds) => DateTime.now().toUtc().subtract(Duration(seconds: seconds)).toIso8601String();

Future<AppDriver> _boot(WidgetTester tester) async {
  final app = AppDriver(tester);
  await app.boot();
  await app.hello(const {});
  return app;
}

void main() {
  for (final kind in [_solo, _pair]) {
    group(kind.name, () {
      Future<AppDriver> playing(WidgetTester tester) async {
        final app = await _boot(tester);
        await kind.start(app);
        expect(find.byType(kind.board), findsOneWidget);
        return app;
      }

      testWidgets('the server still has is kept', (tester) async {
        final app = await playing(tester);
        await app.reconnect();

        await app.hello({kind.field: kind.id});
        expect(find.byType(kind.board), findsOneWidget);
        await kind.update(app);

        expect(find.byType(kind.board), findsOneWidget);
        expect(find.text('resume'), findsOneWidget);
        expect(app.sent, isEmpty);
        await app.close();
      });

      testWidgets('gives way to another the server has', (tester) async {
        final app = await playing(tester);
        await app.reconnect();

        await app.hello({kind.field: 'other'});
        await kind.update(app, duelId: 'other');

        expect(find.byType(kind.board), findsOneWidget);
        expect(find.text('resume'), findsOneWidget, reason: 'the old board would have ignored it');
        expect(find.text(_over), findsNothing);
        await kind.finish(app, duelId: 'other');
        expect(find.byType(kind.result), findsOneWidget);
        await app.close();
      });

      testWidgets('nobody has any more is closed, and said to be over', (tester) async {
        final app = await playing(tester);
        final asked = <String>[];
        app.routes['GET /api/users/me/profile'] = (_) {
          asked.add('profile');
          return {'user': me};
        };
        app.routes['GET /api/matches'] = (_) {
          asked.add('matches');
          return const [];
        };
        await app.reconnect();

        await app.hello(const {});
        for (var i = 0; i < 5; i++) {
          await tester.pump();
        }

        expect(find.byType(kind.board), findsNothing);
        expect(find.byType(LobbyScreen), findsOneWidget);
        expect(find.text(_over), findsOneWidget);
        expect(asked, ['profile', 'matches']);
        expect(app.sent, isEmpty, reason: 'there is nothing left to forfeit');
        await app.close();
      });

      testWidgets('waits for a result that is on its way', (tester) async {
        final app = await playing(tester);
        await app.reconnect();

        await app.hello({'missedResult': true});
        await tester.pump(const Duration(seconds: 3));
        expect(find.byType(kind.board), findsOneWidget);

        await kind.finish(app);
        expect(find.byType(kind.result), findsOneWidget);
        await tester.pump(const Duration(seconds: 12));
        expect(find.byType(kind.result), findsOneWidget);
        expect(find.text(_over), findsNothing);
        await app.close();
      });

      testWidgets('does not wait for one for ever', (tester) async {
        final app = await playing(tester);
        await app.reconnect();

        await app.hello({'missedResult': true});
        await tester.pump(const Duration(seconds: 11));

        expect(find.byType(LobbyScreen), findsOneWidget);
        expect(find.text(_over), findsOneWidget);
        await app.close();
      });

      testWidgets('that began while the last result was waited for is not closed for it', (tester) async {
        final app = await playing(tester);
        await app.reconnect();
        await app.hello({'missedResult': true});
        await kind.finish(app);
        await kind.start(app);

        await tester.pump(const Duration(seconds: 12));

        expect(find.byType(kind.board), findsOneWidget);
        await app.close();
      });

      testWidgets('is built from nothing on a phone that has just been opened', (tester) async {
        final app = AppDriver(tester);
        await app.boot();

        await app.hello({kind.field: kind.id});
        await kind.update(app);

        expect(find.byType(kind.board), findsOneWidget);
        await app.close();
      });

      testWidgets('given up without the server hearing of it is given up again', (tester) async {
        final app = await playing(tester);
        app.channel.die();
        await tester.pump();
        await app.back();
        await tester.pump(const Duration(milliseconds: 400));
        await app.tap("Ha, taslim bo'lish");
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(LobbyScreen), findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
        expect(app.sent, isEmpty);

        await app.hello({kind.field: kind.id});
        await kind.update(app);

        expect(app.sent, ['${kind.channel}.forfeit']);
        expect(find.byType(LobbyScreen), findsOneWidget);
        await app.close();
      });

      testWidgets('is left on the screen by a server that does not say', (tester) async {
        final app = await playing(tester);
        await app.reconnect();

        await app.hello();
        await tester.pump(const Duration(seconds: 12));

        expect(find.byType(kind.board), findsOneWidget);
        expect(find.text(_over), findsNothing);
        await kind.finish(app);
        expect(find.byType(kind.result), findsOneWidget);
        await app.close();
      });
    });
  }

  group('a team', () {
    Future<AppDriver> teamed(WidgetTester tester) async {
      final app = await _boot(tester);
      await app.receive('team.formed', {'teamId': 7, 'partner': partner});
      expect(find.text('sardor_b bilan jamoa tayyor'), findsOneWidget);
      return app;
    }

    testWidgets('that no longer exists goes, with its search', (tester) async {
      final app = await teamed(tester);
      await app.tap('Navbat');
      expect(find.byType(TeamQueueScreen), findsOneWidget);
      await app.reconnect();

      await app.hello(const {});

      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(find.text('sardor_b bilan jamoa tayyor'), findsNothing);
      expect(find.text(_teamLost), findsOneWidget);
      expect(app.sent, isEmpty);
      await app.close();
    });

    testWidgets('is kept on a server that does not say', (tester) async {
      final app = await teamed(tester);
      await app.reconnect();

      await app.hello();

      expect(find.text('sardor_b bilan jamoa tayyor'), findsOneWidget);
      await app.close();
    });

    testWidgets('a phone that has just been opened does not know of is shown', (tester) async {
      final app = AppDriver(tester);
      await app.boot();

      await app.hello({'team': _team()});

      expect(find.text('sardor_b bilan jamoa tayyor'), findsOneWidget);
      expect(app.sent, isEmpty);
      await app.close();
    });

    testWidgets('that is another one is the one shown', (tester) async {
      final app = await teamed(tester);
      await app.reconnect();

      await app.hello({'team': _team(other: stranger)});

      expect(find.text('dilnoza bilan jamoa tayyor'), findsOneWidget);
      await app.close();
    });

    testWidgets('that is searching takes the player along', (tester) async {
      final app = AppDriver(tester);
      await app.boot();

      await app.hello({'team': _team(state: 'queued')});

      expect(find.byType(TeamQueueScreen), findsOneWidget);
      expect(find.text('0:45'), findsOneWidget);
      expect(app.sent, isEmpty, reason: 'the team is in the queue already');
      await app.close();
    });

    testWidgets('whose search has been left without the server hearing of it leaves it again', (tester) async {
      final app = await teamed(tester);
      await app.tap('Navbat');
      app.channel.die();
      await tester.pump();
      await app.back();
      expect(find.byType(LobbyScreen), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));

      await app.hello({'team': _team(state: 'queued')});

      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(app.sent, ['team.queue.leave']);
      await app.close();
    });

    testWidgets('called off without the server hearing of it is called off again', (tester) async {
      final app = await teamed(tester);
      app.channel.die();
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Jamoani bekor qilish'));
      await tester.pump(const Duration(seconds: 1));

      await app.hello({'team': _team()});

      expect(app.sent, ['team.cancel']);
      expect(find.text('sardor_b bilan jamoa tayyor'), findsNothing);
      await app.close();
    });

    // Whoever lost the connection is told in the words their partner is.
    testWidgets('is not said to have broken up over the partner to the one who dropped', (tester) async {
      final app = await teamed(tester);
      await app.reconnect();
      await app.hello({'team': _team()});

      await app.receive('team.disbanded', {'teamId': 7, 'reason': 'disconnected'});

      expect(find.text('sardor_b bilan jamoa tayyor'), findsNothing);
      expect(find.text(_teamLost), findsOneWidget);
      expect(find.textContaining('sardor_b'), findsNothing);
      await app.close();
    });

    testWidgets('is said to have broken up only once', (tester) async {
      final app = await teamed(tester);
      await app.reconnect();
      await app.hello(const {});
      await app.tap(_teamLost);

      await app.receive('team.disbanded', {'teamId': 7, 'reason': 'disconnected'});

      expect(find.text(_teamLost), findsNothing);
      expect(find.textContaining('Sherigingiz'), findsNothing);
      await app.close();
    });

    testWidgets('that loses the partner is said to have', (tester) async {
      final app = await teamed(tester);
      await tester.pump(const Duration(seconds: 6));

      await app.receive('team.disbanded', {'teamId': 7, 'reason': 'disconnected'});

      expect(find.text('sardor_b aloqadan uzildi — jamoa tarqadi'), findsOneWidget);
      await app.close();
    });
  });

  group('a search', () {
    testWidgets('the server has lost is asked for again', (tester) async {
      final app = await _boot(tester);
      await app.tap('JANG BOSHLASH');
      await app.reconnect();

      await app.hello(const {});

      expect(find.byType(MatchmakingScreen), findsOneWidget);
      expect(app.sent, ['queue.join']);
      await app.close();
    });

    testWidgets('the server still has goes on, by its clock', (tester) async {
      final app = await _boot(tester);
      await app.tap('JANG BOSHLASH');
      await app.reconnect();

      await app.hello({'queue': {'since': _ago(45)}});

      expect(find.byType(MatchmakingScreen), findsOneWidget);
      expect(find.text('0:45'), findsOneWidget);
      expect(app.sent, isEmpty);
      await app.close();
    });

    testWidgets('a phone that has just been opened does not know of is shown', (tester) async {
      final app = AppDriver(tester);
      await app.boot();

      await app.hello({'queue': {'since': _ago(45)}});

      expect(find.byType(MatchmakingScreen), findsOneWidget);
      expect(find.text('0:45'), findsOneWidget);
      await app.close();
    });

    testWidgets('left without the server hearing of it is left again', (tester) async {
      final app = await _boot(tester);
      await app.tap('JANG BOSHLASH');
      app.channel.die();
      await tester.pump();
      await app.back();
      await tester.pump(const Duration(seconds: 1));

      await app.hello({'queue': {'since': _ago(5)}});

      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(app.sent, ['queue.leave']);
      await app.close();
    });

    testWidgets('overtaken by a duel is not asked for again', (tester) async {
      final app = await _boot(tester);
      await app.tap('JANG BOSHLASH');
      await app.reconnect();

      await app.hello({'duelId': 'duel-1'});
      expect(app.sent, isEmpty);
      await _solo.update(app);

      expect(find.byType(DuelScreen), findsOneWidget);
      await app.close();
    });

    testWidgets('is not begun for a player who is not looking', (tester) async {
      final app = await _boot(tester);
      await app.tap('JANG BOSHLASH');
      await app.lifecycle(AppLifecycleState.paused);
      await app.reconnect();

      await app.hello(const {});
      expect(app.sent, isEmpty);

      await app.lifecycle(AppLifecycleState.resumed);
      expect(app.sent, ['queue.join']);
      await app.close();
    });

    testWidgets('tells the server when nobody is looking, and when somebody is again', (tester) async {
      final app = await _boot(tester);
      app.channel.sent.clear();

      // The notification shade, which is not leaving.
      await app.lifecycle(AppLifecycleState.inactive);
      expect(app.pings, isEmpty);

      await app.lifecycle(AppLifecycleState.hidden);
      await app.lifecycle(AppLifecycleState.paused);
      expect(app.pings, [
        {'away': true},
      ]);

      await app.lifecycle(AppLifecycleState.hidden);
      await app.lifecycle(AppLifecycleState.inactive);
      await app.lifecycle(AppLifecycleState.resumed);
      expect(app.pings, [
        {'away': true},
        <String, Object?>{},
      ]);
      await app.close();
    });

    testWidgets('is asked for again on a server that does not say', (tester) async {
      final app = await _boot(tester);
      await app.tap('JANG BOSHLASH');
      await app.reconnect();

      await app.hello();

      expect(find.byType(MatchmakingScreen), findsOneWidget);
      expect(app.sent, ['queue.join']);
      await app.close();
    });
  });

  // The screen used to go on turning over a search nobody had begun.
  group('a search the server refuses', () {
    testWidgets('is left when there is no team for it any more', (tester) async {
      final app = await _boot(tester);
      await app.receive('team.formed', {'teamId': 7, 'partner': partner});
      await app.tap('Navbat');

      await app.receive('error', {'code': 'no_team', 'message': 'Avval jamoa tuzish kerak'});

      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(find.text('Avval jamoa tuzish kerak'), findsOneWidget);
      expect(find.text('Navbat'), findsNothing, reason: 'nor is there a team');
      expect(app.sent, ['team.queue.join']);
      await app.close();
    });

    testWidgets('is left when the partner is in a duel, and the team stays', (tester) async {
      final app = await _boot(tester);
      await app.receive('team.formed', {'teamId': 7, 'partner': partner});
      await app.tap('Navbat');

      await app.receive('error', {'code': 'already_in_duel', 'message': 'Jamoangizdan biri allaqachon jangda'});

      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(find.text('Jamoangizdan biri allaqachon jangda'), findsOneWidget);
      expect(find.text('Navbat'), findsOneWidget);
      await app.close();
    });

    testWidgets('is not confused with an error of something else', (tester) async {
      final app = await _boot(tester);
      await app.receive('team.formed', {'teamId': 7, 'partner': partner});
      await app.tap('Navbat');
      await app.receive('team.queue.joined', {'since': _ago(0)});

      await app.receive('error', {'code': 'too_many_frames', 'message': 'Biroz kuting'});

      expect(find.byType(TeamQueueScreen), findsOneWidget);
      await app.close();
    });
  });
}
