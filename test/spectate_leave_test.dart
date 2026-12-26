import 'package:flutter_test/flutter_test.dart';

import 'package:word_battle/screens/duel_screen.dart';
import 'package:word_battle/screens/friends_screen.dart';
import 'package:word_battle/screens/incoming_screen.dart';
import 'package:word_battle/screens/spectate_duel_screen.dart';
import 'package:word_battle/screens/team_duel_screen.dart';
import 'package:word_battle/screens/team_incoming_screen.dart';
import 'package:word_battle/screens/team_queue_screen.dart';
import 'package:word_battle/screens/team_spectate_duel_screen.dart';
import 'package:word_battle/screens/tournament_bracket_screen.dart';

import 'app_driver.dart';

/// Leaving a duel that is being watched.
///
/// The server sends the board to whoever is watching after every move, until it
/// is told that they have gone. Only the screen's own way out used to tell it.
/// A player taken off it by a link, an invite or a duel of their own went on
/// being counted, and the next move of the duel they had left put its board back
/// over whatever they were doing: over their own duel, with the clock running.

class _Watch {
  const _Watch(this.name, this.channel, this.screen, this.state);

  final String name;

  /// What its frames begin with.
  final String channel;
  final Type screen;
  final Map<String, Object?> state;

  String get move => '$channel.spectate_state';
  String get end => '$channel.spectate_ended';
}

const _duel = _Watch('a duel', 'duel', SpectateDuelScreen, {
  'duelId': 'watched',
  'playerOne': friend,
  'playerTwo': stranger,
  'turnPlayerId': 2,
  'needLetter': 'a',
  'timeLeftMs': 15000,
  'turnSeconds': 15,
});

const _teamDuel = _Watch('a 2v2 duel', 'team_duel', TeamSpectateDuelScreen, {
  'duelId': 'watched',
  'teamAOne': friend,
  'teamATwo': {'id': 5, 'nickname': 'aziza', 'initial': 'A', 'rating': 1200},
  'teamBOne': stranger,
  'teamBTwo': {'id': 6, 'nickname': 'botir', 'initial': 'B', 'rating': 1210},
  'turnPlayerId': 2,
  'needLetter': 'a',
  'timeLeftMs': 15000,
  'turnSeconds': 15,
});

/// In the friends list, with a friend who is playing.
Future<AppDriver> _friends(WidgetTester tester) async {
  final app = AppDriver(tester);
  app.routes['GET /api/friends'] = (_) => [
        {'user': friend, 'online': true, 'inBattle': true},
      ];
  await app.boot();
  await app.tab("Do'stlar");
  return app;
}

Future<AppDriver> _watching(WidgetTester tester, _Watch watch) async {
  final app = await _friends(tester);
  await app.tap('Kuzatish');
  expect(app.sent, ['duel.spectate']);
  await app.receive(watch.move, watch.state);
  expect(find.byType(watch.screen), findsOneWidget);
  app.channel.sent.clear();
  return app;
}

Matcher get _goodbyeOnce => predicate<List<String>>(
      (sent) => sent.where((type) => type == 'duel.unspectate').length == 1,
      'says goodbye to the duel exactly once',
    );

void main() {
  final waysOut = <String, (Type, Future<void> Function(AppDriver app))>{
    'by its own exit': (FriendsScreen, (app) => app.back()),
    'for a tournament link': (TournamentBracketScreen, (app) => app.openLink('https://wordbattle.uz/t/7')),
    'for a challenge': (
      IncomingScreen,
      (app) => app.receive('invite.incoming', {'inviteId': 'i-1', 'from': friend, 'expiresInSeconds': 12})
    ),
    'for a team invite': (
      TeamIncomingScreen,
      (app) => app.receive('team_invite.incoming', {'inviteId': 'i-1', 'from': friend, 'expiresInSeconds': 12})
    ),
    'for a duel of their own': (DuelScreen, (app) => app.startDuel()),
    'for a 2v2 duel of their own': (TeamDuelScreen, (app) => app.startTeamDuel()),
    'for the search their partner starts': (
      TeamQueueScreen,
      (app) async {
        await app.receive('team.formed', {'teamId': 1, 'partner': partner});
        await app.receive('team.queue.joined', {'since': DateTime.now().toUtc().toIso8601String()});
      }
    ),
  };

  for (final watch in [_duel, _teamDuel]) {
    for (final MapEntry(key: how, value: (screen, leave)) in waysOut.entries) {
      testWidgets('${watch.name} left $how is left for good', (tester) async {
        final app = await _watching(tester, watch);

        await leave(app);
        expect(find.byType(screen), findsOneWidget);
        expect(app.sent, _goodbyeOnce);

        // What was on its way when the server heard of it.
        await app.receive(watch.move, watch.state);
        expect(find.byType(screen), findsOneWidget);
        expect(find.byType(watch.screen), findsNothing);
        await app.receive(watch.end, {'reason': 'aborted'});
        expect(find.byType(screen), findsOneWidget);
        expect(find.text('Kuzatilayotgan jang bekor qilindi'), findsNothing);
        expect(app.sent, _goodbyeOnce);
        await app.close();
      });
    }

    testWidgets('${watch.name} that is over needs no goodbye', (tester) async {
      final app = await _watching(tester, watch);

      await app.receive(watch.end, {'reason': 'finished'});

      expect(find.byType(FriendsScreen), findsOneWidget);
      expect(app.sent, isNot(contains('duel.unspectate')));
      await app.close();
    });

    testWidgets('${watch.name} can be watched again after it was left', (tester) async {
      final app = await _watching(tester, watch);
      await app.back();

      await app.tap('Kuzatish');
      await app.receive(watch.move, watch.state);
      expect(find.byType(watch.screen), findsOneWidget);

      app.channel.sent.clear();
      await app.back();
      expect(find.byType(FriendsScreen), findsOneWidget);
      expect(app.sent, _goodbyeOnce);
      await app.close();
    });

    testWidgets('${watch.name} that opens once the player is in a duel of their own does not cover it',
        (tester) async {
      final app = await _friends(tester);
      await app.tap('Kuzatish');
      await app.startDuel();
      app.channel.sent.clear();

      await app.receive(watch.move, watch.state);
      await app.receive(watch.move, watch.state);

      expect(find.byType(DuelScreen), findsOneWidget);
      expect(app.sent, _goodbyeOnce);
      await app.close();
    });
  }
}
