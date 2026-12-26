/// Wire models mirroring the backend DTOs. Field names match the JSON exactly,
/// so a change on either side shows up as a missing key rather than silently
/// wrong data.
library;

class UserDto {
  const UserDto({
    required this.id,
    required this.nickname,
    required this.displayName,
    required this.initial,
    required this.city,
    required this.rating,
    required this.streakDays,
    this.provisional = false,
  });

  factory UserDto.fromJson(Map<String, dynamic> json) => UserDto(
        id: json['id'] as int,
        nickname: json['nickname'] as String?,
        displayName: json['displayName'] as String?,
        initial: (json['initial'] as String?) ?? '?',
        city: json['city'] as String?,
        rating: (json['rating'] as num?)?.toInt() ?? 0,
        streakDays: (json['streakDays'] as num?)?.toInt() ?? 0,
        provisional: json['provisional'] as bool? ?? false,
      );

  final int id;
  final String? nickname;
  final String? displayName;
  final String initial;
  final String? city;
  final int rating;
  final int streakDays;

  /// Whether [rating] is still too uncertain to read as a placement — a fresh
  /// account, or one that has barely played. The server derives it from the
  /// Glicko-2 deviation; the app only draws a `ProvisionalBadge` beside the
  /// number.
  final bool provisional;

  /// The same player after a duel, as its result states them. It says nothing of
  /// [provisional], which stays until the server next sends the player whole.
  UserDto afterDuel({required int rating, required int streakDays}) => UserDto(
        id: id,
        nickname: nickname,
        displayName: displayName,
        initial: initial,
        city: city,
        rating: rating,
        streakDays: streakDays,
        provisional: provisional,
      );

  /// The name every screen draws. The server labels the players it cannot name
  /// — a deleted opponent arrives as "O'chirilgan akkaunt" — so this last
  /// fallback is for a live account with no nickname yet and no name from
  /// Google. Rare, but it is still a person the app has to address in Uzbek.
  String get label => nickname ?? displayName ?? "O'yinchi";
}

class NicknameCheck {
  const NicknameCheck({required this.available, this.reason, this.suggestions = const []});

  factory NicknameCheck.fromJson(Map<String, dynamic> json) => NicknameCheck(
        available: json['available'] as bool? ?? false,
        reason: json['reason'] as String?,
        suggestions: ((json['suggestions'] as List?) ?? const []).map((e) => e as String).toList(),
      );

  final bool available;
  final String? reason;
  final List<String> suggestions;
}

class RatingPoint {
  const RatingPoint(this.at, this.rating);

  /// A date that will not parse costs this point its label, not the screen.
  ///
  /// `DateTime.parse` throws, and a throw here came out of `_loadProfile` —
  /// which catches `ApiException` and nothing else — through an `unawaited`
  /// future, leaving the profile spinning forever over a rating history the
  /// server had already sent. The chart is drawn from the ratings and only the
  /// first and last points are ever labelled with a day, so a today that should
  /// have said last Tuesday is a far smaller lie than a screen that never
  /// loads.
  factory RatingPoint.fromJson(Map<String, dynamic> json) => RatingPoint(
        DateTime.tryParse(json['at'] as String? ?? '') ?? DateTime.now(),
        (json['rating'] as num).toInt(),
      );

  final DateTime at;
  final int rating;
}

class BadgeDto {
  const BadgeDto({
    required this.code,
    required this.label,
    required this.unlocked,
    required this.progress,
    required this.target,
  });

  factory BadgeDto.fromJson(Map<String, dynamic> json) => BadgeDto(
        code: json['code'] as String,
        label: json['label'] as String,
        unlocked: json['unlocked'] as bool? ?? false,
        progress: (json['progress'] as num?)?.toInt() ?? 0,
        target: (json['target'] as num?)?.toInt() ?? 0,
      );

  final String code;
  final String label;
  final bool unlocked;
  final int progress;
  final int target;
}

class ProfileDto {
  const ProfileDto({
    required this.user,
    required this.globalRank,
    required this.battles,
    required this.wins,
    required this.winPercent,
    required this.longestChain,
    required this.wordsLearned,
    required this.streakDays,
    required this.weeklyDelta,
    required this.ratingHistory,
    required this.badges,
  });

