import 'dart:async';

import 'package:flutter/material.dart';
import '../theme.dart';
import '../utils/password_rules.dart';
import '../widgets/google_logo.dart';
import '../widgets/primary_button.dart';
import '../widgets/spinner_ring.dart';
import '../widgets/synced_text_field.dart';
import '../widgets/terms_consent.dart';
import '../widgets/wb_card.dart';
import '../widgets/wb_controls.dart';
import '../widgets/wb_tiles.dart';

/// The sign-in button's own colours, deliberately not in [WBColors]: they are
/// Google's published button values, the same in both palettes, and they are
/// here because the button is the one place in the app that answers to somebody
/// else's spec.
const _googleSurface = Color(0xFFFFFFFF);
const _googleInk = Color(0xFF1F1F1F);
const _googleStroke = Color(0xFFDADCE0);

class Onboarding1Screen extends StatefulWidget {
  const Onboarding1Screen({
    super.key,
    required this.onGoogle,
    this.onDevLogin,
    required this.onRegister,
    required this.onLogin,
    this.onRequestPasswordReset,
    this.onCompletePasswordReset,
    this.showGoogle = true,
    this.googleButton,
    this.googleUnavailableMessage =
        "Google kirish bu build'da sozlanmagan. Taxallus va parol bilan davom eting.",
    this.busy = false,
    this.onTerms,
    this.onPrivacyPolicy,
    this.onConsent,
    this.nicknameProblem,
    this.onNicknameChanged,
  });

  final VoidCallback onGoogle;

  /// Null in a properly configured build. Non-null only while the Google
  /// client ID is still a placeholder, so the app can still be opened.
  final VoidCallback? onDevLogin;

  /// The nickname+password form's submit while it is in "Ro'yxatdan o'tish" mode.
  /// Only ever called by a player who has ticked the box for the terms.
  final void Function(String nickname, String email, String password) onRegister;

  /// The nickname+password form's submit while it is in "Kirish" mode.
  final void Function(String nickname, String password) onLogin;

  final Future<bool> Function(String email)? onRequestPasswordReset;
  final Future<bool> Function(String email, String code, String newPassword)? onCompletePasswordReset;

  /// False when Google login is unavailable on this platform or unconfigured.
  final bool showGoogle;

  /// Optional platform-native button, used by the browser's Google flow.
  final Widget? googleButton;

  /// Explains why Google sign-in is unavailable on this build.
  final String googleUnavailableMessage;

  /// True while a login request is in flight — every button here must not fire twice.
  final bool busy;

  /// Open the two documents a new account agrees to.
  final VoidCallback? onTerms;
  final VoidCallback? onPrivacyPolicy;

  /// Told each time the box is ticked or cleared: signing up with Google does
  /// not go through this form, but says what was ticked on it.
  final ValueChanged<bool>? onConsent;

  /// Why the server would not open an account under the nickname in the field,
  /// until [onNicknameChanged] says that it is another one.
  final String? nicknameProblem;
  final VoidCallback? onNicknameChanged;

  @override
  State<Onboarding1Screen> createState() => _Onboarding1ScreenState();
}

class _Onboarding1ScreenState extends State<Onboarding1Screen> {
  bool _registering = false;
  bool _resetting = false;
  bool _resetCodeSent = false;
  bool _acceptedTerms = false;
  String _nickname = '';
  String _email = '';
  String _password = '';
  String _resetEmail = '';
  String _resetCode = '';
  String _resetNewPassword = '';

  /// Why the password of a new account will not do. Worked out when it is
  /// submitted, so as not to scold its first letters, and from then on at every
  /// change.
  String? _passwordProblem;

  /// The same for the new password of an old account.
  String? _resetPasswordProblem;
  Timer? _resetResendTimer;
  DateTime? _resetResendAfter;
  int _resetResendSeconds = 0;
  final FocusNode _emailFocus = FocusNode();
  final FocusNode _passwordFocus = FocusNode();

