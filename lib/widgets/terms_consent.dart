import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../theme.dart';
import 'primary_button.dart';
import 'wb_controls.dart';
import 'wb_sheet.dart';

/// The box a new account needs ticked, with both documents a tap away. It is
/// for the player to tick: it never starts out that way.
class TermsConsent extends StatefulWidget {
  const TermsConsent({
    super.key,
    required this.accepted,
    required this.onChanged,
    required this.onTerms,
    required this.onPrivacyPolicy,
  });

  final bool accepted;

  /// Null while it cannot be changed.
  final ValueChanged<bool>? onChanged;
  final VoidCallback onTerms;
  final VoidCallback onPrivacyPolicy;

  @override
  State<TermsConsent> createState() => _TermsConsentState();
}

class _TermsConsentState extends State<TermsConsent> {
  late final _terms = TapGestureRecognizer()..onTap = () => widget.onTerms();
  late final _privacy = TapGestureRecognizer()..onTap = () => widget.onPrivacyPolicy();

  @override
  void dispose() {
    _terms.dispose();
    _privacy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final onChanged = widget.onChanged;
    final link = TextStyle(
      color: WBTone.blue.text,
      fontWeight: FontWeight.w700,
      decoration: TextDecoration.underline,
      decorationColor: WBTone.blue.text,
    );
    void toggle() => onChanged?.call(!widget.accepted);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // To a screen reader the box and the two links are three things.
      excludeFromSemantics: true,
      onTap: onChanged == null ? null : toggle,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Semantics(
              container: true,
              checked: widget.accepted,
              enabled: onChanged != null,
              label: 'Shartlarga roziman',
              onTap: onChanged == null ? null : toggle,
              child: WBCheckBox(checked: widget.accepted),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: 'Foydalanish shartlari', style: link, recognizer: _terms),
                    const TextSpan(text: ' va '),
                    TextSpan(text: 'maxfiylik siyosatiga', style: link, recognizer: _privacy),
                    const TextSpan(text: ' roziman'),
                  ],
                ),
                style: WBText.grotesk(size: 14.5, height: 1.45, color: WBColors.textA(.86)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Asked when Google has let somebody in who has no account here yet. Pops with
/// true once they agree; anything else leaves the account unopened.
class TermsDialog extends StatefulWidget {
  const TermsDialog({super.key, required this.onTerms, required this.onPrivacyPolicy});

  final VoidCallback onTerms;
  final VoidCallback onPrivacyPolicy;

  @override
  State<TermsDialog> createState() => _TermsDialogState();
}

class _TermsDialogState extends State<TermsDialog> {
  bool _accepted = false;

  @override
  Widget build(BuildContext context) {
    return WBDialog(
      title: 'Yangi akkaunt',
      actions: [
        WBButton(
          label: 'Akkaunt ochish',
          onTap: _accepted ? () => Navigator.of(context).pop(true) : null,
          tone: WBTone.green,
          height: 52,
        ),
        WBButton.quiet(label: 'Bekor qilish', onTap: () => Navigator.of(context).pop(false), height: 52),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WBDialog.message("Bu Google hisobi bilan hali o'ynalmagan. Akkaunt ochish uchun shartlarga rozilik bering."),
          const SizedBox(height: 10),
          TermsConsent(
            accepted: _accepted,
            onChanged: (accepted) => setState(() => _accepted = accepted),
            onTerms: widget.onTerms,
            onPrivacyPolicy: widget.onPrivacyPolicy,
          ),
        ],
      ),
    );
  }
}
