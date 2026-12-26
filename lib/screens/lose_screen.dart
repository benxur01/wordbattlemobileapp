import 'package:flutter/material.dart';

import '../api/duel_models.dart';
import '../theme.dart';
import '../widgets/result_parts.dart';

/// The defeat screen: warm rather than grim, with the rematch one tap away. The
/// rating change, the streak and the "stuck letter" hints all come from the
/// server's `duel.finished` payload.
class LoseScreen extends StatelessWidget {
  const LoseScreen({
    super.key,
    required this.result,
    this.words = const [],
    required this.onRematch,
    required this.onHome,
    required this.onPractice,
  });

  final FinishedDuel? result;

  /// Words played in the duel. Falls back to `result.words` if omitted.
  final List<ChainWord> words;
  final VoidCallback onRematch;

  /// Without it Android's back gesture would be the only way to the lobby from
  /// here — and iOS has no such gesture.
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
          label: 'JANG TUGADI',
          title: 'Yaqin edi.\nYana bir bor?',
          delta: result.delta,
          ratingBefore: result.ratingBefore,
          ratingAfter: result.ratingAfter,
          rated: result.rated,
          practice: result.opponentIsBot,
        ),
        ResultLessons(
          streakDays: result.streakDays,
          stuckLetter: result.stuckLetter,
          hints: result.hints,
        ),
        ResultWordsButton(words: words.isNotEmpty ? words : result.words),
      ],
      actions: [
        ResultLoseActions(
          rematchLabel: 'Qasos olaman',
          onRematch: onRematch,
          onHome: onHome,
          onPractice: onPractice,
        ),
      ],
    );
  }
}
