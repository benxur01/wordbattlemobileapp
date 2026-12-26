import 'package:flutter_test/flutter_test.dart';
// Comes with google_sign_in, and is how its own tests stand in for the phone.
// ignore: depend_on_referenced_packages
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';

import 'package:word_battle/screens/lobby_screen.dart';
import 'package:word_battle/screens/onboarding1_screen.dart';

import 'app_driver.dart';

/// Google turning the app down is not the player closing its sheet.
///
/// Both come out of the plugin as `canceled`. A build signed with a key the
/// console does not know went back to the sign-in screen without a word.
///
/// What Google calls a configuration error is the same refusal under another
/// name, and the player was told to check a client ID and a SHA-1 for it.

const _button = 'Google orqali kirish';
const _told = "Google orqali kirib bo'lmadi. Taxallus va parol bilan davom eting.";

/// Google's own sheet, ending each time in the next of [endings]: the text of a
/// failure with [code], or a token when there are none left.
class _Google extends GoogleSignInPlatform {
  _Google(this.endings, this.code);

  final List<String?> endings;
  final GoogleSignInExceptionCode code;
  int asked = 0;

  @override
  Future<void> init(InitParameters params) async {}

  @override
  bool supportsAuthenticate() => true;

  @override
  Future<AuthenticationResults> authenticate(AuthenticateParameters params) async {
    asked++;
    if (endings.isNotEmpty) {
      throw GoogleSignInException(
        code: code,
        description: endings.removeAt(0),
      );
    }
    return const AuthenticationResults(
      user: GoogleSignInUserData(email: 'jasur@example.com', id: 'google-1'),
      authenticationTokens: AuthenticationTokenData(idToken: 'id-token'),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<(AppDriver, _Google)> _atTheDoor(
  WidgetTester tester,
  List<String?> endings, {
  GoogleSignInExceptionCode code = GoogleSignInExceptionCode.canceled,
}) async {
  final google = _Google(endings, code);
  final before = GoogleSignInPlatform.instance;
  GoogleSignInPlatform.instance = google;
  addTearDown(() => GoogleSignInPlatform.instance = before);
  final app = AppDriver(tester);
  app.routes['POST /api/auth/google'] =
      (_) => const {'token': 'server-token', 'user': me, 'needsNickname': false};
  await app.boot(token: null);
  return (app, google);
}

Future<void> _signIn(AppDriver app) async {
  await app.tester.ensureVisible(find.text(_button));
  await app.tap(_button);
  for (var i = 0; i < 6; i++) {
    await app.tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('a refusal is told, and the button works again', (tester) async {
    final (app, google) = await _atTheDoor(tester, ['[16] Account reauth failed.']);

    await _signIn(app);
    expect(find.byType(Onboarding1Screen), findsOneWidget);
    expect(find.text(_told), findsOneWidget);

    // The notice lies over the button until it is tapped away, as any other.
    await app.tap(_told);
    await _signIn(app);
    expect(google.asked, 2);
    expect(find.byType(LobbyScreen), findsOneWidget);
    await app.close();
  });

  for (final code in [
    GoogleSignInExceptionCode.clientConfigurationError,
    GoogleSignInExceptionCode.providerConfigurationError,
  ]) {
    testWidgets('a ${code.name} is told as a refusal, not as something to fix', (tester) async {
      final (app, _) = await _atTheDoor(tester, ['No credential available: SHA-1'], code: code);

      await _signIn(app);
      expect(find.byType(Onboarding1Screen), findsOneWidget);
      expect(find.text(_told), findsOneWidget);
      expect(find.textContaining('SHA-1'), findsNothing);
      expect(find.textContaining('client ID'), findsNothing);
      await app.close();
    });
  }

  for (final text in ['[16] Cancelled by user.', 'activity is cancelled by the user.', 'something new', '', null]) {
    testWidgets('a cancel that says "$text" stays silent', (tester) async {
      final (app, google) = await _atTheDoor(tester, [text]);

      await _signIn(app);
      expect(find.byType(Onboarding1Screen), findsOneWidget);
      expect(find.textContaining("Google orqali kirib bo'lmadi"), findsNothing);

      await _signIn(app);
      expect(google.asked, 2);
      expect(find.byType(LobbyScreen), findsOneWidget);
      await app.close();
    });
  }
}
