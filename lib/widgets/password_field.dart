import 'package:flutter/material.dart';

import '../theme.dart';

/// How the fields of the profile screen look: the label inside, then over it.
InputDecoration formFieldLook(String label, {Widget? suffixIcon, bool wrong = false}) {
  OutlineInputBorder outline(Color color) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: color, width: 2),
      );
  final resting = outline(wrong ? WBTone.red.edge : WBColors.border);
  return InputDecoration(
    labelText: label,
    labelStyle: WBText.grotesk(size: 15.5, weight: FontWeight.w500, color: WBColors.textA(.62)),
    floatingLabelStyle: WBText.grotesk(size: 15.5, weight: FontWeight.w700, color: WBTone.blue.text),
    counterText: '',
    filled: true,
    fillColor: WBColors.bgElevated,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    enabledBorder: resting,
    disabledBorder: resting,
    focusedBorder: outline(wrong ? WBTone.red.fill : WBTone.blue.fill),
    suffixIcon: suffixIcon,
  );
}

/// A password being typed, with an eye to look at it by.
///
/// The keyboard is asked to suggest nothing and to learn nothing from it, seen
/// or not, while the phone's password manager may fill it in.
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.label,
    this.fresh = false,
    this.enabled = true,
    this.problem,
    this.onChanged,
    this.onSubmitted,
    this.textInputAction = TextInputAction.next,
  });

  final TextEditingController controller;
  final String label;

  /// Whether it is one being thought up, rather than the one there is.
  final bool fresh;
  final bool enabled;

  /// What is wrong with it, in words to show underneath.
  final String? problem;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final TextInputAction textInputAction;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) {
    final problem = widget.problem;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: widget.controller,
          enabled: widget.enabled,
          obscureText: !_shown,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          autofillHints: [widget.fresh ? AutofillHints.newPassword : AutofillHints.password],
          textInputAction: widget.textInputAction,
          maxLength: 72,
          onChanged: widget.onChanged,
          onSubmitted: widget.onSubmitted,
          style: WBText.grotesk(size: 16, weight: FontWeight.w600),
          decoration: formFieldLook(
            widget.label,
            wrong: problem != null,
            suffixIcon: IconButton(
              tooltip: _shown ? 'Parolni yashirish' : "Parolni ko'rsatish",
              onPressed: () => setState(() => _shown = !_shown),
              icon: Icon(
                _shown ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                size: 22,
                color: WBColors.textA(.62),
              ),
            ),
          ),
        ),
        if (problem != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(problem, style: WBText.grotesk(size: 13, height: 1.35, color: WBTone.red.text)),
          ),
      ],
    );
  }
}