  @override
  void dispose() {
    _resetResendTimer?.cancel();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  bool get _validEmail => RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(_email.trim());
  bool get _validResetEmail => RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(_resetEmail.trim());
  bool get _filledIn =>
      _nickname.trim().isNotEmpty && _password.isNotEmpty && (!_registering || _validEmail);
  bool get _canSubmit => !widget.busy && _filledIn && (!_registering || _acceptedTerms);

  void _submit() {
    if (!_canSubmit) return;
    final nickname = _nickname.trim();
    if (_registering) {
      final problem = PasswordRules.problemWith(_password);
      setState(() => _passwordProblem = problem);
      if (problem == null) widget.onRegister(nickname, _email.trim(), _password);
    } else {
      widget.onLogin(nickname, _password);
    }
  }

  @override
  Widget build(BuildContext context) {
    // The password form's keyboard shrinks the space this screen is given —
    // see Onboarding2Screen for the same fix on the same problem. Before the
    // form existed nothing here ever asked for the keyboard, so the fixed
    // Column never had to scroll.
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: IntrinsicHeight(child: _body(context)),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 6, 24, 20),
      child: Column(
        children: [
          const Spacer(),
          LetterPile.logo(width: 196, height: 134),
          const SizedBox(height: 14),
          Text(
            'WORD\nBATTLE',
            textAlign: TextAlign.center,
            style: WBText.title(size: 38).copyWith(height: 1),
          ),
          const SizedBox(height: 10),
          // The subtitle's measure, written as an inset off the content width
          // rather than as the usual maxWidth clamp: the IntrinsicHeight above
          // measures this column at its full width, and a clamp is invisible to
          // that measurement — the subtitle would be measured at the lines it
          // takes at full width and then drawn as the more it takes at a
          // narrower one. Padding is the one inset it subtracts.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Text(
              "Ingliz so'zlari bilan jonli jang. Raqibingdan tez o'yla, zanjirni uzma.",
              textAlign: TextAlign.center,
              style: WBText.grotesk(size: 16, height: 1.4, color: WBColors.textA(.76)),
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              WBPill(label: '1v1 REAL-TIME', tone: WBTone.blue, size: 13),
              WBPill(label: 'GLICKO-2', tone: WBTone.purple, size: 13),
            ],
          ),
          const Spacer(),
          // A Spacer has no intrinsic height, so the IntrinsicHeight above
          // measures this column as if the two of them were not there — with
          // the keyboard open there is nothing left for them to take and they
          // collapse, leaving the pills sitting on the first field's border.
          // A floor under the one that closes.
          const SizedBox(height: 20),
          _passwordForm(),
          if (!widget.showGoogle) ...[
            const SizedBox(height: 8),
            Text(
              widget.googleUnavailableMessage,
              textAlign: TextAlign.center,
              style: WBText.grotesk(size: 13.5, height: 1.35, color: WBColors.textA(.72)),
            ),
          ],
          if (widget.showGoogle) ...[
            const SizedBox(height: 8),
            _divider(),
            const SizedBox(height: 12),
            widget.googleButton ?? _nativeGoogleButton(),
            const SizedBox(height: 9),
            Text(
              'Tezkor kirish — Google orqali bitta bosishda',
              textAlign: TextAlign.center,
              style: WBText.grotesk(size: 13, color: WBColors.textA(.7)),
            ),
          ],
          if (widget.onDevLogin != null)
            WBTextLink(
              label: 'Dev login',
              onTap: widget.busy ? null : widget.onDevLogin,
              tone: WBTone.silver,
              size: 13,
            ),
        ],
      ),
    );
  }

  Widget _divider() {
    final line = Expanded(child: Container(height: 2, color: WBColors.border));
    return Row(
      children: [
        line,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            'yoki',
            style: WBText.grotesk(size: 13.5, weight: FontWeight.w600, color: WBColors.textA(.68)),
          ),
        ),
        line,
      ],
    );
  }

  /// The native Google button. Browsers use Google's rendered button
  /// through [widget.googleButton], as required by the web sign-in plugin.
  Widget _nativeGoogleButton() {
    return SizedBox(
      height: 56,
      child: Pressable.builder(
        onTap: widget.busy ? null : widget.onGoogle,
        builder: (context, pressed, _) => ChunkyFace(
          face: _googleSurface,
          border: _googleStroke,
          lip: widget.busy ? null : _googleStroke,
          pressed: pressed,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (widget.busy)
                SpinnerRing(
                  size: 22,
                  trackColor: _googleInk.withValues(alpha: .2),
                  activeColor: _googleInk,
                  strokeWidth: 2.5,
                )
              else
                const GoogleLogo(size: 20),
              const SizedBox(width: 11),
              Flexible(
                child: Text(
                  widget.busy ? 'Kirilmoqda…' : 'Google orqali kirish',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WBText.grotesk(size: 16.5, weight: FontWeight.w700, color: _googleInk),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _passwordForm() {
    if (_resetting) return _passwordResetForm();

    final enabled = _canSubmit;
    final nicknameProblem = _registering ? widget.nicknameProblem : null;
    return Column(
      children: [
        _field(
          label: 'TAXALLUS',
          hint: 'masalan, jasur_07',
          value: _nickname,
          onChanged: (v) {
            setState(() => _nickname = v);
            widget.onNicknameChanged?.call();
          },
          textInputAction: TextInputAction.next,
          onSubmitted: (_) => (_registering ? _emailFocus : _passwordFocus).requestFocus(),
          tone: nicknameProblem == null ? null : WBTone.red,
        ),
        if (nicknameProblem != null) _problem(nicknameProblem),
        if (_registering) ...[
          const SizedBox(height: 10),
          _field(
            label: 'EMAIL — TIKLASH UCHUN',
            hint: 'siz@example.com',
            value: _email,
            onChanged: (v) => setState(() => _email = v),
            keyboardType: TextInputType.emailAddress,
            maxLength: 320,
            focusNode: _emailFocus,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _passwordFocus.requestFocus(),
          ),
        ],
        const SizedBox(height: 10),
        _field(
          label: 'PAROL',
          hint: _registering ? PasswordRules.hint : 'parolingiz',
          value: _password,
          onChanged: (v) => setState(() {
            _password = v;
            if (_passwordProblem != null) _passwordProblem = PasswordRules.problemWith(v);
          }),
          obscureText: true,
          fresh: _registering,
          focusNode: _passwordFocus,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
          tone: _passwordProblem == null ? null : WBTone.red,
        ),
        if (_passwordProblem != null) _problem(_passwordProblem!),
        if (!_registering && widget.onRequestPasswordReset != null && widget.onCompletePasswordReset != null)
          Align(
            alignment: Alignment.centerRight,
            child: WBTextLink(
              label: 'Parolni unutdingizmi?',
              size: 13.5,
              onTap: widget.busy
                  ? null
                  : () => setState(() {
                        _resetting = true;
                        _resetCodeSent = false;
                        _resetEmail = '';
                        _resetCode = '';
                        _resetNewPassword = '';
                        _resetPasswordProblem = null;
                        _resetResendTimer?.cancel();
                        _resetResendAfter = null;
                        _resetResendSeconds = 0;
                      }),
            ),
          )
        else
          const SizedBox(height: 14),
        if (_registering) ...[
          TermsConsent(
            accepted: _acceptedTerms,
            onChanged: widget.busy
                ? null
                : (accepted) {
                    setState(() => _acceptedTerms = accepted);
                    widget.onConsent?.call(accepted);
                  },
            onTerms: () => widget.onTerms?.call(),
            onPrivacyPolicy: () => widget.onPrivacyPolicy?.call(),
          ),
          const SizedBox(height: 10),
        ],
        WBButton(
          label: _registering ? "Ro'yxatdan o'tish" : 'Kirish',
          onTap: enabled ? _submit : null,
          tone: WBTone.green,
        ),
        // Said once it is all that is missing: before that the empty fields
        // speak for themselves.
        if (_registering && _filledIn && !_acceptedTerms)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              "Ro'yxatdan o'tish uchun yuqoridagi rozilik belgisini qo'ying",
              textAlign: TextAlign.center,
              style: WBText.grotesk(size: 13, height: 1.35, color: WBTone.orange.text),
            ),
          ),
        const SizedBox(height: 4),
        WBTextLink(
          label: _registering ? 'Akkountingiz bormi? Kirish' : "Akkountingiz yo'qmi? Ro'yxatdan o'tish",
          onTap: widget.busy
              ? null
              : () => setState(() {
                    _registering = !_registering;
                    _passwordProblem = null;
                  }),
        ),
      ],
    );
  }

  Widget _passwordResetForm() {
    return Column(
      children: [
        Text('Parolni tiklash', style: WBText.grotesk(size: 20, weight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(
          'Tasdiqlangan emailingizga bir martalik kod yuboramiz.',
          textAlign: TextAlign.center,
          style: WBText.grotesk(size: 14, height: 1.35, color: WBColors.textA(.74)),
        ),
        const SizedBox(height: 14),
        _field(
          label: 'EMAIL',
          hint: 'siz@example.com',
          value: _resetEmail,
          onChanged: (v) => setState(() => _resetEmail = v),
          enabled: !_resetCodeSent,
          keyboardType: TextInputType.emailAddress,
          maxLength: 320,
          textInputAction: _resetCodeSent ? TextInputAction.next : TextInputAction.done,
          onSubmitted: (_) => _resetCodeSent ? null : _requestResetCode(),
        ),
        if (_resetCodeSent) ...[
          const SizedBox(height: 10),
          Text(
            'Agar bu email akkauntga bog‘langan bo‘lsa, kod yuborildi.',
            textAlign: TextAlign.center,
            style: WBText.grotesk(size: 13, height: 1.35, color: WBTone.green.text),
          ),
          const SizedBox(height: 10),
          _field(
            label: 'EMAILDAGI 8 XONALI KOD',
            hint: '00000000',
            value: _resetCode,
            onChanged: (v) => setState(() => _resetCode = v),
            keyboardType: TextInputType.number,
            maxLength: 8,
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 10),
          _field(
            label: 'YANGI PAROL',
            hint: PasswordRules.hint,
            value: _resetNewPassword,
            onChanged: (v) => setState(() {
              _resetNewPassword = v;
              if (_resetPasswordProblem != null) _resetPasswordProblem = PasswordRules.problemWith(v);
            }),
            obscureText: true,
            fresh: true,
            maxLength: 72,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _completePasswordReset(),
            tone: _resetPasswordProblem == null ? null : WBTone.red,
          ),
          if (_resetPasswordProblem != null) _problem(_resetPasswordProblem!),
          if (_resetResendSeconds > 0)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                'Yangi kodni ${_resetResendSeconds}s dan keyin so‘rashingiz mumkin.',
                textAlign: TextAlign.center,
                style: WBText.grotesk(size: 13, color: WBColors.textA(.72)),
              ),
            )
          else
            WBTextLink(
              label: 'Kodni qayta yuborish',
              size: 13.5,
              onTap: widget.busy ? null : _requestResetCode,
            ),
        ],
        const SizedBox(height: 14),
        WBButton(
          label: _resetCodeSent ? 'Parolni yangilash' : 'Tiklash kodini yuborish',
          tone: WBTone.green,
          onTap: !widget.busy &&
                  _validResetEmail &&
                  (!_resetCodeSent || (_resetCode.trim().length == 8 && _resetNewPassword.isNotEmpty))
              ? (_resetCodeSent ? _completePasswordReset : _requestResetCode)
              : null,
        ),
        const SizedBox(height: 4),
        WBTextLink(
          label: 'Kirishga qaytish',
          onTap: widget.busy
              ? null
              : () => setState(() {
                    _resetting = false;
                    _resetCodeSent = false;
                    _resetResendTimer?.cancel();
                    _resetResendAfter = null;
                    _resetResendSeconds = 0;
                  }),
        ),
      ],
    );
  }

  Future<void> _requestResetCode() async {
    final request = widget.onRequestPasswordReset;
    if (request == null || widget.busy || !_validResetEmail) return;
    final accepted = await request(_resetEmail.trim());
    if (mounted && accepted) {
      setState(() {
        _resetCodeSent = true;
        _resetCode = '';
        _resetResendAfter = DateTime.now().add(const Duration(seconds: 60));
        _resetResendSeconds = 60;
      });
      _resetResendTimer?.cancel();
      _resetResendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        final remaining = _resetResendAfter!.difference(DateTime.now()).inSeconds;
        setState(() {
          _resetResendSeconds = remaining.clamp(0, 60).toInt();
        });
        if (_resetResendSeconds == 0) timer.cancel();
      });
    }
  }

  Future<void> _completePasswordReset() async {
    final complete = widget.onCompletePasswordReset;
    if (complete == null || widget.busy) return;
    final problem = PasswordRules.problemWith(_resetNewPassword);
    setState(() => _resetPasswordProblem = problem);
    if (problem != null || !_validResetEmail || _resetCode.trim().length != 8) return;
    final changed = await complete(_resetEmail.trim(), _resetCode.trim(), _resetNewPassword);
    if (mounted && changed) {
      setState(() {
        _resetting = false;
        _resetCodeSent = false;
        _password = '';
        _resetCode = '';
        _resetNewPassword = '';
        _resetResendTimer?.cancel();
        _resetResendAfter = null;
        _resetResendSeconds = 0;
      });
    }
  }

  /// What is wrong with what is in the field above it.
  Widget _problem(String reason) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          reason,
          textAlign: TextAlign.center,
          style: WBText.grotesk(size: 13, height: 1.35, color: WBTone.red.text),
        ),
      );

  Widget _field({
    required String label,
    required String hint,
    required String value,
    required ValueChanged<String> onChanged,
    bool obscureText = false,
    bool fresh = false,
    bool enabled = true,
    TextInputType? keyboardType,
    int? maxLength,
    TextInputAction textInputAction = TextInputAction.next,
    ValueChanged<String>? onSubmitted,
    FocusNode? focusNode,
    WBTone? tone,
  }) {
    return WBFieldBox(
      label: label,
      tone: tone,
      child: SyncedTextField(
        value: value,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        focusNode: focusNode,
        obscureText: obscureText,
        enabled: enabled,
        keyboardType: keyboardType,
        textCapitalization: TextCapitalization.none,
        autocorrect: false,
        enableSuggestions: false,
        learnFrom: false,
        autofillHints: [
          if (obscureText) fresh ? AutofillHints.newPassword : AutofillHints.password,
        ],
        textInputAction: textInputAction,
        maxLength: maxLength ?? (obscureText ? 72 : 16),
        style: WBText.grotesk(size: 17, weight: FontWeight.w600),
        decoration: InputDecoration(
          counterText: '',
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 2),
          border: InputBorder.none,
          hintText: hint,
          hintStyle: WBText.grotesk(size: 17, weight: FontWeight.w500, color: WBColors.textA(.55)),
        ),
      ),
    );
  }
}
