import 'package:flutter/material.dart';

import '../theme.dart';
import '../utils/password_rules.dart';
import 'password_field.dart';
import 'primary_button.dart';
import 'wb_card.dart';

/// What came of asking for another password: [changed], or what the server had
/// against one of the two that were typed. Neither when it was something else,
/// which the app says for itself.
typedef PasswordChange = ({bool changed, String? currentProblem, String? newProblem});

/// "Parolni o'zgartirish", folded away until it is asked for: the password there
/// is, and the new one twice.
class ChangePasswordCard extends StatefulWidget {
  const ChangePasswordCard({super.key, required this.onChange, this.busy = false});

  final Future<PasswordChange> Function(String current, String fresh) onChange;
  final bool busy;

  @override
  State<ChangePasswordCard> createState() => _ChangePasswordCardState();
}

class _ChangePasswordCardState extends State<ChangePasswordCard> {
  final TextEditingController _current = TextEditingController();
  final TextEditingController _fresh = TextEditingController();
  final TextEditingController _again = TextEditingController();
  bool _open = false;
  String? _currentProblem;
  String? _freshProblem;
  String? _againProblem;

  @override
  void dispose() {
    _current.dispose();
    _fresh.dispose();
    _again.dispose();
    super.dispose();
  }

  void _fold() => setState(() {
        _open = false;
        _current.clear();
        _fresh.clear();
        _again.clear();
        _currentProblem = _freshProblem = _againProblem = null;
      });

  bool get _filledIn => _current.text.isNotEmpty && _fresh.text.isNotEmpty && _again.text.isNotEmpty;

  Future<void> _submit() async {
    if (widget.busy || !_filledIn) return;
    setState(() {
      _currentProblem = null;
      _freshProblem = PasswordRules.problemWith(_fresh.text);
      _againProblem = _fresh.text == _again.text ? null : 'Parollar bir xil emas';
    });
    if (_freshProblem != null || _againProblem != null) return;
    final change = await widget.onChange(_current.text, _fresh.text);
    if (!mounted) return;
    if (change.changed) {
      _fold();
      return;
    }
    setState(() {
      _currentProblem = change.currentProblem;
      _freshProblem = change.newProblem;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_open) {
      return WBButton.quiet(
        label: "Parolni o'zgartirish",
        onTap: widget.busy ? null : () => setState(() => _open = true),
        height: 52,
        fontSize: 16,
      );
    }
    return WBCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            "Parol o'zgargach, boshqa qurilmalar akkauntdan chiqariladi. Bu qurilmada davom etasiz.",
            style: WBText.grotesk(size: 14.5, height: 1.4, color: WBColors.textA(.76)),
          ),
          const SizedBox(height: 14),
          PasswordField(
            controller: _current,
            label: 'Joriy parol',
            enabled: !widget.busy,
            problem: _currentProblem,
            onChanged: (_) => setState(() => _currentProblem = null),
          ),
          const SizedBox(height: 12),
          PasswordField(
            controller: _fresh,
            label: 'Yangi parol',
            fresh: true,
            enabled: !widget.busy,
            problem: _freshProblem,
            // Once something was wrong it follows the typing, as on the sign-up
            // form.
            onChanged: (value) => setState(() {
              if (_freshProblem != null) _freshProblem = PasswordRules.problemWith(value);
            }),
          ),
          if (_freshProblem == null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                PasswordRules.hint,
                style: WBText.grotesk(size: 13, height: 1.35, color: WBColors.textA(.68)),
              ),
            ),
          const SizedBox(height: 12),
          PasswordField(
            controller: _again,
            label: 'Yangi parol yana bir marta',
            fresh: true,
            enabled: !widget.busy,
            problem: _againProblem,
            onChanged: (_) => setState(() => _againProblem = null),
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: WBButton.quiet(
                  label: 'Bekor qilish',
                  onTap: widget.busy ? null : _fold,
                  height: 50,
                  fontSize: 15.5,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: WBButton(
                  label: widget.busy ? 'Saqlanmoqda…' : 'Saqlash',
                  onTap: widget.busy || !_filledIn ? null : _submit,
                  tone: WBTone.green,
                  height: 50,
                  fontSize: 15.5,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
