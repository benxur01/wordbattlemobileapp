/// A failure the UI can show: either the server's own `{code, message}` error
/// or a transport problem.
class ApiException implements Exception {
  ApiException(this.code, this.message, {this.statusCode});

  factory ApiException.network([Object? cause]) =>
      ApiException('network', "Serverga ulanib bo'lmadi — internetni tekshiring", statusCode: null)
        ..cause = cause;

  /// Something was there to connect to, and the server did not answer: it is
  /// asleep, starting, or in trouble. The internet connection is not what is wrong.
  factory ApiException.noAnswer([Object? cause]) => ApiException('no_answer', noAnswerMessage)..cause = cause;

  static const noAnswerMessage =
      "Server javob bermayapti — uyg'onayotgan bo'lishi mumkin. Birozdan keyin qayta urinib ko'ring";

  /// The player who asked has signed out before the answer came — see
  /// `ApiClient`. Nobody is waiting for it, so it is not worth a word either.
  factory ApiException.signedOut() => ApiException('signed_out', 'Sessiya tugadi');

  final String code;
  final String message;
  final int? statusCode;
  Object? cause;

  bool get isAfterSignOut => code == 'signed_out';

  bool get isUnauthorized => statusCode == 401;

  /// True when it was not the server that answered, if anybody did: nothing came
  /// in time, or what stands in front of the server said that it is not up. It
  /// is worth asking again. The server's own errors carry a code of their own.
  bool get isNoAnswer => const {'no_answer', 'http_502', 'http_503', 'http_504'}.contains(code);

  /// True when the failure means the session is over rather than that one call
  /// went wrong. A 401 is the obvious case; `user_not_found` is the other one —
  /// the account was deleted, so the token is signed correctly but names
  /// nobody. Anything else — a timeout, a refused connection, a 500 — says
  /// nothing about the token, and must never be treated as a logout.
  bool get endsSession => isUnauthorized || code == 'user_not_found';

  /// True when what is wrong is the player's present password, sent along with
  /// something else that is worth more than an unlocked phone.
  bool get isAboutPassword => code == 'wrong_password' || code == 'password_required';

  @override
  String toString() => 'ApiException($code, $message)';
}
