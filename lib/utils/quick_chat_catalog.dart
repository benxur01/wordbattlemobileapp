/// A predefined one-tap chat message bubble available inside live duels.
class QuickChatPhrase {
  const QuickChatPhrase({
    required this.id,
    required this.emoji,
    required this.message,
    this.teamOnly = false,
  });

  final String id;
  final String emoji;
  final String message;
  final bool teamOnly;
}

/// Curated canned chat messages and validation helpers aligned with the
/// server's 200-character limit and 400ms social frame throttle.
class QuickChatCatalog {
  QuickChatCatalog._();

  static const int maxLength = 200;
  static const Duration defaultCooldown = Duration(milliseconds: 450);

  static const List<QuickChatPhrase> _all = [
    QuickChatPhrase(id: 'good_luck', emoji: '🍀', message: 'Omad!'),
    QuickChatPhrase(id: 'great_word', emoji: '🔥', message: "Ajoyib so'z!"),
    QuickChatPhrase(id: 'team_partner', emoji: '💪', message: "Sherik, zo'r!", teamOnly: true),
    QuickChatPhrase(id: 'nice_move', emoji: '👏', message: 'Qoyil!'),
    QuickChatPhrase(id: 'thinking', emoji: '🤔', message: "O'ylayapman..."),
    QuickChatPhrase(id: 'team_win', emoji: '🎯', message: 'Yutamiz!', teamOnly: true),
    QuickChatPhrase(id: 'hurry', emoji: '⚡', message: 'Tezroq!'),
    QuickChatPhrase(id: 'good_game', emoji: '🤝', message: "Yaxshi o'yin!"),
  ];

  /// Returns canned chat phrases suited for either 1v1 or 2v2 duels.
  static List<QuickChatPhrase> forDuel({bool isTeam = false}) => List.unmodifiable(
        isTeam ? _all : _all.where((p) => !p.teamOnly),
      );

  /// Normalizes a candidate message, returning null when blank or oversized.
  static String? normalizeMessage(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.length > maxLength) return null;
    return trimmed;
  }
}

/// Client-side throttle tracker preventing accidental double-taps from
/// triggering the server's 400ms social frame drop.
class QuickChatCooldown {
  QuickChatCooldown({this.duration = QuickChatCatalog.defaultCooldown});

  final Duration duration;
  DateTime? _lastSentAt;

  bool canSend(DateTime now) => remaining(now) == Duration.zero;

  Duration remaining(DateTime now) {
    final last = _lastSentAt;
    if (last == null) return Duration.zero;
    final elapsed = now.difference(last);
    if (elapsed.isNegative) return Duration.zero;
    final left = duration - elapsed;
    return left.isNegative ? Duration.zero : left;
  }

  /// Marks a send attempt at [now] if cooled down, returning whether allowed.
  bool tryAcquire(DateTime now) {
    if (!canSend(now)) return false;
    _lastSentAt = now;
    return true;
  }

  void reset() {
    _lastSentAt = null;
  }
}
