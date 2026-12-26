import 'package:flutter_test/flutter_test.dart';

import 'package:word_battle/screens/duel_screen.dart';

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
    await app.tap('Bosh sahifaga');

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
}
