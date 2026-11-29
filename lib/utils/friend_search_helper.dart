/// Rendering phases for the Friends screen user-search section.
enum FriendSearchPhase {
  idle,
  loading,
  error,
  empty,
  results,
}

/// Pure helpers for normalizing friend search queries, determining clearability,
/// and resolving search UI states consistently across `AppRoot` and `FriendsScreen`.
class FriendSearchHelper {
  FriendSearchHelper._();

  static final RegExp _leadingAt = RegExp(r'^@+');
  static final RegExp _whitespace = RegExp(r'\s+');

  /// Normalizes raw search text for API lookups by trimming surrounding spaces
  /// and stripping leading `@` handles that players often paste from Telegram.
  static String normalizeQuery(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    return trimmed.replaceFirst(_leadingAt, '').trim();
  }

  /// Whether [raw] contains at least one non-empty query character after
  /// normalization (used to decide whether to run/display a server search).
  static bool hasActiveQuery(String raw) => normalizeQuery(raw).isNotEmpty;

  /// Whether the search box contains any characters at all (including spaces),
  /// so the instant clear button stays available to wipe stray whitespace.
  static bool hasClearableText(String raw) => raw.isNotEmpty;

  /// Resolves the UI phase for the search results section from current state.
  static FriendSearchPhase resolvePhase({
    required String query,
    required bool loading,
    String? error,
    required int resultsCount,
  }) {
    if (!hasActiveQuery(query)) {
      return FriendSearchPhase.idle;
    }
    if (loading) {
      return FriendSearchPhase.loading;
    }
    if (error != null && error.trim().isNotEmpty) {
      return FriendSearchPhase.error;
    }
    if (resultsCount <= 0) {
      return FriendSearchPhase.empty;
    }
    return FriendSearchPhase.results;
  }

  /// Formats a query snippet for display inside the empty-search card while
  /// preventing long inputs from wrapping awkwardly on narrow `360dp` screens.
  static String formatEmptyQueryLabel(String raw, {int maxChars = 24}) {
    final normalized = normalizeQuery(raw).replaceAll(_whitespace, ' ');
    final base = normalized.isNotEmpty ? normalized : raw.trim();
    if (base.isEmpty) return '';
    if (maxChars <= 1 || base.length <= maxChars) return base;
    return '${base.substring(0, maxChars - 1)}…';
  }
}
