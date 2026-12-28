/// Wire models for the tournament feature, mirroring the backend's
/// `TournamentSummaryDto` / `TournamentInviteDto` / `TournamentMatchPromptDto`
/// / `TournamentDetailDto` field for field — see `lib/api/models.dart`'s own
/// note for why the shapes match the JSON exactly.
library;

import 'models.dart';

/// The lobby's "an active tournament exists" discovery card, and the browse
/// screen's own row.
class TournamentSummary {
  const TournamentSummary({
    required this.id,
    required this.name,
    required this.size,
    required this.status,
    required this.visibility,
    required this.kind,
    required this.acceptedCount,
    required this.minRating,
    required this.format,
  });

  factory TournamentSummary.fromJson(Map<String, dynamic> json) => TournamentSummary(
        id: (json['id'] as num).toInt(),
        name: json['name'] as String? ?? '',
        size: (json['size'] as num?)?.toInt() ?? 0,
        status: json['status'] as String? ?? '',
        visibility: json['visibility'] as String? ?? 'private',
        kind: json['kind'] as String? ?? 'friend',
        acceptedCount: (json['acceptedCount'] as num?)?.toInt() ?? 0,
        minRating: (json['minRating'] as num?)?.toDouble(),
        format: json['format'] as String? ?? 'solo',
      );

  final int id;
  final String name;
  final int size;
  final String status;

  /// `"private"` (invite-only) or `"public"` (a stranger may self-join while
  /// it's open) — see `TournamentEntity.Visibility` on the server.
  final String visibility;

  /// `"friend"`, `"admin"`, or `"global"` — who runs it.
  final String kind;

  /// How many participants have joined/accepted so far — compare against
  /// [size] for the browse list's "x/y".
  final int acceptedCount;

  /// The rating floor to self-join — set only when [kind] is `"global"`.
  final double? minRating;

  /// `"solo"` (1v1) or `"team"` (2v2), where every one of the [size] bracket
  /// seats is held by a pair — see `TournamentEntity.Format` on the server.
  final String format;

  bool get isPublic => visibility == 'public';
  bool get isGlobal => kind == 'global';
  bool get isTeam => format == 'team';

  /// Whether any signed-in player may look at it, and not only those invited to
  /// it: a Global one is `"private"` as well, which there only means that nobody
  /// lets themselves in.
  bool get openToAll => visibility == 'public' || kind == 'global';

  /// Whether a stranger may tap "Qo'shilish" on this row right now. Never a
  /// team bracket: its seats take two people who both have to be named, so
  /// `TournamentService#join` refuses one arriving alone.
  bool get isJoinable => status == 'open' && (isPublic || isGlobal) && !isTeam;

  String get statusLabel => switch (status) {
        'open' => 'Ochiq',
        'in_progress' => 'Jonli',
        'completed' => 'Yakunlangan',
        'cancelled' => 'Bekor qilindi',
        _ => status,
      };
}

/// A tournament invite waiting for an answer — pushed live as
/// `tournament.invite`, unlike a duel challenge this survives a disconnect.
class TournamentInvite {
  const TournamentInvite({
    required this.tournamentId,
    required this.name,
    required this.size,
    required this.participantStatus,
    required this.organizer,
    required this.format,
    required this.teammate,
    required this.kind,
  });

  factory TournamentInvite.fromJson(Map<String, dynamic> json) => TournamentInvite(
        tournamentId: (json['tournamentId'] as num).toInt(),
        name: json['name'] as String? ?? '',
        size: (json['size'] as num?)?.toInt() ?? 0,
        participantStatus: json['participantStatus'] as String? ?? '',
        organizer: json['organizer'] == null ? null : UserDto.fromJson(json['organizer'] as Map<String, dynamic>),
        format: json['format'] as String? ?? 'solo',
        teammate: json['teammate'] == null ? null : UserDto.fromJson(json['teammate'] as Map<String, dynamic>),
        kind: json['kind'] as String? ?? 'friend',
      );

