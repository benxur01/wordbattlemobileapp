import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:word_battle/screens/lobby_screen.dart';
import 'package:word_battle/screens/onboarding2_screen.dart';
import 'package:word_battle/screens/tournament_bracket_screen.dart';

import 'app_driver.dart';

/// A player who comes in through a tournament link, and has no name yet.
///
/// The link opened the moment they were signed in, over the step that asks for a
/// nickname. They went on into the app as nobody: that step is shown at sign-in
/// and at no other time.

const _link = 'https://wordbattle.uz/t/7';
const _nameless = {'id': 1, 'initial': '?', 'rating': 1500};

AppDriver _newcomer(WidgetTester tester) => AppDriver(tester)
  ..routes.addAll({
    'GET /api/users/me': (_) => _nameless,
    'GET /api/users/nickname/check': (_) => {'available': true},
    'PUT /api/users/me/nickname': (_) => me,
    'POST /api/auth/login': (_) => {'token': 'token', 'user': _nameless, 'needsNickname': true},
    'GET /api/tournaments/7': (_) => {'id': 7, 'name': 'Kuz kubogi', 'size': 4, 'status': 'in_progress'},
  });

/// Gives the player a name, and expects the link to follow it, once.
Future<void> _nameLeadsToTheLink(AppDriver app) async {
  final tester = app.tester;
  expect(find.byType(Onboarding2Screen), findsOneWidget);
  expect(find.byType(TournamentBracketScreen), findsNothing);

  await tester.enterText(find.byType(EditableText), 'jasur_07');
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump();
  await app.tap('Arenaga kirish');

  expect(find.byType(TournamentBracketScreen), findsOneWidget);
  expect(find.text('Kuz kubogi'), findsWidgets);
  await app.back();
  expect(find.byType(LobbyScreen), findsOneWidget);
}

void main() {
  testWidgets('the link that opened the app comes after the name', (tester) async {
    final app = _newcomer(tester);
    await app.boot(link: _link);

    await _nameLeadsToTheLink(app);
    await app.close();
  });

  // Google's own sheet cannot be driven from here. What follows it is the same
  // for both ways of signing in.
  testWidgets('so does one from before the sign-in', (tester) async {
    final app = _newcomer(tester);
    await app.boot(token: null, link: _link);
    await tester.enterText(find.byType(EditableText).first, 'anvar@example.com');
    await tester.enterText(find.byType(EditableText).last, 'parol1');
    await tester.pump();
    await tester.ensureVisible(find.text('Kirish'));
    await tester.pump();
    await app.tap('Kirish');
    for (var i = 0; i < 10 && app.channels.isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump();

    await _nameLeadsToTheLink(app);
    await app.close();
  });

  testWidgets('and one tapped while the name is being chosen', (tester) async {
    final app = _newcomer(tester);
    await app.boot();

    await app.openLink(_link);

    await _nameLeadsToTheLink(app);
    await app.close();
  });

  // `%FF` is no text. Taking it apart threw in the middle of the launch, and the
  // player was told that there was no connection.
  for (final link in const ['https://wordbattle.uz/t/%FF', 'https://wordbattle.uz/t/%FF/7', 'x:', 'https://wordbattle.uz/t/-7']) {
    testWidgets('a link that makes no sense, $link, opens nothing and spoils nothing', (tester) async {
      final app = _newcomer(tester);
      app.routes['GET /api/users/me'] = (_) => me;
      await app.boot(link: link);
      expect(find.byType(LobbyScreen), findsOneWidget);

      await app.openLink(link);
      expect(find.byType(LobbyScreen), findsOneWidget);
      await app.close();
    });
  }

  testWidgets('a player with a name goes to the link at once', (tester) async {
    final app = _newcomer(tester);
    app.routes['GET /api/users/me'] = (_) => me;
    await app.boot(link: _link);

    expect(find.byType(TournamentBracketScreen), findsOneWidget);
    await app.close();
  });
}