  factory ProfileDto.fromJson(Map<String, dynamic> json) => ProfileDto(
        user: UserDto.fromJson(json['user'] as Map<String, dynamic>),
        globalRank: (json['globalRank'] as num?)?.toInt() ?? 0,
        battles: (json['battles'] as num?)?.toInt() ?? 0,
        wins: (json['wins'] as num?)?.toInt() ?? 0,
        winPercent: (json['winPercent'] as num?)?.toInt() ?? 0,
        longestChain: (json['longestChain'] as num?)?.toInt() ?? 0,
        wordsLearned: (json['wordsLearned'] as num?)?.toInt() ?? 0,
        streakDays: (json['streakDays'] as num?)?.toInt() ?? 0,
        weeklyDelta: (json['weeklyDelta'] as num?)?.toInt() ?? 0,
        ratingHistory: ((json['ratingHistory'] as List?) ?? const [])
            .map((e) => RatingPoint.fromJson(e as Map<String, dynamic>))
            .toList(),
        badges: ((json['badges'] as List?) ?? const [])
            .map((e) => BadgeDto.fromJson(e as Map<String, dynamic>))
            .toList(),
      );

  final UserDto user;
  final int globalRank;
  final int battles;
  final int wins;
  final int winPercent;
  final int longestChain;
  final int wordsLearned;
  final int streakDays;
  final int weeklyDelta;
  final List<RatingPoint> ratingHistory;
  final List<BadgeDto> badges;
}

class FriendDto {
  const FriendDto({required this.user, required this.online, required this.inBattle, this.lastSeenAt});

  factory FriendDto.fromJson(Map<String, dynamic> json) => FriendDto(
        user: UserDto.fromJson(json['user'] as Map<String, dynamic>),
        online: json['online'] as bool? ?? false,
        inBattle: json['inBattle'] as bool? ?? false,
        // A date that will not parse is treated as one that was not sent, which
        // this field already has an answer for: [status] says "oflayn" and the
        // friends list draws as it always does. Nothing here is worth throwing
        // out of `_refreshSocial` for.
        lastSeenAt: DateTime.tryParse(json['lastSeenAt'] as String? ?? ''),
      );

  final UserDto user;
  final bool online;
  final bool inBattle;
  final DateTime? lastSeenAt;

  /// The status line under the nickname on the friends screen.
  String get status {
    if (inBattle) return 'onlayn · jangda';
    if (online) return 'onlayn · jangga tayyor';
    final seen = lastSeenAt;
    if (seen == null) return 'oflayn';
    final gap = DateTime.now().difference(seen);
    if (gap.isNegative || gap.inMinutes < 1) return 'hozirgina';
    if (gap.inMinutes < 60) return '${gap.inMinutes} daqiqa oldin';
    if (gap.inHours < 24) return '${gap.inHours} soat oldin';
    return '${gap.inDays} kun oldin';
  }
}

class FriendRequestDto {
  const FriendRequestDto({required this.id, required this.user, required this.mutualFriends});

  factory FriendRequestDto.fromJson(Map<String, dynamic> json) => FriendRequestDto(
        id: json['id'] as int,
        user: UserDto.fromJson(json['user'] as Map<String, dynamic>),
        mutualFriends: (json['mutualFriends'] as num?)?.toInt() ?? 0,
      );

  final int id;
  final UserDto user;
  final int mutualFriends;

  String get meta => mutualFriends > 0
      ? "${user.rating} · $mutualFriends umumiy do'st"
      : '${user.rating}';
}

/// Why a player is being reported — the server's `UserReport.Reason`, sent by
/// [wire] name. [label] is what the report dialog offers.
enum ReportReason {
  spam('SPAM', 'Spam'),
  abuse('ABUSE', 'Haqorat yoki tahdid'),
  cheating('CHEATING', "Nohaq o'yin (cheat, bot)"),
  inappropriateName('INAPPROPRIATE_NAME', 'Nomaqbul taxallus'),
  other('OTHER', 'Boshqa sabab');

  const ReportReason(this.wire, this.label);

  final String wire;
  final String label;
}

/// Where in the app a report was filed from — the server's `UserReport.Context`,
/// sent as [name]. A duel's chat is never stored, so this is part of what a
/// moderator has to go on.
enum ReportContext { chat, duel, profile }

/// One player this account has blocked — a row of the profile's blocked list.
class BlockedUserDto {
  const BlockedUserDto({required this.user, this.blockedAt});

  factory BlockedUserDto.fromJson(Map<String, dynamic> json) => BlockedUserDto(
        user: UserDto.fromJson(json['user'] as Map<String, dynamic>),
        // A label and nothing more, so a date that will not parse is treated
        // as one that was not sent — the same trade [FriendDto.lastSeenAt] makes.
        blockedAt: DateTime.tryParse(json['blockedAt'] as String? ?? ''),
      );

