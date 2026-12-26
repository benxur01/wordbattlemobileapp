import 'package:flutter/material.dart';

import '../api/duel_models.dart';
import '../api/models.dart';
import '../theme.dart';
import '../widgets/result_parts.dart';

/// The team-duel victory screen — [WinScreen]'s sibling, crediting the result
/// to "biz" (this player and their partner) rather than to the player alone.
/// A rematch queues the same team again rather than calling the two opponents
/// back — there is no team-to-team challenge to send.
class TeamWinScreen extends StatelessWidget {
  const TeamWinScreen({
    super.key,
    required this.me,
    required this.result,
    required this.onRematch,
    required this.onHome,
  });

  final UserDto? me;

  /// The `team_duel.finished` payload. Null only if the screen is somehow
  /// reached without a finished duel.
  final TeamFinishedDuel? result;
  final VoidCallback onRematch;
  final VoidCallback onHome;

  @override
  Widget build(BuildContext context) {
    final result = this.result;
    if (result == null) return const SizedBox.shrink();

    return ResultLayout(
      confetti: true,
      cards: [
        ResultHero(
          tone: WBTone.green,
          icon: Icons.emoji_events_rounded,
          iconTone: WBTone.yellow,
          label: "G'ALABA",
          title: 'Jamoa\nzanjiri uzilmadi',
          delta: result.delta,
          ratingBefore: result.ratingBefore,
          ratingAfter: result.ratingAfter,
          rated: result.rated,
        ),
        ResultTeams(me: me, result: result),
        ResultStats(words: result.yourWords, average: result.averageLabel, newWords: result.newWords),
        ResultStreakCard(days: result.streakDays),
      ],
      actions: [ResultWinActions(onRematch: onRematch, onHome: onHome)],
    );
  }
}
