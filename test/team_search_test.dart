import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:word_battle/screens/bot_battle_screen.dart';
import 'package:word_battle/screens/duel_screen.dart';
import 'package:word_battle/screens/friends_screen.dart';
import 'package:word_battle/screens/incoming_screen.dart';
import 'package:word_battle/screens/invite_screen.dart';
import 'package:word_battle/screens/lobby_screen.dart';
import 'package:word_battle/screens/lose_screen.dart';
import 'package:word_battle/screens/matchmaking_screen.dart';
import 'package:word_battle/screens/organize_tournament_screen.dart';
import 'package:word_battle/screens/team_duel_screen.dart';
import 'package:word_battle/screens/team_lose_screen.dart';
import 'package:word_battle/screens/team_queue_screen.dart';
import 'package:word_battle/screens/tournament_bracket_screen.dart';
import 'package:word_battle/screens/tournament_invite_screen.dart';

import 'app_driver.dart';

/// A 2v2 search belongs to both partners, and either of them starts and ends it.
///
/// The server tells both every time, and never says which of the two it was.
/// The app used to follow only its own player: whoever's partner called the
/// search off was left on it, in front of a clock at 0:00, and whoever's partner
/// began one was not told that a duel was being looked for in their name.

const _started = "sardor_b 2v2 qidiruvni boshladi";
const _stopped = "sardor_b qidiruvni to'xtatdi";

/// In the lobby, with a partner.
Future<AppDriver> _teamed(WidgetTester tester) async {
  final app = AppDriver(tester);
  app.routes.addAll({
    'GET /api/friends': (_) => [
          {'user': friend, 'online': true, 'inBattle': false},
        ],
    'GET /api/tournaments/7': (_) => {'id': 7, 'name': 'Kuz kubogi', 'size': 4, 'status': 'in_progress'},
  });
  await app.boot();
  await app.receive('team.formed', {'teamId': 1, 'partner': partner});
  return app;
}

/// The server's word that the team is in its queue, [seconds] already.
Future<void> _joined(AppDriver app, {int seconds = 45}) => app.receive('team.queue.joined', {
      'since': DateTime.now().toUtc().subtract(Duration(seconds: seconds)).toIso8601String(),
    });

Future<void> _left(AppDriver app) => app.receive('team.queue.left');

/// On the search screen, by the player's own tap.
Future<AppDriver> _searching(WidgetTester tester) async {
  final app = await _teamed(tester);
  await app.tap('Navbat');
  await _joined(app);
  expect(find.byType(TeamQueueScreen), findsOneWidget);
  expect(find.text('0:45'), findsOneWidget);
  app.channel.sent.clear();
  return app;
}

Future<void> _tapNotice(AppDriver app, String notice) async {
  expect(find.text(notice), findsOneWidget);
  await app.tap(notice);
  expect(find.text(notice), findsNothing);
}