  final UserDto user;
  final DateTime? blockedAt;
}

class LeaderboardRow {
  const LeaderboardRow({required this.rank, required this.user, required this.self});

  factory LeaderboardRow.fromJson(Map<String, dynamic> json) => LeaderboardRow(
        rank: (json['rank'] as num).toInt(),
        user: UserDto.fromJson(json['user'] as Map<String, dynamic>),
        self: json['self'] as bool? ?? false,
      );

  final int rank;
  final UserDto user;
  final bool self;
}

class LeaderboardDto {
  const LeaderboardDto({required this.rows, this.me});

  factory LeaderboardDto.fromJson(Map<String, dynamic> json) => LeaderboardDto(
        rows: ((json['rows'] as List?) ?? const [])
            .map((e) => LeaderboardRow.fromJson(e as Map<String, dynamic>))
            .toList(),
        me: json['me'] == null ? null : LeaderboardRow.fromJson(json['me'] as Map<String, dynamic>),
      );

  final List<LeaderboardRow> rows;
  final LeaderboardRow? me;
}

class PracticeWordDto {
  const PracticeWordDto({required this.word, required this.ipa, required this.meaning});

  factory PracticeWordDto.fromJson(Map<String, dynamic> json) => PracticeWordDto(
        word: json['word'] as String,
        ipa: (json['ipa'] as String?) ?? '',
        meaning: json['meaning'] as String,
      );

  final String word;
  final String ipa;
  final String meaning;
}

class PracticeCheckDto {
  const PracticeCheckDto({required this.valid, this.reason});

  factory PracticeCheckDto.fromJson(Map<String, dynamic> json) => PracticeCheckDto(
        valid: json['valid'] as bool? ?? false,
        reason: json['reason'] as String?,
      );

  final bool valid;
  final String? reason;
}

/// Curated rare-letter practice drill prompt and starter hints (`x`, `q`).
class RareLetterDrillDto {
  const RareLetterDrillDto({
    required this.letter,
    required this.badge,
    required this.title,
    required this.subtitle,
    required this.tip,
    required this.promptWord,
    required this.promptIpa,
    required this.promptMeaning,
    required this.targetCount,
    required this.hints,
  });

  factory RareLetterDrillDto.fromJson(Map<String, dynamic> json) => RareLetterDrillDto(
        letter: (json['letter'] as String? ?? 'x').trim().toLowerCase(),
        badge: (json['badge'] as String?) ?? '',
        title: (json['title'] as String?) ?? '',
        subtitle: (json['subtitle'] as String?) ?? '',
        tip: (json['tip'] as String?) ?? '',
        promptWord: (json['promptWord'] as String?) ?? '',
        promptIpa: (json['promptIpa'] as String?) ?? '',
        promptMeaning: (json['promptMeaning'] as String?) ?? '',
        targetCount: (json['targetCount'] as num?)?.toInt() ?? 5,
        hints: ((json['hints'] as List?) ?? const [])
            .whereType<String>()
            .toList(),
      );

  final String letter;
  final String badge;
  final String title;
  final String subtitle;
  final String tip;
  final String promptWord;
  final String promptIpa;
  final String promptMeaning;
  final int targetCount;
  final List<String> hints;

  String get normalizedLetter => letter.isEmpty ? 'x' : letter[0].toLowerCase();
  String get upperLetter => normalizedLetter.toUpperCase();
}

/// Personal bookmarked word in the player's favorite dictionary.
class FavoriteWordDto {
  const FavoriteWordDto({
    required this.word,
    this.ipa = '',
    this.meaning = '',
    this.savedAt,
  });

  factory FavoriteWordDto.fromJson(Map<String, dynamic> json) {
    final rawSavedAt = json['savedAt'] as String?;
    return FavoriteWordDto(
      word: ((json['word'] as String?) ?? '').trim().toLowerCase(),
      ipa: (json['ipa'] as String?) ?? '',
      meaning: (json['meaning'] as String?) ?? '',
      savedAt: rawSavedAt == null ? null : DateTime.tryParse(rawSavedAt),
    );
  }

  Map<String, dynamic> toJson() => {
        'word': word,
        'ipa': ipa,
        'meaning': meaning,
        if (savedAt != null) 'savedAt': savedAt!.toUtc().toIso8601String(),
      };

  final String word;
  final String ipa;
  final String meaning;
  final DateTime? savedAt;
}

