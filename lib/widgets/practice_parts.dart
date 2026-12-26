import 'package:flutter/material.dart';

import '../theme.dart';
import 'primary_button.dart';
import 'wb_card.dart';
import 'whole_words.dart';

// What the word of the day and the rare-letter drills are both made of.

/// The word being learnt, on the one solid card of the screen.
class PracticeWordCard extends StatelessWidget {
  const PracticeWordCard({
    super.key,
    required this.tone,
    required this.word,
    required this.ipa,
    required this.meaning,
    required this.goal,
    this.label,
    this.actions = const [],
    this.tip,
  });

  final WBTone tone;
  final String word;
  final String ipa;
  final String meaning;

  /// The letter the player's own words have to go through, said in full. Null
  /// while there is no word yet.
  final String? goal;

  /// What the word is, ahead of [goal].
  final String? label;

  /// Up to two small buttons in the corner.
  final List<Widget> actions;

  /// How to go about it, under a heading of its own.
  final ({String title, String text})? tip;

  @override
  Widget build(BuildContext context) {
    final label = this.label;
    final goal = this.goal;
    final tip = this.tip;
    return WBCard(
      tone: tone,
      solid: true,
      radius: 24,
      padding: const EdgeInsets.fromLTRB(18, 13, 13, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    if (label != null) ...[
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: WBText.caps(size: 13, color: tone.ink),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    if (goal != null)
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration:
                              BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(99)),
                          child: Text(
                            goal,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: WBText.caps(size: 12.5, color: tone.onWhite),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              for (final action in actions) ...[const SizedBox(width: 8), action],
            ],
          ),
          const SizedBox(height: 5),
          Wrap(
            spacing: 11,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              WholeWords(child: Text(word, style: WBText.title(size: 36, color: tone.ink))),
              if (ipa.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(ipa, style: WBText.mono(size: 15.5, weight: FontWeight.w500, color: tone.ink)),
                ),
            ],
          ),
          if (meaning.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              meaning,
              style: WBText.grotesk(size: 16, weight: FontWeight.w500, height: 1.35, color: tone.ink),
            ),
          ],
          if (tip != null && tip.text.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lightbulb_rounded, size: 21, color: tone.ink),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tip.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WBText.caps(size: 12.5, color: tone.ink),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tip.text,
                        style: WBText.grotesk(
                          size: 13.5,
                          weight: FontWeight.w500,
                          height: 1.35,
                          color: tone.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// A word the player has already got right.
class SolvedWordChip extends StatelessWidget {
  const SolvedWordChip({super.key, required this.word, this.length = false});

  final String word;

  /// Adds how many letters it was worth.
  final bool length;

  @override
  Widget build(BuildContext context) {
    final tone = WBTone.green;
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 7, 12, 7),
      decoration: BoxDecoration(
        color: tone.tint,
        border: Border.all(color: tone.edge, width: 2),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_rounded, size: 19, color: tone.text),
          const SizedBox(width: 6),
          Flexible(child: Text(word, style: WBText.grotesk(size: 16, weight: FontWeight.w700))),
          if (length) ...[
            const SizedBox(width: 7),
            Text(
              '${word.length}',
              style: WBText.mono(size: 13.5, weight: FontWeight.w700, color: tone.text),
            ),
          ],
        ],
      ),
    );
  }
}

/// A word on offer: a tap puts it in the field below. Its last letter — the one
/// the next word would have to begin with — is in [tone].
class SampleWordChip extends StatelessWidget {
  const SampleWordChip({
    super.key,
    required this.word,
    required this.tone,
    required this.onTap,
    required this.semanticLabel,
  });

  final String word;
  final WBTone tone;
  final VoidCallback? onTap;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Pressable.builder(
      onTap: onTap,
      semanticLabel: semanticLabel,
      builder: (context, pressed, _) => ChunkyFace(
        face: WBColors.bgSurface,
        border: WBColors.border,
        lip: WBColors.border,
        pressed: pressed,
        radius: 14,
        depth: 3,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Text.rich(
            TextSpan(
              style: WBText.grotesk(size: 16.5, weight: FontWeight.w700),
              children: [
                TextSpan(text: word.substring(0, word.length - 1)),
                TextSpan(
                  text: word.substring(word.length - 1),
                  style: TextStyle(color: tone.text),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