void main() {
  group('a search the partner ends', () {
    testWidgets('gives way to the lobby, with the team still there and a word on why', (tester) async {
      final app = await _searching(tester);

      await _left(app);

      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(find.text('sardor_b bilan jamoa tayyor'), findsOneWidget);
      expect(find.text(_stopped), findsOneWidget);
      expect(app.sent, isEmpty, reason: 'there is no place in the queue left to give up');

      // The team is as good as it was.
      await app.tap('Navbat');
      expect(app.sent, ['team.queue.join']);
      expect(find.byType(TeamQueueScreen), findsOneWidget);
      expect(find.text(_stopped), findsNothing, reason: 'it is going on again');
      await app.close();
    });

    testWidgets('and starts once more takes the player along again', (tester) async {
      final app = await _searching(tester);
      await _left(app);
      expect(find.text(_stopped), findsOneWidget);

      await _joined(app);

      expect(find.byType(TeamQueueScreen), findsOneWidget);
      expect(find.text(_stopped), findsNothing);
      await app.close();
    });

    testWidgets('is said to have ended with the team when it did', (tester) async {
      final app = await _searching(tester);

      // A partner who drops out leaves the queue first and the team after.
      await _left(app);
      await app.receive('team.disbanded', {'teamId': 1, 'reason': 'disconnected'});

      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(find.text('sardor_b aloqadan uzildi — jamoa tarqadi'), findsOneWidget);
      expect(find.text(_stopped), findsNothing);
      expect(find.text('Navbat'), findsNothing);
      await app.close();
    });

    testWidgets('under a challenge leaves the challenge standing, and the lobby behind it', (tester) async {
      final app = await _searching(tester);
      await app.receive('invite.incoming', {'inviteId': 'i-1', 'from': friend, 'expiresInSeconds': 12});

      await _left(app);
      expect(find.byType(IncomingScreen), findsOneWidget);
      expect(find.text(_stopped), findsNothing, reason: 'it would lie over the answers');

      await app.back();
      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(app.sent, ['invite.decline']);
      await app.close();
    });
  });

  group('a search the player ends', () {
    testWidgets('is not blamed on the partner', (tester) async {
      final app = await _searching(tester);

      await app.tap('Bekor qilish');
      await _left(app);

      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(find.text(_stopped), findsNothing);
      expect(app.sent, ['team.queue.leave']);
      await app.close();
    });

    testWidgets('by the back button ends like by its own', (tester) async {
      final app = await _searching(tester);

      await app.back();
      expect(find.byType(LobbyScreen), findsOneWidget);
      await _left(app);

      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(find.text(_stopped), findsNothing);
      expect(app.sent, ['team.queue.leave']);
      await app.close();
    });

    testWidgets('before the server has answered its start does not come back', (tester) async {
      final app = await _teamed(tester);
      await app.tap('Navbat');
      await app.tap('Bekor qilish');
      expect(app.sent, ['team.queue.join', 'team.queue.leave']);

      await _joined(app, seconds: 0);
      expect(find.byType(LobbyScreen), findsOneWidget);
      await _left(app);
      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(find.text(_stopped), findsNothing);
      await app.close();
    });

    testWidgets('and begins again at once goes on', (tester) async {
      final app = await _searching(tester);
      await app.tap('Bekor qilish');
      await app.tap('Navbat');
      expect(app.sent, ['team.queue.leave', 'team.queue.join']);

      await _left(app);
      expect(find.byType(TeamQueueScreen), findsOneWidget);
      expect(find.text(_stopped), findsNothing);
      await _joined(app, seconds: 0);
      expect(find.byType(TeamQueueScreen), findsOneWidget);
      await app.close();
    });

    // The server has dropped the team already when one of the two is in a duel,
    // and then it has nothing to answer.
    testWidgets('without an answer does not hide what the partner does later', (tester) async {
      final app = await _searching(tester);
      await app.tap('Bekor qilish');
      await tester.pump(const Duration(seconds: 6));

      await _joined(app);
      expect(find.byType(TeamQueueScreen), findsOneWidget);
      await _left(app);
      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(find.text(_stopped), findsOneWidget);
      await app.close();
    });
  });

  group('a search left for the background', () {
    testWidgets('is still there on the way back', (tester) async {
      final app = await _searching(tester);

      await app.lifecycle(AppLifecycleState.paused);
      expect(app.sent, ['team.queue.leave']);
      await _left(app);
      await app.lifecycle(AppLifecycleState.resumed);
      expect(app.sent, ['team.queue.leave', 'team.queue.join']);
      await _joined(app, seconds: 0);

      expect(find.byType(TeamQueueScreen), findsOneWidget);
      expect(find.text(_stopped), findsNothing);
      await app.close();
    });

    testWidgets('for less time than the server takes to answer, as well', (tester) async {
      final app = await _searching(tester);

      await app.lifecycle(AppLifecycleState.paused);
      await app.lifecycle(AppLifecycleState.resumed);
      await _left(app);
      expect(find.byType(TeamQueueScreen), findsOneWidget);
      await _joined(app, seconds: 0);

      expect(find.byType(TeamQueueScreen), findsOneWidget);
      expect(find.text(_stopped), findsNothing);
      await app.close();
    });

    testWidgets('from under a challenge is what the challenge gives way to', (tester) async {
      final app = await _searching(tester);
      await app.receive('invite.incoming', {'inviteId': 'i-1', 'from': friend, 'expiresInSeconds': 12});

      await app.lifecycle(AppLifecycleState.paused);
      await _left(app);
      await app.lifecycle(AppLifecycleState.resumed);
      app.channel.sent.clear();
      await app.receive('invite.expired', {'inviteId': 'i-1'});

      expect(find.byType(TeamQueueScreen), findsOneWidget);
      expect(app.sent, ['team.queue.join']);
      expect(find.text(_stopped), findsNothing);
      await app.close();
    });

    testWidgets('and ended by the partner after that is over', (tester) async {
      final app = await _teamed(tester);
      await app.lifecycle(AppLifecycleState.paused);
      await _joined(app);
      await _left(app);
      await app.lifecycle(AppLifecycleState.resumed);

      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(app.sent, isEmpty, reason: 'coming back must not start what the partner has stopped');
      await app.close();
    });
  });

  group('a search the partner starts takes the player along', () {
    final from = <String, (Type, Future<void> Function(AppDriver app))>{
      'the lobby': (LobbyScreen, (_) async {}),
      'the friends list': (FriendsScreen, (app) => app.tab("Do'stlar")),
      'the choice of a bot': (BotBattleScreen, (app) => app.tap('Bot bilan jang')),
      'a bracket': (TournamentBracketScreen, (app) => app.openLink('https://wordbattle.uz/t/7')),
      'the result of a duel': (
        LoseScreen,
        (app) async {
          await app.startDuel();
          await app.receive('duel.finished', {'duelId': 'duel-1', 'result': 'lose'});
        }
      ),
      'the result of their own 2v2 duel': (
        TeamLoseScreen,
        (app) async {
          await app.startTeamDuel();
          await app.receive('team_duel.finished', {
            'duelId': 'team-duel-1',
            'result': 'lose',
            'partner': partner,
            'opponentOne': friend,
            'opponentTwo': stranger,
          });
        }
      ),
    };
    for (final MapEntry(key: where, value: (screen, go)) in from.entries) {
      testWidgets('from $where', (tester) async {
        final app = await _teamed(tester);
        await go(app);
        expect(find.byType(screen), findsOneWidget);
        app.channel.sent.clear();

        await _joined(app);

        expect(find.byType(TeamQueueScreen), findsOneWidget);
        expect(find.text('0:45'), findsOneWidget);
        expect(app.sent, isEmpty, reason: 'the team is in the queue already');

        // It is the player's search as much as the partner's.
        await app.tap('Bekor qilish');
        expect(app.sent, ['team.queue.leave']);
        await _left(app);
        expect(find.byType(LobbyScreen), findsOneWidget);
        expect(find.text(_stopped), findsNothing);
        await app.close();
      });
    }

    testWidgets('out of a 1v1 search, which ends with it', (tester) async {
      final app = await _teamed(tester);
      await app.tap('JANG BOSHLASH');
      expect(find.byType(MatchmakingScreen), findsOneWidget);
      app.channel.sent.clear();

      await _joined(app);

      expect(find.byType(TeamQueueScreen), findsOneWidget);
      expect(app.sent, ['queue.leave'], reason: 'a rated duel would open over the search with the partner');
      await app.close();
    });

    testWidgets('and takes back a challenge nobody has answered yet', (tester) async {
      final app = await _teamed(tester);
      await app.tab("Do'stlar");
      await app.tap('Jang');
      await app.receive('invite.sent', {'inviteId': 'i-1', 'to': friend, 'expiresInSeconds': 12});
      expect(find.byType(InviteScreen), findsOneWidget);
      app.channel.sent.clear();

      await _joined(app);

      expect(find.byType(TeamQueueScreen), findsOneWidget);
      expect(app.sent, ['invite.decline'], reason: 'the friend must not start a duel with somebody searching');
      await app.close();
    });
  });

  group('a search the partner starts waits', () {
    for (final (what, start, screen) in <(String, Future<void> Function(AppDriver), Type)>[
      ('a duel', (app) => app.startDuel(), DuelScreen),
      ('a 2v2 duel', (app) => app.startTeamDuel(), TeamDuelScreen),
    ]) {
      testWidgets('and does not pull the player out of $what', (tester) async {
        final app = await _teamed(tester);
        await start(app);

        await _joined(app);

        expect(find.byType(screen), findsOneWidget);
        expect(find.text(_started), findsNothing, reason: 'the server searches for nobody who is in a duel');
        expect(app.sent, isEmpty);
        await app.close();
      });
    }

    testWidgets('until a challenge is answered, and is what its refusal leads to', (tester) async {
      final app = await _teamed(tester);
      await app.receive('invite.incoming', {'inviteId': 'i-1', 'from': friend, 'expiresInSeconds': 12});

      await _joined(app);
      expect(find.byType(IncomingScreen), findsOneWidget);
      expect(app.sent, isEmpty);

      await app.tap('Hozir emas');
      expect(find.byType(TeamQueueScreen), findsOneWidget);
      expect(find.text('0:45'), findsOneWidget);
      expect(app.sent.first, 'invite.decline');
      expect(app.sent, isNot(contains('team.queue.leave')));
      await app.close();
    });

    testWidgets('until a challenge is accepted, which ends it for both', (tester) async {
      final app = await _teamed(tester);
      await app.receive('invite.incoming', {'inviteId': 'i-1', 'from': friend, 'expiresInSeconds': 12});
      await _joined(app);

      await app.tap('Qabul qilish');
      await app.startDuel();

      expect(find.byType(DuelScreen), findsOneWidget);
      expect(app.sent, ['invite.accept', 'team.queue.leave'], reason: 'the partner is still searching');
      await app.close();
    });

    testWidgets('over a challenge that came up over a 1v1 search, and ends that one', (tester) async {
      final app = await _teamed(tester);
      await app.tap('JANG BOSHLASH');
      await app.receive('invite.incoming', {'inviteId': 'i-1', 'from': friend, 'expiresInSeconds': 12});
      app.channel.sent.clear();

      await _joined(app);
      expect(find.byType(IncomingScreen), findsOneWidget);
      expect(app.sent, ['queue.leave']);

      await app.receive('invite.expired', {'inviteId': 'i-1'});
      expect(find.byType(TeamQueueScreen), findsOneWidget);
      await app.close();
    });

    testWidgets('while something is being typed, and opens in the lobby', (tester) async {
      final app = await _teamed(tester);
      await app.tab("Do'stlar");
      await app.keyboard(300);
      await tester.enterText(find.byType(EditableText), 'dil');
      await tester.pump();

      await _joined(app);
      expect(find.byType(FriendsScreen), findsOneWidget);
      expect(find.text('dil'), findsOneWidget);
      await _tapNotice(app, _started);

      await app.keyboard(0);
      app.channel.sent.clear();
      await app.tab('Bosh');
      expect(find.byType(TeamQueueScreen), findsOneWidget);
      expect(find.text('0:45'), findsOneWidget);
      expect(app.sent, isNot(contains('team.queue.leave')));

      // Once: calling it off there is the end of it.
      await app.tap('Bekor qilish');
      await _left(app);
      expect(find.byType(LobbyScreen), findsOneWidget);
      await app.close();
    });

    testWidgets('under a challenge that comes up meanwhile, and is what it gives way to', (tester) async {
      final app = await _teamed(tester);
      await app.tab("Do'stlar");
      await app.keyboard(300);
      await _joined(app);
      await app.keyboard(0);
      await app.receive('invite.incoming', {'inviteId': 'i-1', 'from': friend, 'expiresInSeconds': 12});
      expect(find.byType(IncomingScreen), findsOneWidget);

      await app.receive('invite.expired', {'inviteId': 'i-1'});

      expect(find.byType(TeamQueueScreen), findsOneWidget);
      expect(find.text('0:45'), findsOneWidget);
      await app.close();
    });

    testWidgets('and is not opened when it has ended meanwhile', (tester) async {
      final app = await _teamed(tester);
      await app.tab("Do'stlar");
      await app.keyboard(300);

      await _joined(app);
      await _left(app);
      expect(find.byType(FriendsScreen), findsOneWidget);
      expect(find.text(_started), findsNothing, reason: 'the last word is that it has stopped');
      await _tapNotice(app, _stopped);

      await app.keyboard(0);
      await app.tab('Bosh');
      expect(find.byType(LobbyScreen), findsOneWidget);
      await app.close();
    });

    testWidgets('while a tournament is being put together, and while one is being answered', (tester) async {
      final app = await _teamed(tester);
      await app.tab("Do'stlar");
      await app.tap('Turnir tashkil qilish');

      await _joined(app);
      expect(find.byType(OrganizeTournamentScreen), findsOneWidget, reason: 'the choices made there would be lost');
      expect(find.text(_started), findsOneWidget);

      await app.back();
      await app.back();
      expect(find.byType(TeamQueueScreen), findsOneWidget);
      await app.tap('Bekor qilish');
      await _left(app);

      await app.receive('tournament.invite', {'tournamentId': 7, 'name': 'Kuz kubogi', 'size': 4});
      await tester.ensureVisible(find.text('Kuz kubogi'));
      await tester.pump();
      await app.tap('Kuz kubogi');
      await _joined(app);
      expect(find.byType(TournamentInviteScreen), findsOneWidget);
      await app.close();
    });

    testWidgets('and is forgotten when the player begins a duel of their own meanwhile', (tester) async {
      final app = await _teamed(tester);
      await app.tab("Do'stlar");
      await app.keyboard(300);
      await _joined(app);
      await app.keyboard(0);

      await app.startDuel();
      expect(app.sent, contains('team.queue.leave'), reason: 'only this tells the partner');
      await app.receive('duel.finished', {'duelId': 'duel-1', 'result': 'lose'});
      await app.tap('Bosh sahifaga');

      expect(find.byType(LobbyScreen), findsOneWidget);
      await app.close();
    });
  });

  testWidgets('a search by a team the player has just left is not followed', (tester) async {
    final app = await _teamed(tester);
    await tester.tap(find.bySemanticsLabel('Jamoani bekor qilish'));
    await tester.pump();
    expect(app.sent, ['team.cancel']);

    await _joined(app);

    expect(find.byType(LobbyScreen), findsOneWidget);
    await app.close();
  });
}
