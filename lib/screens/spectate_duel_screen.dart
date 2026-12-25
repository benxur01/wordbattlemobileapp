import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../api/duel_models.dart';
import '../theme.dart';
import '../widgets/chain_bubble.dart';
import '../widgets/duel_parts.dart';

/// A friend's live duel, watched rather than played: the read-only sibling of
/// `DuelScreen`. Every value here comes from the server's own
/// `duel.spectate_state` frame — both players named outright, not split into
/// "mine"/"opponent" — and there is nothing on this screen a spectator could
/// act with: no word field, no chat, no reactions. The backend already
/// refuses all three from a spectator; the point of leaving them off is that
/// the UI never offers what would only ever come back rejected.
class SpectateDuelScreen extends StatelessWidget {
  const SpectateDuelScreen({
    super.key,
    required this.state,
    required this.clock,
    required this.scrollController,
    required this.onBack,
  });

  /// Null only for the frame between the watched duel ending and landing back
  /// on the friends screen — see `DuelScreen.duel` for the same gap.
  final SpectateState? state;

  /// What is left of the turn. This moves between the server's frames and
  /// [state] does not: the time in that one is as old as the last rebuild, so
  /// nothing here may show it.
  final ValueListenable<Duration> clock;
  final ScrollController scrollController;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final state = this.state;
    if (state == null) return const SizedBox.shrink();

    final turnPlayer = state.playerOneTurn ? state.playerOne : state.playerTwo;
    final turn = state.playerOneTurn ? WBTone.blue : WBTone.rose;

    return Column(
      children: [
        SpectatorBar(label: 'KUZATISH', onBack: onBack),
        DuelHeader(
          tone: turn,
          clock: clock,
          turnSeconds: state.turnSeconds,
          turnLabel: '${turnPlayer.label} yozmoqda',
          left: DuelPlayer(
            initial: state.playerOne.initial,
            tone: WBTone.blue,
            name: state.playerOne.label,
            onTurn: state.playerOneTurn,
            detail: WordCount(words: state.playerOneWords, size: 14),
          ),
          right: DuelPlayer(
            initial: state.playerTwo.initial,
            tone: WBTone.rose,
            name: state.playerTwo.label,
            onTurn: !state.playerOneTurn,
            detail: WordCount(words: state.playerTwoWords, size: 14),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            children: [
              for (final word in state.chain) ...[
                if (word.isSeed)
                  SeedWordChip(word: word.word)
                else
                  ChainBubble(
                    word: word.word,
                    isMe: word.playerId == state.playerOne.id,
                    ms: word.spentLabel,
                  ),
                const SizedBox(height: 9),
              ],
            ],
          ),
        ),
        SpectatorFooter(needLetter: state.needLetter, substitutedFrom: state.substitutedFrom, tone: turn),
      ],
    );
  }
}
