import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:word_battle/screens/lobby_screen.dart';
import 'package:word_battle/screens/onboarding1_screen.dart';
import 'package:word_battle/screens/practice_screen.dart';
import 'package:word_battle/screens/profile_screen.dart';
import 'package:word_battle/utils/favorite_words_store.dart';
import 'package:word_battle/utils/rare_letter_drill.dart';

import 'app_driver.dart';

/// What one account leaves behind for the next on the same phone: nothing.
///
/// The favourite words and the X and Q drills are kept on the phone, and
/// neither signing out nor deleting the account used to clear them, so whoever
/// signed in next found them on their own practice screen.

const _word = {'word': 'harbour', 'ipa': '', 'meaning': 'bandargoh'};
const _noAnswer = {'code': 'server_error', 'message': 'Server xatosi'};

http.Response _refusal(int status, Map<String, Object?> body) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json; charset=utf-8'});

/// The app of a player who has a favourite word and has begun the X drill.
Future<AppDriver> _signedIn(WidgetTester tester) async {
  final app = AppDriver(tester);
  app.routes.addAll({
    'GET /api/users/me/favorites': (_) => [_word],
    'GET /api/users/me/profile': (_) => {'user': me},
    'GET /api/auth/recovery-email/status': (_) => <String, Object?>{'passwordResetAvailable': true},
    'POST /api/auth/logout': (_) => null,
    'DELETE /api/users/me': (_) => null,
    'POST /api/auth/login': (_) => {'token': 'another', 'user': stranger},
  });
  await app.boot(stored: {
    FavoriteWordsStore.prefsKey: jsonEncode([_word]),
    RareLetterDrillHelper.prefsKey: jsonEncode({
      'x': ['xray'],
    }),
  });
  return app;
}

/// Lets the app finish what it is at. Closing a socket takes turns of the real
/// event loop, which `pump` does not give it.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tapInView(AppDriver app, String label) async {
  await app.tester.ensureVisible(find.text(label));
  await app.tester.pump();
  await app.tap(label);
  await _settle(app.tester);
}

/// The end of the profile, where the account is signed out of or deleted. The
/// list is built as it scrolls, so it takes more than one pull to get there.
Future<void> _openAccountSection(AppDriver app) async {
  await _tapInView(app, 'Profil');
  for (var i = 0; i < 4; i++) {
    await app.tester.drag(find.byType(ProfileScreen), const Offset(0, -2000));
    await _settle(app.tester);
  }
}

Future<void> _signOut(AppDriver app) async {
  await _openAccountSection(app);
  await _tapInView(app, 'Chiqish');
  expect(find.byType(Onboarding1Screen), findsOneWidget);
}

Future<void> _signInAsAnother(AppDriver app) async {
  final tester = app.tester;
  await tester.enterText(find.byType(EditableText).first, 'dilnoza');
  await tester.enterText(find.byType(EditableText).last, 'parol123');
  await tester.pump();
  await _tapInView(app, 'Kirish');
  expect(find.byType(LobbyScreen), findsOneWidget);
}

/// The words on the practice screen of a player whom the server cannot tell
/// about their own just now, so that anything shown comes from the phone.
Future<void> _expectNoWords(AppDriver app) async {
  app.routes['GET /api/users/me/favorites'] = (_) => _refusal(500, _noAnswer);
  await _tapInView(app, 'Mashq');
  expect(find.byType(PracticeScreen), findsOneWidget);
  expect(find.text('0 ta'), findsOneWidget);
}

Future<void> _expectNothingStored() async {
  expect(await FavoriteWordsStore.load(), isEmpty);
  expect((await RareLetterDrillHelper.loadProgress())['x']!.solvedWords, isEmpty);
}

