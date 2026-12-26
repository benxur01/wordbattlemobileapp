import 'package:flutter/material.dart';

import '../api/duel_models.dart';
import '../api/models.dart';
import '../theme.dart';
import '../widgets/result_parts.dart';

/// The team-duel defeat screen — [LoseScreen]'s sibling, crediting the loss to
/// "biz" rather than to the player alone. Queueing the same team again is the
/// primary way off — see [TeamWinScreen] for what a team rematch does and does
/// not do — with the lobby and solo practice beside it.
class TeamLoseScreen extends StatelessWidget {
  const TeamLoseScreen({
    super.key,
    required this.me,
    required this.result,
    required this.onRematch,
    required this.onHome,
    required this.onPractice,
  });

  final UserDto? me;
  final TeamFinishedDuel? result;
  final VoidCallback onRematch;
  final VoidCallback onHome;
  final VoidCallback onPractice;

  @override
  Widget build(BuildContext context) {
    final result = this.result;
    if (result == null) return const SizedBox.shrink();

    return ResultLayout(
      cards: [
        ResultHero(
          tone: WBTone.orange,
          icon: Icons.favorite_rounded,
          iconTone: WBTone.rose,
          label: 'JAMOA JANGI TUGADI',
          title: 'Yaqin edi.\nYana bir bor?',
          delta: result.delta,
          ratingBefore: result.ratingBefore,
          ratingAfter: result.ratingAfter,
          rated: result.rated,
        ),
        ResultTeams(me: me, result: result),
        ResultLessons(
          streakDays: result.streakDays,
          stuckLetter: result.stuckLetter,
          hints: result.hints,
        ),
      ],
      actions: [
        ResultLoseActions(
          rematchLabel: "Yana o'ynash",
          onRematch: onRematch,
          onHome: onHome,
          onPractice: onPractice,
        ),
      ],
    );
  }
}
