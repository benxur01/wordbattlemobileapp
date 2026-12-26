import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:word_battle/screens/duel_screen.dart';
import 'package:word_battle/screens/incoming_screen.dart';
import 'package:word_battle/screens/lobby_screen.dart';
import 'package:word_battle/screens/matchmaking_screen.dart';
import 'package:word_battle/screens/team_incoming_screen.dart';
import 'package:word_battle/screens/team_queue_screen.dart';
import 'package:word_battle/screens/tournament_bracket_screen.dart';

import 'app_driver.dart';

/// An invite that comes up over a search, and the search it gives back.
///
/// The server does not stop a search for an invite. The app used to: whatever
/// became of the invite, the player ended up in the lobby, still queued as far
/// as the server knew, and the next thing they saw was a rated duel opening on
/// them there. The search is theirs to go back to now, with the time they have
/// already waited, and is left out loud when they go anywhere else.

/// A search as the app shows it and as the server hears of it.
class _Search {
  const _Search(this.name, this.queue, this.screen);

  final String name;

  /// What its frames begin with.
  final String queue;
  final Type screen;

  String get join => '$queue.join';
  String get leave => '$queue.leave';
}

const _solo = _Search('a 1v1 search', 'queue', MatchmakingScreen);
const _team = _Search('a 2v2 search', 'team.queue', TeamQueueScreen);

class _Invite {
  const _Invite(this.name, this.channel, this.screen);

  final String name;
  final String channel;
  final Type screen;
}

const _duel = _Invite('a challenge', 'invite', IncomingScreen);
const _teaming = _Invite('a team invite', 'team_invite', TeamIncomingScreen);

/// Searching for [waited] already, by the server's clock.
Future<AppDriver> _searching(
  WidgetTester tester,
  _Search search, {
  Duration waited = const Duration(seconds: 45),
}) async {
  final app = AppDriver(tester);
  await app.boot();
  if (search == _team) await app.receive('team.formed', {'teamId': 't', 'partner': partner});
  await app.tap(search == _team ? 'Navbat' : 'JANG BOSHLASH');
  await app.receive('${search.queue}.joined', {'since': DateTime.now().toUtc().subtract(waited).toIso8601String()});
  expect(find.byType(search.screen), findsOneWidget);
  expect(app.sent, [search.join]);
  app.channel.sent.clear();
  return app;
}

Future<void> _invited(AppDriver app, _Invite invite, {int seconds = 12}) async {
  await app.receive('${invite.channel}.incoming', {'inviteId': 'i-1', 'from': friend, 'expiresInSeconds': seconds});
  expect(find.byType(invite.screen), findsOneWidget);
}

