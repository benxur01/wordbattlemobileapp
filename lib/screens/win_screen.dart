import 'package:flutter/material.dart';

import '../api/duel_models.dart';
import '../theme.dart';
import '../widgets/result_parts.dart';

class WinScreen extends StatelessWidget {
  const WinScreen({
    super.key,
    required this.result,
    this.words = const [],
    required this.onRematch,
    required this.onHome,
  });

  /// The `duel.finished` payload. Null only if the screen is somehow reached
  /// without a finished duel.
  final FinishedDuel? result;

  /// Words played in the duel. Falls back to `result.words` if omitted.
  final List<ChainWord> words;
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
          title: 'Zanjir\nsendan uzilmadi',
          delta: result.delta,
          ratingBefore: result.ratingBefore,
          ratingAfter: result.ratingAfter,
          rated: result.rated,
          practice: result.opponentIsBot,
        ),
        ResultStats(words: result.yourWords, average: result.averageLabel, newWords: result.newWords),
        ResultStreakCard(days: result.streakDays),
      ],
      actions: [
        ResultWordsButton(words: words.isNotEmpty ? words : result.words),
        ResultWinActions(onRematch: onRematch, onHome: onHome),
      ],
    );
  }
}
