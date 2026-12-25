import 'package:flutter/material.dart';

import '../theme.dart';
import '../utils/word_combo_evaluator.dart';
import 'primary_button.dart';
import 'word_definition_sheet.dart';

/// One word in the duel chain, drawn as a chat bubble: the player's own on the
/// right in blue, the opponent's on the left in theirs.
class ChainBubble extends StatelessWidget {
  const ChainBubble({
    super.key,
    required this.word,
    required this.isMe,
    required this.ms,
    this.foeTone,
    this.onTap,
  });

  final String word;
  final bool isMe;

  /// The time the word took, or null when nobody spent any on it — the
  /// chain's seed — in which case the bubble carries no time label at all.
  final String? ms;

  /// The other side's colour where it is not the usual rose — the bot has its
  /// own.
  final WBTone? foeTone;

  /// Optional tap handler; defaults to opening [WordDefinitionSheet].
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => _WordBubble(
        word: word,
        ms: ms,
        tone: isMe ? WBTone.blue : (foeTone ?? WBTone.rose),
        onRight: isMe,
        onTap: onTap,
      );
}

/// Who said a word in a team duel's chain, relative to the player looking at
/// it — [ChainBubble]'s `mine`/opponent split, with the third side a 2v2 chain
/// needs.
enum TeamBubbleSide { mine, ally, foe }

/// One word in a team duel's chain: [ChainBubble] with a third side
/// ([TeamBubbleSide.ally]) for a partner's word, and a small caption over
/// anyone's bubble but the player's own: a chain with four possible speakers
/// cannot rely on side alone to say who is talking, the way a 1v1 chain can.
class TeamChainBubble extends StatelessWidget {
  const TeamChainBubble({
    super.key,
    required this.word,
    required this.side,
    required this.ms,
    this.speakerLabel,
    this.tone,
    this.onTap,
  });

  final String word;
  final TeamBubbleSide side;

  /// As [ChainBubble.ms]: null leaves the time label off.
  final String? ms;

  /// Shown above the bubble for [TeamBubbleSide.ally] and [TeamBubbleSide.foe]
  /// — null for [TeamBubbleSide.mine], which needs no caption for the same
  /// reason [ChainBubble]'s own words never get one.
  final String? speakerLabel;

  /// The speaker's own colour, for the player whose avatar on the board is not
  /// in their side's usual one.
  final WBTone? tone;

  /// Optional tap handler; defaults to opening [WordDefinitionSheet].
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => _WordBubble(
        word: word,
        ms: ms,
        tone: tone ??
            switch (side) {
              TeamBubbleSide.mine => WBTone.blue,
              TeamBubbleSide.ally => WBTone.teal,
              TeamBubbleSide.foe => WBTone.rose,
            },
        onRight: side != TeamBubbleSide.foe,
        caption: speakerLabel,
        onTap: onTap,
      );
}

/// The bubble both chains are made of. Its last letter stands on a tile of its
/// own, since that letter is what the next word has to begin with.
class _WordBubble extends StatefulWidget {
  const _WordBubble({
    required this.word,
    required this.ms,
    required this.tone,
    required this.onRight,
    required this.onTap,
    this.caption,
  });

  final String word;
  final String? ms;
  final WBTone tone;
  final bool onRight;
  final String? caption;
  final VoidCallback? onTap;

  @override
  State<_WordBubble> createState() => _WordBubbleState();
}

class _WordBubbleState extends State<_WordBubble> with SingleTickerProviderStateMixin {
  // A new word rises into the chain rather than appearing in it.
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 280))..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final word = widget.word;
    final tone = widget.tone;
    final onRight = widget.onRight;
    final head = word.substring(0, word.length - 1);
    final last = word.substring(word.length - 1);
    final ms = widget.ms;
    final caption = widget.caption;
    final hasRare = WordComboEvaluator.findRareLetters(word.toUpperCase()).isNotEmpty;
    final isLong = word.length >= 7;

    // Pointed at the corner nearest to whoever said it.
    final corners = BorderRadius.only(
      topLeft: const Radius.circular(18),
      topRight: const Radius.circular(18),
      bottomLeft: Radius.circular(onRight ? 18 : 6),
      bottomRight: Radius.circular(onRight ? 6 : 18),
    );
    final side = BorderSide(color: tone.edge, width: 2);

    final bubble = Container(
      // About three quarters of the chain's width: a word that filled it would
      // no longer lean to either side.
      constraints: const BoxConstraints(maxWidth: 295),
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      decoration: BoxDecoration(
        color: tone.tint,
        border: Border(top: side, left: side, right: side, bottom: side.copyWith(width: 4)),
        borderRadius: corners,
      ),
      // The longest words in the dictionary are wider than the bubble may get.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(head, style: WBText.grotesk(size: 20, weight: FontWeight.w700, height: 1.2)),
            const SizedBox(width: 2),
            Container(
              constraints: const BoxConstraints(minWidth: 23),
              padding: const EdgeInsets.fromLTRB(5, 0, 5, 2),
              decoration: BoxDecoration(color: tone.fill, borderRadius: BorderRadius.circular(8)),
              alignment: Alignment.center,
              child: Text(
                last,
                style: WBText.grotesk(size: 20, weight: FontWeight.w700, color: tone.ink, height: 1.2),
              ),
            ),
            if (ms != null) ...[
              const SizedBox(width: 9),
              Text(ms, style: WBText.mono(size: 11.5, weight: FontWeight.w500, color: WBColors.textA(.68))),
            ],
            if (hasRare || isLong) ...[
              const SizedBox(width: 6),
              Icon(
                hasRare ? Icons.stars_rounded : Icons.auto_awesome_rounded,
                size: 17,
                color: hasRare ? WBTone.yellow.text : tone.text,
              ),
            ],
          ],
        ),
      ),
    );

    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        return Opacity(
          opacity: _c.value,
          child: Transform.translate(offset: Offset(0, 10 * (1 - _c.value)), child: child),
        );
      },
      child: Align(
        alignment: onRight ? Alignment.centerRight : Alignment.centerLeft,
        child: Column(
          crossAxisAlignment: onRight ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (caption != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 3),
                child: Text(
                  caption,
                  style: WBText.grotesk(size: 12, weight: FontWeight.w700, color: tone.text),
                ),
              ),
            Pressable(
              onTap: widget.onTap ?? () => WordDefinitionSheet.show(context, word: word),
              pressScale: .97,
              borderRadius: corners,
              // The word is drawn in two pieces, and would be read out in two.
              semanticLabel: ms == null ? word : '$word, $ms',
              child: bubble,
            ),
          ],
        ),
      ),
    );
  }
}
