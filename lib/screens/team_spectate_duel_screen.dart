import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../api/duel_models.dart';
import '../theme.dart';
import '../widgets/chain_bubble.dart';
import '../widgets/duel_parts.dart';

/// A friend's live 2v2 duel, watched rather than played: [SpectateDuelScreen]
/// with four participants on it instead of two. Every value comes from the
/// server's `team_duel.spectate_state` frame — all four named by their roster
/// slot, and each word in the chain captioned with whoever said it, since a
/// spectator has no "mine" to tell the sides apart by. Nothing here can be
/// acted with: no word field, no chat, no reactions, exactly as the 1v1
/// spectate screen offers none.
class TeamSpectateDuelScreen extends StatelessWidget {
  const TeamSpectateDuelScreen({
    super.key,
    required this.state,
    required this.clock,
    required this.scrollController,
    required this.onBack,
  });

  /// Null only for the frame between the watched duel ending and landing back
  /// on the friends screen — see `SpectateDuelScreen.state` for the same gap.
  final TeamSpectateState? state;

  /// What is left of the turn. This moves between the server's frames and
  /// [state] does not: the time in that one is as old as the last rebuild, so
  /// nothing here may show it.
  final ValueListenable<Duration> clock;
  final ScrollController scrollController;
  final VoidCallback onBack;

  /// The colour each of the four is drawn in, in the header and in the chain.
  static WBTone _tone(TeamSpectateState state, int playerId) {
    if (playerId == state.teamAOne.id) return WBTone.blue;
    if (playerId == state.teamATwo.id) return WBTone.teal;
    if (playerId == state.teamBOne.id) return WBTone.rose;
    return WBTone.orange;
  }

  @override
  Widget build(BuildContext context) {
    final state = this.state;
    if (state == null) return const SizedBox.shrink();

    final turn = _tone(state, state.turnPlayerId);

    return Column(
      children: [
        SpectatorBar(label: 'KUZATISH · 2v2', onBack: onBack),
        DuelHeader(
          tone: turn,
          clock: clock,
          turnSeconds: state.turnSeconds,
          turnLabel: '${state.labelOf(state.turnPlayerId)} yozmoqda',
          left: Column(
            children: [
              DuelTeammate(
                initial: state.teamAOne.initial,
                tone: WBTone.blue,
                name: state.teamAOne.label,
                words: state.teamAOneWords,
                onTurn: state.teamAOneTurn,
              ),
              const SizedBox(height: 4),
              DuelTeammate(
                initial: state.teamATwo.initial,
                tone: WBTone.teal,
                name: state.teamATwo.label,
                words: state.teamATwoWords,
                onTurn: state.teamATwoTurn,
              ),
            ],
          ),
          right: Column(
            children: [
              DuelTeammate(
                initial: state.teamBOne.initial,
                tone: WBTone.rose,
                name: state.teamBOne.label,
                words: state.teamBOneWords,
                onTurn: state.teamBOneTurn,
                alignEnd: true,
              ),
              const SizedBox(height: 4),
              DuelTeammate(
                initial: state.teamBTwo.initial,
                tone: WBTone.orange,
                name: state.teamBTwo.label,
                words: state.teamBTwoWords,
                onTurn: state.teamBTwoTurn,
                alignEnd: true,
              ),
            ],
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
                  TeamChainBubble(
                    word: word.word,
                    // From a spectator's chair the two sides are only sides:
                    // team A takes the player's own half, the way `playerOne`
                    // takes it on the watched 1v1 board.
                    side: state.isTeamA(word.playerId) ? TeamBubbleSide.mine : TeamBubbleSide.foe,
                    tone: _tone(state, word.playerId),
                    ms: word.spentLabel,
                    speakerLabel: state.labelOf(word.playerId),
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