void main() {
  // The server takes no team invite for a player who already has a team, so a
  // 2v2 search can only be interrupted by a challenge.
  for (final (search, invite) in [(_solo, _duel), (_solo, _teaming), (_team, _duel)]) {
    group('${invite.name} over ${search.name}', () {
      final endings = <String, Future<void> Function(AppDriver app)>{
        'declined': (app) => app.tap('Hozir emas'),
        'taken back': (app) => app.receive('${invite.channel}.declined', {'inviteId': 'i-1'}),
        'expired': (app) => app.receive('${invite.channel}.expired', {'inviteId': 'i-1'}),
      };
      for (final MapEntry(key: how, value: end) in endings.entries) {
        testWidgets('$how, gives the search back with its clock', (tester) async {
          final app = await _searching(tester, search);
          await _invited(app, invite);

          await end(app);

          expect(find.byType(search.screen), findsOneWidget);
          expect(find.text('0:45'), findsOneWidget);
          expect(app.sent, contains(search.join), reason: 'the place may have been lost under the invite');
          expect(app.sent, isNot(contains(search.leave)));
          await app.close();
        });
      }

      testWidgets('run out by the clock of the app itself, gives it back too', (tester) async {
        final app = await _searching(tester, search);
        await _invited(app, invite, seconds: 0);

        await tester.pump(const Duration(milliseconds: 100));

        expect(find.byType(search.screen), findsOneWidget);
        expect(find.text('0:45'), findsOneWidget);
        expect(app.sent, [search.join]);
        await app.close();
      });

      testWidgets('answered too late, gives it back when its time is up', (tester) async {
        final app = await _searching(tester, search);
        await _invited(app, invite);

        await app.tap('Qabul qilish');
        await app.receive('error', {'code': 'invite_gone', 'message': 'Chaqiruv topilmadi yoki eskirgan'});
        await app.receive('${invite.channel}.expired', {'inviteId': 'i-1'});

        expect(find.byType(search.screen), findsOneWidget);
        await app.close();
      });

      testWidgets('is left for the background like the search itself, and the place claimed after', (tester) async {
        final app = await _searching(tester, search);
        await _invited(app, invite);

        await app.lifecycle(AppLifecycleState.paused);
        expect(app.sent, [search.leave], reason: 'nobody is there to play what the search might find');
        await app.lifecycle(AppLifecycleState.resumed);
        app.channel.sent.clear();

        await app.receive('${invite.channel}.expired', {'inviteId': 'i-1'});
        expect(find.byType(search.screen), findsOneWidget);
        expect(app.sent, [search.join]);
        await app.close();
      });

      testWidgets('over in the background, does not queue a player who is not there', (tester) async {
        final app = await _searching(tester, search);
        await _invited(app, invite);
        await app.lifecycle(AppLifecycleState.paused);
        app.channel.sent.clear();

        await app.receive('${invite.channel}.expired', {'inviteId': 'i-1'});
        expect(app.sent, isEmpty);

        await app.lifecycle(AppLifecycleState.resumed);
        expect(app.sent, [search.join]);
        expect(find.byType(search.screen), findsOneWidget);
        await app.close();
      });

      testWidgets('left for another screen, takes the player out of the queue', (tester) async {
        final app = await _searching(tester, search);
        await _invited(app, invite);

        await app.openLink('https://wordbattle.uz/t/7');

        expect(find.byType(TournamentBracketScreen), findsOneWidget);
        expect(app.sent, [search.leave]);
        await app.close();
      });
    });
  }

  testWidgets('a challenge accepted during a 1v1 search opens the duel, and nothing is left of the search',
      (tester) async {
    final app = await _searching(tester, _solo);
    await _invited(app, _duel);

    await app.tap('Qabul qilish');
    expect(app.sent, ['invite.accept']);
    await app.startDuel();
    // The server takes both players out of its queue itself.
    await app.receive('queue.left');
    expect(find.byType(DuelScreen), findsOneWidget);

    await app.receive('duel.finished', {'duelId': 'duel-1', 'result': 'lose'});
    await app.tap('Bosh sahifaga');
    expect(find.byType(LobbyScreen), findsOneWidget);
    expect(app.sent, ['invite.accept']);
    await app.close();
  });

  testWidgets('a challenge accepted during a 2v2 search takes the team out of its queue', (tester) async {
    final app = await _searching(tester, _team);
    await _invited(app, _duel);

    await app.tap('Qabul qilish');
    await app.startDuel();

    expect(find.byType(DuelScreen), findsOneWidget);
    expect(app.sent, ['invite.accept', 'team.queue.leave'], reason: 'the partner is still searching');
    await app.close();
  });

  testWidgets('a team joined during a 1v1 search ends that search', (tester) async {
    final app = await _searching(tester, _solo);
    await _invited(app, _teaming);

    await app.tap('Qabul qilish');
    await app.receive('team.formed', {'teamId': 't', 'partner': friend});

    expect(find.byType(LobbyScreen), findsOneWidget);
    expect(app.sent, ['team_invite.accept', 'queue.leave']);
    await app.close();
  });

  for (final (what, type) in [
    ('called off by the partner', 'team.queue.left'),
    ('ended with the team', 'team.disbanded'),
  ]) {
    testWidgets('a 2v2 search $what under an invite is not gone back to', (tester) async {
      final app = await _searching(tester, _team);
      await _invited(app, _duel);

      await app.receive(type, {'reason': 'cancelled'});
      await app.back();

      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(app.sent, ['invite.decline'], reason: 'joining again would queue the partner too');
      await app.close();
    });
  }

  testWidgets('one invite over another still finds its way back to the search', (tester) async {
    final app = await _searching(tester, _solo);
    await _invited(app, _teaming);
    await _invited(app, _duel);

    await app.tap('Hozir emas');

    expect(find.byType(MatchmakingScreen), findsOneWidget);
    await app.close();
  });

  testWidgets('an invite over the lobby still ends in the lobby', (tester) async {
    final app = AppDriver(tester);
    await app.boot();
    await _invited(app, _duel);

    await app.tap('Hozir emas');

    expect(find.byType(LobbyScreen), findsOneWidget);
    expect(app.sent, ['invite.decline']);
    await app.close();
  });
}
