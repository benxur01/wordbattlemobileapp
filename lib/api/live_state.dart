import 'models.dart';

/// What the player is in the middle of, as the server has it — `hello.state`.
///
/// Duels, teams and searches are kept in the server's memory and in the app's,
/// and only changes to them are announced. A change nobody was there to hear
/// left the app showing the board of a duel, or the partner of a team, that had
/// long stopped existing. This is said once per connection and in full: what is
/// null here does not exist.
class LiveState {
  const LiveState({
    required this.duelId,
    required this.teamDuelId,
    required this.team,
    required this.queuedSince,
    required this.missedResult,
  });

  /// The state in a `hello`, or null from a server too old to say. That one has
  /// not said that there is nothing.
  static LiveState? fromHello(Map<String, dynamic> hello) {
    final state = hello['state'];
    if (state is! Map<String, dynamic>) return null;
    final team = state['team'];
    final queue = state['queue'];
    return LiveState(
      duelId: state['duelId'] as String?,
      teamDuelId: state['teamDuelId'] as String?,
      team: team is Map<String, dynamic> ? LiveTeam.fromJson(team) : null,
      queuedSince: queue is Map<String, dynamic> ? _time(queue['since']) ?? DateTime.now() : null,
      missedResult: state['missedResult'] as bool? ?? false,
    );
  }

  final String? duelId;
  final String? teamDuelId;
  final LiveTeam? team;

  /// Since when the player has been searching for a 1v1 opponent; null when
  /// they are not.
  final DateTime? queuedSince;

  /// They are in no duel, but the result of the last one is still to come.
  final bool missedResult;

  bool get inDuel => duelId != null || teamDuelId != null;
}

/// The 2v2 team the player is in.
class LiveTeam {
  const LiveTeam({required this.members, required this.queuedSince});

  factory LiveTeam.fromJson(Map<String, dynamic> json) => LiveTeam(
        members: ((json['members'] as List?) ?? const [])
            .map((e) => UserDto.fromJson(e as Map<String, dynamic>))
            .toList(),
        queuedSince: json['state'] == 'queued' ? _time(json['queuedSince']) ?? DateTime.now() : null,
      );

  /// Both of them, whoever invited the other first.
  final List<UserDto> members;

  /// Since when the team has been searching; null when it is not.
  final DateTime? queuedSince;

  /// The one of the two who is not [userId].
  UserDto? partnerOf(int? userId) {
    for (final member in members) {
      if (member.id != userId) return member;
    }
    return null;
  }
}

DateTime? _time(Object? iso) => iso is String ? DateTime.tryParse(iso)?.toLocal() : null;