  final int tournamentId;
  final String name;
  final int size;

  /// This recipient's own answer, not their team's — the two people sharing a
  /// team seat each answer for themselves.
  final String participantStatus;

  /// Whoever created this tournament — an admin or a player organizing one
  /// among friends, the same shape either way. Null if that account has since
  /// been deleted, or — see [isGlobal] — if nobody created it.
  final UserDto? organizer;

  /// `"solo"` or `"team"` — see [TournamentSummary.format].
  final String format;

  /// Whoever this invite asks the recipient to play alongside. Null when
  /// [format] is `"solo"`.
  final UserDto? teammate;

  /// `"friend"`, `"admin"`, or `"global"` — see [TournamentSummary.kind].
  final String kind;

  bool get isTeam => format == 'team';

  /// Whether nobody sent this invite: a weekly Global bracket picks its guests
  /// off the top of the ladder, so there is no organizer to credit and the
  /// screen says how they were chosen instead.
  bool get isGlobal => kind == 'global';
}

/// "Your tournament match is ready" — the lobby's prompt to press start.
class TournamentMatchPrompt {
  const TournamentMatchPrompt({
    required this.tournamentMatchId,
    required this.tournamentId,
    required this.tournamentName,
    required this.round,
    required this.totalRounds,
    required this.opponent,
    required this.format,
    required this.partner,
    required this.opponentPartner,
    this.deadline,
  });

  factory TournamentMatchPrompt.fromJson(Map<String, dynamic> json) => TournamentMatchPrompt(
        tournamentMatchId: (json['tournamentMatchId'] as num).toInt(),
        tournamentId: (json['tournamentId'] as num).toInt(),
        tournamentName: json['tournamentName'] as String? ?? '',
        round: (json['round'] as num?)?.toInt() ?? 1,
        totalRounds: (json['totalRounds'] as num?)?.toInt() ?? 1,
        opponent: json['opponent'] == null ? null : UserDto.fromJson(json['opponent'] as Map<String, dynamic>),
        format: json['format'] as String? ?? 'solo',
        partner: json['partner'] == null ? null : UserDto.fromJson(json['partner'] as Map<String, dynamic>),
        opponentPartner: json['opponentPartner'] == null
            ? null
            : UserDto.fromJson(json['opponentPartner'] as Map<String, dynamic>),
        deadline: _time(json['deadline']),
      );

  final int tournamentMatchId;
  final int tournamentId;
  final String tournamentName;
  final int round;
  final int totalRounds;

  /// The other side's primary member — its whole side when [format] is
  /// `"solo"`.
  final UserDto? opponent;

  /// `"solo"` or `"team"` — see [TournamentSummary.format].
  final String format;

  /// This player's own teammate, and the fourth player. Both null when
  /// [format] is `"solo"`.
  final UserDto? partner;
  final UserDto? opponentPartner;

  /// Until when the match can be played: after that the server decides it
  /// without a duel. Null when it does not say.
  final DateTime? deadline;

  String get roundLabel => tournamentRoundLabel(round, totalRounds);
}

/// One match card in the bracket. `playerOne`/`playerTwo` are null until an
/// earlier round decides them — drawn as the dashed "Kutilmoqda" slot.
class TournamentMatchView {
  const TournamentMatchView({
    required this.slot,
    required this.id,
    required this.playerOne,
    required this.playerTwo,
    required this.winnerUserId,
    required this.status,
    required this.playerOnePartner,
    required this.playerTwoPartner,
    this.deadline,
    this.walkover = false,
  });

