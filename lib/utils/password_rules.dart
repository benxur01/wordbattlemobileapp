import 'dart:convert';

/// Pure checks for a new password. They are the server's own — the same rules,
/// in the same order and words as `UserService.validatePassword` — so that a
/// player hears what is wrong without waiting for a refusal. The server still
/// has the last word: it also turns down the commonest passwords and the
/// player's own nickname.
///
/// They are for a password being chosen, and never for one being signed in with.
/// Accounts are older than the rules, and theirs may be shorter.
class PasswordRules {
  PasswordRules._();

  static const int minLength = 8;
  static const int maxBytes = 72;

  /// The rules in short, for beside the field.
  static const String hint = 'kamida $minLength ta belgi, harf va raqam';

  static final RegExp _letter = RegExp(r'\p{L}', unicode: true);
  static final RegExp _digit = RegExp(r'\p{Nd}', unicode: true);

  /// What is wrong with [password], in words to show under its field, or null
  /// when it will do.
  static String? problemWith(String password) {
    if (password.trim().length < minLength) return "Parol kamida $minLength ta belgidan iborat bo'lishi kerak";
    // Bytes rather than characters: a Cyrillic letter takes two.
    if (utf8.encode(password).length > maxBytes) return 'Parol hajmi $maxBytes baytdan oshmasin';
    if (!_letter.hasMatch(password) || !_digit.hasMatch(password)) {
      return "Parolda kamida bitta harf va bitta raqam bo'lishi kerak";
    }
    return null;
  }
}
