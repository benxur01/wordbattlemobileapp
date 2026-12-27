import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
// Comes with url_launcher, and is how its own tests stand in for a browser.
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/link.dart';
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'package:word_battle/app_root.dart';
import 'package:word_battle/screens/lobby_screen.dart';
import 'package:word_battle/screens/onboarding1_screen.dart';
import 'package:word_battle/widgets/terms_consent.dart';
import 'package:word_battle/widgets/wb_controls.dart';

import 'app_driver.dart';

/// Agreeing to the terms, which the server now asks of every new account and of
/// no old one.

const _refusal = 'Akkaunt ochish uchun foydalanish shartlari va maxfiylik siyosatiga rozilik bering';
const _why = "Ro'yxatdan o'tish uchun yuqoridagi rozilik belgisini qo'ying";
const _session = {'token': 'server-token', 'user': me, 'needsNickname': false};

http.Response _refused() => http.Response(
      jsonEncode({'code': 'terms_required', 'message': _refusal}),
      400,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

/// The app at the door, signed out, and the bodies sent to [path]. The server
/// has no account for whoever comes.
Future<(AppDriver, List<Map<String, dynamic>>)> _atTheDoor(WidgetTester tester, String path) async {
  final app = AppDriver(tester);
  final bodies = <Map<String, dynamic>>[];
  app.routes[path] = (request) {
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    bodies.add(body);
    return body['acceptedTerms'] == true ? _session : _refused();
  };
  await app.boot(token: null);
  expect(find.byType(Onboarding1Screen), findsOneWidget);
  return (app, bodies);
}

/// What comes back from Google's own sheet, which cannot be driven from here.
Future<void> _google(AppDriver app) async {
  final state = app.tester.state(find.byType(AppRoot)) as dynamic;
  // ignore: avoid_dynamic_calls
  (state.loginWithGoogleToken('id-token') as Future<void>).ignore();
  await _settle(app);
}

Future<void> _settle(AppDriver app) async {
  for (var i = 0; i < 6; i++) {
    await app.tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _press(AppDriver app, Finder what) async {
  await app.tester.ensureVisible(what);
  await app.tester.tap(what);
  await app.tester.pump();
}

/// Taps on a few words inside a text. `tapOnText` misses them: it does not
/// reckon with the canvas being scaled.
Future<void> _tapWords(WidgetTester tester, String words) async {
  final found = find.textRange.ofSubstring(words).evaluate().single;
  final box = found.renderObject.getBoxesForSelection(
    TextSelection(baseOffset: found.textRange.start, extentOffset: found.textRange.end),
  ).first;
  await tester.tapAt(found.renderObject.localToGlobal(box.toRect().center));
}

/// Notes the pages opened outside the app instead of opening them.
class _Browser extends UrlLauncherPlatform {
  final List<String> opened = [];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add(url);
    return true;
  }
}

void main() {
  group('a new account', () {
    Future<(AppDriver, List<Map<String, dynamic>>)> filledIn(WidgetTester tester) async {
      final (app, bodies) = await _atTheDoor(tester, 'POST /api/auth/register');
      await _press(app, find.text("Akkountingiz yo'qmi? Ro'yxatdan o'tish"));
      for (final (i, text) in ['jasur_07', 'jasur@example.com', 'abcdefg1'].indexed) {
        await tester.enterText(find.byType(EditableText).at(i), text);
      }
      await tester.pump();
      return (app, bodies);
    }

    testWidgets('is not opened before the box is ticked, and the form says why', (tester) async {
      final (app, bodies) = await filledIn(tester);
      expect(tester.widget<WBCheckBox>(find.byType(WBCheckBox)).checked, isFalse);
      expect(find.text(_why), findsOneWidget);

      await _press(app, find.text("Ro'yxatdan o'tish"));
      expect(bodies, isEmpty);

      await _press(app, find.byType(WBCheckBox));
      expect(find.text(_why), findsNothing);
      await _press(app, find.text("Ro'yxatdan o'tish"));
      await _settle(app);

      expect(bodies.single['acceptedTerms'], isTrue);
      expect(find.byType(LobbyScreen), findsOneWidget);
      await app.close();
    });

    testWidgets('can be thought over: the box clears again', (tester) async {
      final (app, bodies) = await filledIn(tester);
      await _press(app, find.byType(WBCheckBox));
      await _press(app, find.byType(WBCheckBox));

      await _press(app, find.text("Ro'yxatdan o'tish"));

      expect(bodies, isEmpty);
      expect(find.text(_why), findsOneWidget);
      await app.close();
    });

    testWidgets('has both documents a tap away, and reading them ticks nothing', (tester) async {
      final browser = _Browser();
      final before = UrlLauncherPlatform.instance;
      UrlLauncherPlatform.instance = browser;
      addTearDown(() => UrlLauncherPlatform.instance = before);
      final (app, _) = await filledIn(tester);
      await tester.ensureVisible(find.byType(TermsConsent));

      await _tapWords(tester, 'Foydalanish shartlari');
      await _tapWords(tester, 'maxfiylik siyosatiga');
      await tester.pump();

      expect(browser.opened.map((url) => Uri.parse(url).path), ['/terms', '/privacy']);
      expect(tester.widget<WBCheckBox>(find.byType(WBCheckBox)).checked, isFalse);
      await app.close();
    });
  });

  testWidgets('signing in with a password asks nothing', (tester) async {
    final (app, _) = await _atTheDoor(tester, 'POST /api/auth/register');
    app.routes['POST /api/auth/login'] = (_) => _session;
    expect(find.byType(WBCheckBox), findsNothing);

    await tester.enterText(find.byType(EditableText).at(0), 'jasur_07');
    await tester.enterText(find.byType(EditableText).at(1), 'abc');
    await tester.pump();
    await _press(app, find.text('Kirish'));
    await _settle(app);

    expect(find.byType(LobbyScreen), findsOneWidget);
    await app.close();
  });

  group('with Google', () {
    testWidgets('an account that is there is asked nothing', (tester) async {
      final (app, _) = await _atTheDoor(tester, 'POST /api/auth/google');
      app.routes['POST /api/auth/google'] = (_) => _session;

      await _google(app);

      expect(find.byType(TermsDialog), findsNothing);
      expect(find.byType(LobbyScreen), findsOneWidget);
      await app.close();
    });

    testWidgets('a new one is asked for, and opened with the same token', (tester) async {
      final (app, bodies) = await _atTheDoor(tester, 'POST /api/auth/google');

      await _google(app);
      expect(find.byType(TermsDialog), findsOneWidget);
      expect(find.text(_refusal), findsNothing, reason: 'a question, not an error');

      await app.tap('Akkaunt ochish');
      await _settle(app);
      expect(find.byType(TermsDialog), findsOneWidget, reason: 'nothing is ticked yet');
      expect(bodies, hasLength(1));

      await _press(app, find.byType(WBCheckBox));
      await app.tap('Akkaunt ochish');
      await _settle(app);

      expect(bodies, [
        {'idToken': 'id-token', 'acceptedTerms': false},
        {'idToken': 'id-token', 'acceptedTerms': true},
      ]);
      expect(find.byType(LobbyScreen), findsOneWidget);
      await app.close();
    });

    testWidgets('who does not agree is back at the door', (tester) async {
      final (app, bodies) = await _atTheDoor(tester, 'POST /api/auth/google');
      await _google(app);

      await app.tap('Bekor qilish');
      await _settle(app);

      expect(find.byType(TermsDialog), findsNothing);
      expect(find.byType(Onboarding1Screen), findsOneWidget);
      expect(tester.widget<Onboarding1Screen>(find.byType(Onboarding1Screen)).busy, isFalse);
      expect(bodies, hasLength(1));
      await app.close();
    });

    testWidgets('who has ticked the form already is not asked again', (tester) async {
      final (app, bodies) = await _atTheDoor(tester, 'POST /api/auth/google');
      await _press(app, find.text("Akkountingiz yo'qmi? Ro'yxatdan o'tish"));
      await _press(app, find.byType(WBCheckBox));

      await _google(app);

      expect(bodies.single['acceptedTerms'], isTrue);
      expect(find.byType(LobbyScreen), findsOneWidget);
      await app.close();
    });
  });
}