  factory TournamentMatchView.fromJson(Map<String, dynamic> json) => TournamentMatchView(
        slot: (json['slot'] as num?)?.toInt() ?? 0,
        id: (json['id'] as num?)?.toInt(),
        playerOne: json['playerOne'] == null ? null : UserDto.fromJson(json['playerOne'] as Map<String, dynamic>),
        playerTwo: json['playerTwo'] == null ? null : UserDto.fromJson(json['playerTwo'] as Map<String, dynamic>),
        winnerUserId: (json['winnerUserId'] as num?)?.toInt(),
        status: json['status'] as String? ?? 'pending',
        playerOnePartner: json['playerOnePartner'] == null
            ? null
            : UserDto.fromJson(json['playerOnePartner'] as Map<String, dynamic>),
        playerTwoPartner: json['playerTwoPartner'] == null
            ? null
            : UserDto.fromJson(json['playerTwoPartner'] as Map<String, dynamic>),
        deadline: _time(json['deadline']),
        walkover: json['walkover'] as bool? ?? false,
      );

  final int slot;
  final int? id;
  final UserDto? playerOne;
  final UserDto? playerTwo;
  final int? winnerUserId;

  /// The second member of each side's team — filled only for a `"team"`
  /// tournament, and only once the slot beside it is.
  final UserDto? playerOnePartner;
  final UserDto? playerTwoPartner;

  /// One of `pending`, `ready`, `live`, `done`.
  final String status;

  /// See [TournamentMatchPrompt.deadline]. Only while the match is `ready`.
  final DateTime? deadline;

  /// Whether the match was decided without a duel.
  final bool walkover;

  bool get isLive => status == 'live';
  bool get isDone => status == 'done';

  bool wonBy(UserDto? player) => player != null && winnerUserId == player.id;
}

class TournamentRound {
  const TournamentRound({required this.round, required this.matches});

  factory TournamentRound.fromJson(Map<String, dynamic> json) => TournamentRound(
        round: (json['round'] as num?)?.toInt() ?? 1,
        matches: ((json['matches'] as List?) ?? const [])
            .map((e) => TournamentMatchView.fromJson(e as Map<String, dynamic>))
            .toList(),
      );

  final int round;
  final List<TournamentMatchView> matches;
}

/// The whole bracket, as `tournament_bracket_screen.dart` draws it — a
/// private one readable by its own people only, see [openToAll].
class TournamentDetail {
  const TournamentDetail({
    required this.id,
    required this.name,
    required this.size,
    required this.status,
    required this.totalRounds,
    required this.rounds,
    required this.champion,
    required this.organizer,
    required this.visibility,
    required this.kind,
    required this.minRating,
    required this.format,
    required this.championPartner,
  });

  factory TournamentDetail.fromJson(Map<String, dynamic> json) => TournamentDetail(
        id: (json['id'] as num).toInt(),
        name: json['name'] as String? ?? '',
        size: (json['size'] as num?)?.toInt() ?? 0,
        status: json['status'] as String? ?? '',
        totalRounds: (json['totalRounds'] as num?)?.toInt() ?? 0,
        rounds: ((json['rounds'] as List?) ?? const [])
            .map((e) => TournamentRound.fromJson(e as Map<String, dynamic>))
            .toList(),
        champion: json['champion'] == null ? null : UserDto.fromJson(json['champion'] as Map<String, dynamic>),
        organizer: json['organizer'] == null ? null : UserDto.fromJson(json['organizer'] as Map<String, dynamic>),
        visibility: json['visibility'] as String? ?? 'private',
        kind: json['kind'] as String? ?? 'friend',
        minRating: (json['minRating'] as num?)?.toDouble(),
        format: json['format'] as String? ?? 'solo',
        championPartner: json['championPartner'] == null
            ? null
            : UserDto.fromJson(json['championPartner'] as Map<String, dynamic>),
      );

  final int id;
  final String name;
  final int size;
  final String status;
  final int totalRounds;
  final List<TournamentRound> rounds;
  final UserDto? champion;

  /// Whoever created this tournament. Null only if that account has since
  /// been deleted, or if this is a `"global"` tournament, which has no human
  /// organizer at all.
  final UserDto? organizer;

  /// `"private"` or `"public"` — see [TournamentSummary.visibility].
  final String visibility;

