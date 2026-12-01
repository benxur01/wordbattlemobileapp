/// Shared formatting helpers for match end-reason codes and relative dates
/// across `HistoryScreen` and `FriendHeadToHeadSheet`.
class MatchFormat {
  MatchFormat._();

  static const _months = [
    'yanvar',
    'fevral',
    'mart',
    'aprel',
    'may',
    'iyun',
    'iyul',
    'avgust',
    'sentabr',
    'oktabr',
    'noyabr',
    'dekabr',
  ];

  /// Converts a lowercased `MatchEntity.EndReason` wire code into Uzbek.
  static String endReason(String code) => switch (code) {
        'words_limit' => "So'z chegarasi",
        'timeout' => 'Vaqt tugadi',
        'forfeit' => 'Taslim',
        'no_moves' => "So'z topolmadi",
        _ => 'Jang tugadi',
      };

  /// Formats a UTC match timestamp in local time ("bugun", "kecha", or day/month).
  static String dateLabel(DateTime at, {DateTime? now}) {
    final local = at.toLocal();
    final ref = (now ?? DateTime.now()).toLocal();
    final days = DateTime(ref.year, ref.month, ref.day)
        .difference(DateTime(local.year, local.month, local.day))
        .inDays;
    if (days == 0) return 'bugun';
    if (days == 1) return 'kecha';
    final date = '${local.day} ${_months[local.month - 1]}';
    return local.year == ref.year ? date : '$date ${local.year}';
  }
}