void main() {
  testWidgets('the favourites of a player are on their practice screen', (tester) async {
    final app = await _signedIn(tester);
    await _tapInView(app, 'Mashq');
    expect(find.text('1 ta'), findsOneWidget);
    await app.close();
  });

  testWidgets('signing out takes the words along', (tester) async {
    final app = await _signedIn(tester);
    await _signOut(app);
    await _expectNothingStored();

    await _signInAsAnother(app);
    await _expectNoWords(app);
    await app.close();
  });

  testWidgets('so does deleting the account', (tester) async {
    final app = await _signedIn(tester);
    await _openAccountSection(app);
    await _tapInView(app, "Akkauntni o'chirish");
    await _tapInView(app, "Ha, o'chirish");
    expect(find.byType(Onboarding1Screen), findsOneWidget);
    await _expectNothingStored();

    await tester.tap(find.text("Akkaunt o'chirildi"));
    await tester.pump();
    await _signInAsAnother(app);
    await _expectNoWords(app);
    await app.close();
  });

  testWidgets('and a session the server has ended', (tester) async {
    final app = await _signedIn(tester);
    app.routes['GET /api/users/me/favorites'] =
        (_) => _refusal(401, {'code': 'unauthorized', 'message': 'Token eskirgan'});
    await _tapInView(app, 'Mashq');

    expect(find.byType(Onboarding1Screen), findsOneWidget);
    await _expectNothingStored();
    await app.close();
  });

  testWidgets('words still on their way at sign-out are not kept', (tester) async {
    final app = await _signedIn(tester);
    final late = Completer<Object?>();
    app.routes['GET /api/users/me/favorites'] = (_) => late.future;
    await _signOut(app);

    late.complete([_word]);
    await _settle(tester);

    await _expectNothingStored();
    await _signInAsAnother(app);
    await _expectNoWords(app);
    await app.close();
  });

  testWidgets('nor is a profile, which would show the next player whose it was', (tester) async {
    final app = await _signedIn(tester);
    // Shown as it was while it loads again, with the way out already there.
    await _tapInView(app, 'Profil');
    await app.back();
    final late = Completer<Object?>();
    app.routes['GET /api/auth/recovery-email/status'] = (_) => late.future;
    await _signOut(app);

    late.complete(<String, Object?>{'verified': true, 'maskedEmail': 'j***@example.com'});
    await _settle(tester);
    await _signInAsAnother(app);

    app.routes['GET /api/users/me/profile'] = (_) => Completer<Object?>().future;
    await _tapInView(app, 'Profil');
    expect(find.byType(ProfileScreen), findsOneWidget);
    expect(find.textContaining('jasur_07'), findsNothing);
    expect(find.textContaining('j***@example.com'), findsNothing);
    // The request that never answers gives up after its ten seconds.
    await tester.pump(const Duration(seconds: 10));
    await app.close();
  });

  testWidgets('a refusal meant for the last player does not sign the next one out', (tester) async {
    final app = await _signedIn(tester);
    await _tapInView(app, 'Profil');
    await app.back();
    final late = Completer<Object?>();
    app.routes['GET /api/users/me/profile'] = (_) => late.future;
    await _signOut(app);
    await _signInAsAnother(app);

    late.complete(_refusal(401, {'code': 'unauthorized', 'message': 'Token eskirgan'}));
    await _settle(tester);

    expect(find.byType(LobbyScreen), findsOneWidget);
    expect(await const FlutterSecureStorage().read(key: 'wb_token'), 'another');
    await app.close();
  });

  testWidgets('a phone nobody is signed in on keeps no words from before', (tester) async {
    // Left there by a version that signed out without clearing them.
    final app = AppDriver(tester);
    await app.boot(token: null, stored: {
      FavoriteWordsStore.prefsKey: jsonEncode([_word]),
      RareLetterDrillHelper.prefsKey: jsonEncode({
        'x': ['xray'],
      }),
    });

    expect(find.byType(Onboarding1Screen), findsOneWidget);
    await _expectNothingStored();
    await app.close();
  });
}