  /// `"friend"`, `"admin"`, or `"global"`.
  final String kind;

  /// The rating floor to self-join — set only when [kind] is `"global"`.
  final double? minRating;

  /// `"solo"` or `"team"` — see [TournamentSummary.format].
  final String format;

  /// The champion team's second member — set only once a `"team"` bracket has
  /// been won.
  final UserDto? championPartner;

  bool get isCompleted => status == 'completed';

  /// Called off, by its organizer or an administrator: there is no way back.
  bool get isCancelled => status == 'cancelled';

  /// Whether it ended with nobody left to win it.
  bool get endedWithoutWinner => isCompleted && champion == null;

  bool get isTeam => format == 'team';

  /// See [TournamentSummary.openToAll].
  bool get openToAll => visibility == 'public' || kind == 'global';

  /// The earliest round that still has a match left to decide — the stage the
  /// header's "N O'YINCHI · ... BOSQICHI" line names. Every round is done once
  /// the champion is known, so this falls back to the last one.
  TournamentRound get currentRound {
    for (final round in rounds) {
      if (round.matches.any((m) => !m.isDone)) return round;
    }
    return rounds.isEmpty ? const TournamentRound(round: 1, matches: []) : rounds.last;
  }
}

/// One invited player on the organizer's own setup screen — the friends-screen
/// "Turnir tashkil qilish" flow's view of `GET /api/tournaments/{id}/participants`.
class TournamentParticipantView {
  const TournamentParticipantView({
    required this.userId,
    required this.user,
    required this.status,
    this.seed,
    this.partnerUserId,
    this.partner,
    this.partnerStatus,
  });

  factory TournamentParticipantView.fromJson(Map<String, dynamic> json) => TournamentParticipantView(
        userId: (json['userId'] as num).toInt(),
        user: json['user'] == null ? null : UserDto.fromJson(json['user'] as Map<String, dynamic>),
        status: json['status'] as String? ?? 'invited',
        seed: (json['seed'] as num?)?.toInt(),
        partnerUserId: (json['partnerUserId'] as num?)?.toInt(),
        partner: json['partner'] == null ? null : UserDto.fromJson(json['partner'] as Map<String, dynamic>),
        partnerStatus: json['partnerStatus'] as String?,
      );

  final int userId;
  final UserDto? user;

  /// One of `invited`, `accepted`, `declined`.
  final String status;
  final int? seed;

  /// The second person holding this seat, and their own answer — set only for
  /// a `"team"` tournament, where the two answer the invite independently.
  final int? partnerUserId;
  final UserDto? partner;
  final String? partnerStatus;

  bool get accepted => status == 'accepted';

  /// Whether this seat counts towards the bracket: a team's does only once
  /// both of its members have accepted.
  bool get seatAccepted => accepted && (partnerUserId == null || partnerStatus == 'accepted');

  /// Whether nobody will play from this seat: one "no" gives a team's up whole.
  bool get seatDeclined => status == 'declined' || partnerStatus == 'declined';

  String get statusLabel => _statusLabel(status);

  String get partnerStatusLabel => _statusLabel(partnerStatus ?? 'invited');

  static String _statusLabel(String status) => switch (status) {
        'accepted' => 'Qabul qildi',
        'declined' => 'Rad etdi',
        _ => 'Taklif qilindi',
      };
}

DateTime? _time(Object? value) => value is String ? DateTime.tryParse(value) : null;

/// The bracket column label for a round — "1/4-FINAL", "YARIM FINAL", "FINAL"
/// — the same denominator football and word-battle tournaments both use:
/// how many matches are left to decide that round.
String tournamentRoundLabel(int round, int totalRounds) {
  final fromFinal = totalRounds - round;
  if (fromFinal <= 0) return 'FINAL';
  if (fromFinal == 1) return 'YARIM FINAL';
  return '1/${1 << fromFinal}-FINAL';
}