/// One topic a bot duel can be played inside. [id] is what `queue.bot` carries;
/// [name] is the Uzbek label the server sends ready to draw.
class WordThemeDto {
  const WordThemeDto({required this.id, required this.name});

  factory WordThemeDto.fromJson(Map<String, dynamic> json) => WordThemeDto(
        id: json['id'] as String,
        name: json['name'] as String,
      );

  final String id;
  final String name;
}

/// One finished duel in the history list.
class MatchSummaryDto {
  const MatchSummaryDto({
    required this.id,
    required this.opponent,
    required this.botOpponent,
    required this.won,
    required this.rated,
    required this.delta,
    required this.ratingAfter,
    required this.chainLength,
    required this.endReason,
    required this.finishedAt,
  });

  factory MatchSummaryDto.fromJson(Map<String, dynamic> json) => MatchSummaryDto(
        id: (json['id'] as num).toInt(),
        opponent: UserDto.fromJson(json['opponent'] as Map<String, dynamic>),
        botOpponent: json['botOpponent'] as bool? ?? false,
        won: json['won'] as bool? ?? false,
        rated: json['rated'] as bool? ?? false,
        delta: (json['delta'] as num?)?.toInt() ?? 0,
        ratingAfter: (json['ratingAfter'] as num?)?.toInt() ?? 0,
        chainLength: (json['chainLength'] as num?)?.toInt() ?? 0,
        endReason: json['endReason'] as String? ?? '',
        // Same trade as [RatingPoint]: the date is a label on a row — "bugun",
        // "kecha", a day and a month — and one row wearing the wrong one is
        // worth far less than the whole history screen sitting on its spinner
        // because a single battle came back with a date this cannot read.
        finishedAt: DateTime.tryParse(json['finishedAt'] as String? ?? '') ?? DateTime.now(),
      );

  final int id;
  final UserDto opponent;
  final bool botOpponent;
  final bool won;
  final bool rated;
  final int delta;
  final int ratingAfter;
  final int chainLength;
  final String endReason;
  final DateTime finishedAt;
}

/// A finished duel with its full chain, for the replay view.
class MatchDetailDto {
  const MatchDetailDto({required this.summary, required this.chain});

  factory MatchDetailDto.fromJson(Map<String, dynamic> json) => MatchDetailDto(
        summary: MatchSummaryDto.fromJson(json['summary'] as Map<String, dynamic>),
        chain: ((json['chain'] as List?) ?? const [])
            .map((e) => MatchWordDto.fromJson(e as Map<String, dynamic>))
            .toList(),
      );

  final MatchSummaryDto summary;
  final List<MatchWordDto> chain;
}

class MatchWordDto {
  const MatchWordDto({required this.word, required this.mine, required this.spentMs});

  factory MatchWordDto.fromJson(Map<String, dynamic> json) => MatchWordDto(
        word: json['word'] as String,
        mine: json['mine'] as bool? ?? false,
        spentMs: (json['spentMs'] as num?)?.toInt() ?? 0,
      );

  final String word;
  final bool mine;
  final int spentMs;
}

/// Lifetime head-to-head scoreline and recent duels against one friend.
class HeadToHeadDto {
  const HeadToHeadDto({
    required this.opponent,
    required this.totalMatches,
    required this.wins,
    required this.losses,
    required this.myStreak,
    required this.opponentStreak,
    required this.bestChain,
    required this.recentMatches,
  });

  factory HeadToHeadDto.fromJson(Map<String, dynamic> json) {
    final opponentRaw = json['opponent'];
    final opponent = opponentRaw is Map<String, dynamic>
        ? UserDto.fromJson(opponentRaw)
        : UserDto.fromJson(Map<String, dynamic>.from(opponentRaw as Map));
    return HeadToHeadDto(
      opponent: opponent,
      totalMatches: (json['totalMatches'] as num?)?.toInt() ?? 0,
      wins: (json['wins'] as num?)?.toInt() ?? 0,
      losses: (json['losses'] as num?)?.toInt() ?? 0,
      myStreak: (json['myStreak'] as num?)?.toInt() ?? 0,
      opponentStreak: (json['opponentStreak'] as num?)?.toInt() ?? 0,
      bestChain: (json['bestChain'] as num?)?.toInt() ?? 0,
      recentMatches: ((json['recentMatches'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => MatchSummaryDto.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }

  final UserDto opponent;
  final int totalMatches;
  final int wins;
  final int losses;
  final int myStreak;
  final int opponentStreak;
  final int bestChain;
  final List<MatchSummaryDto> recentMatches;
}
