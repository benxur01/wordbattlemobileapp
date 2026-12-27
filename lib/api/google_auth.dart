import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'api_config.dart';
import 'api_exception.dart';

/// Google Sign-In reduced to what the app actually needs: an idToken the
/// backend can verify, or an [ApiException] the banner already knows how to
/// show — the same failure type every other call in `api/` throws.
///
/// The token is minted for [ApiConfig.googleServerClientId], the **Web** OAuth
/// client. Passing the Android client id instead yields a token the server
/// refuses, because its `aud` names the phone app rather than the backend.
class GoogleAuth {
  bool _initialized = false;

  /// Runs the account sheet and returns the idToken, or null when the player
  /// dismissed it — a cancel is not an error worth a banner.
  Future<String?> signIn() async {
    if (kIsWeb) {
      throw ApiException('google_web_button_required', 'Web uchun Google render qiladigan tugmadan foydalaning');
    }
    final isIOS = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    if (isIOS) {
      throw ApiException('google_ios_requires_apple', ApiConfig.googleUnavailableMessage);
    }
    if (!ApiConfig.googleSupportedOnPlatform) {
      throw ApiException('google_unsupported', ApiConfig.googleUnavailableMessage);
    }
    if (!ApiConfig.googleConfigured) {
      throw ApiException(
        'google_not_configured',
        "Google kirish sozlanmagan — ApiConfig.googleServerClientId ni to'ldiring",
      );
    }

    try {
      if (!_initialized) {
        // Exactly once per launch, per the plugin's contract.
        await GoogleSignIn.instance.initialize(
          serverClientId: ApiConfig.googleServerClientId,
        );
        _initialized = true;
      }
      if (!GoogleSignIn.instance.supportsAuthenticate()) {
        throw ApiException('google_unsupported', "Bu platformada Google kirish mavjud emas");
      }

      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null) {
        throw ApiException('google_no_id_token', "Google token bermadi — qayta urinib ko'ring");
      }
      return idToken;
    } on GoogleSignInException catch (e) {
      // For the developer: what the player is told below never names the cause,
      // and a cancel is not told at all.
      // Not in a release build, where `debugPrint` prints as well.
      if (kDebugMode) debugPrint('GoogleAuth.signIn error: $e');
      if (e.code == GoogleSignInExceptionCode.canceled) {
        if (!_refusedByGoogle(e.description)) return null;
        throw ApiException('google_refused', _refusedMessage);
      }
      throw ApiException('google_${e.code.name}', _messageFor(e.code));
    } on ApiException {
      rethrow;
    } catch (_) {
      // A missing plugin or a broken platform channel: still a login failure,
      // so the caller can show it and reset — never a button left spinning.
      throw ApiException('google_failed', "Google orqali kirib bo'lmadi");
    }
  }

  /// Forgets the Google account on this device, so the next sign-in shows the
  /// account picker instead of silently returning whoever was last used.
  /// Best-effort: a failure here must not stop the app from signing out.
  Future<void> signOut() async {
    if (!_initialized) return;
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {
      // Nothing to do — our own session is being dropped regardless.
    }
  }

  /// Whether a "cancel" was Google turning the app down, which is what Android
  /// makes of a build signed with a key the console does not know.
  ///
  /// The plugin passes both on under the same code with `details` empty, so the
  /// text of Credential Manager is all there is to go by: "[16] Account reauth
  /// failed." The number will not do, being Play services' own for "cancelled".
  /// Google promises no text either, so any other is taken for the player's own
  /// cancel.
  static bool _refusedByGoogle(String? description) =>
      description != null && description.toLowerCase().contains('account reauth failed');

  static const _refusedMessage = "Google orqali kirib bo'lmadi. Taxallus va parol bilan davom eting.";

  static String _messageFor(GoogleSignInExceptionCode code) => switch (code) {
        // Android reports a bad SHA-1 or client id this way. The fix is in the
        // console, where the player cannot go, so to them it is one more
        // refusal.
        GoogleSignInExceptionCode.clientConfigurationError ||
        GoogleSignInExceptionCode.providerConfigurationError =>
          _refusedMessage,
        GoogleSignInExceptionCode.uiUnavailable => "Google oynasini ochib bo'lmadi",
        _ => "Google orqali kirib bo'lmadi",
      };
}
