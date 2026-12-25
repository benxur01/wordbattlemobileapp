import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/models.dart';
import '../audio/sound_effects.dart';
import '../theme.dart';
import '../utils/rare_letter_drill.dart';
import 'circular_mastery_ring.dart';
import 'favorite_bookmark_button.dart';
import 'practice_parts.dart';
import 'primary_button.dart';
import 'wb_controls.dart';

/// The rare-letter drills: X or Q to choose from, a word to learn it by, and
/// what the player has found so far. Each letter has a colour of its own.
class RareLetterDrillPanel extends StatelessWidget {
  const RareLetterDrillPanel({
    super.key,
    required this.drills,
    required this.activeLetter,
    required this.progressMap,
    required this.burstNonceMap,
    required this.onSelectLetter,
    this.onRotatePrompt,
    this.onResetProgress,
    this.onTapWordChip,
    this.isWordFavorite,
    this.onToggleFavorite,
  });

  final List<RareLetterDrillDto> drills;
  final String activeLetter;
  final Map<String, RareLetterProgress> progressMap;
  final Map<String, int> burstNonceMap;
  final ValueChanged<String> onSelectLetter;
  final VoidCallback? onRotatePrompt;
  final VoidCallback? onResetProgress;
  final ValueChanged<String>? onTapWordChip;
  final bool Function(String word)? isWordFavorite;
  final ValueChanged<RareLetterDrillDto>? onToggleFavorite;

  static WBTone toneOf(String letter) => letter == 'x' ? WBTone.indigo : WBTone.yellow;

  @override
  Widget build(BuildContext context) {
    final catalog = drills.isNotEmpty ? drills : RareLetterDrillHelper.fallbackDrills();
    final selectedKey = RareLetterDrillHelper.normalizeLetter(activeLetter) ?? 'x';
    final activeDrill = catalog.firstWhere(
      (d) => d.normalizedLetter == selectedKey,
      orElse: () => catalog.first,
    );
    final activeProgress = progressMap[activeDrill.normalizedLetter] ??
        RareLetterProgress(
          letter: activeDrill.normalizedLetter,
          solvedWords: const [],
          targetCount: activeDrill.targetCount,
        );

    final tone = toneOf(activeDrill.normalizedLetter);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (var i = 0; i < catalog.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(
                child: _DrillSelectorTile(
                  drill: catalog[i],
                  progress: progressMap[catalog[i].normalizedLetter] ??
                      RareLetterProgress(
                        letter: catalog[i].normalizedLetter,
                        solvedWords: const [],
                        targetCount: catalog[i].targetCount,
                      ),
                  selected: catalog[i].normalizedLetter == activeDrill.normalizedLetter,
                  burstNonce: burstNonceMap[catalog[i].normalizedLetter] ?? 0,
                  tone: toneOf(catalog[i].normalizedLetter),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    SoundEffects.instance.playTap();
                    onSelectLetter(catalog[i].normalizedLetter);
                  },
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        PracticeWordCard(
          tone: tone,
          word: activeDrill.promptWord,
          ipa: activeDrill.promptIpa,
          meaning: activeDrill.promptMeaning,
          goal: 'MAQSAD: ${activeDrill.upperLetter}-SO\'Z',
          tip: (title: activeDrill.title.toUpperCase(), text: activeDrill.tip),
          actions: [
            if (onRotatePrompt != null)
              WBButton.white(
                onTap: () {
                  HapticFeedback.selectionClick();
                  onRotatePrompt!();
                },
                tone: tone,
                icon: Icons.refresh_rounded,
                label: 'Keyingi',
                width: null,
                height: 40,
                radius: 13,
                fontSize: 13.5,
                padding: const EdgeInsets.symmetric(horizontal: 11),
                semanticLabel: "Keyingi namuna so'zni ko'rsatish",
              ),
            if (onToggleFavorite != null)
              FavoriteBookmarkButton(
                isFavorite: isWordFavorite?.call(activeDrill.promptWord) ?? false,
                wordLabel: activeDrill.promptWord,
                white: true,
                onTap: () => onToggleFavorite!(activeDrill),
              ),
          ],
        ),
        if (activeProgress.solvedWords.isNotEmpty) ...[
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: Text(
                  "MAHORAT · ${activeProgress.solvedCount}/${activeProgress.targetCount} (${activeProgress.percentage}%)",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WBText.caps(
                    color: activeProgress.isMastered ? WBTone.green.text : WBColors.textA(.7),
                  ),
                ),
              ),
              if (onResetProgress != null)
                WBTextLink(
                  onTap: onResetProgress,
                  label: 'Qayta boshlash',
                  semanticLabel: "${activeDrill.upperLetter} mashqini qayta boshlash",
                ),
            ],
          ),
          const SizedBox(height: 3),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (final solved in activeProgress.solvedWords) SolvedWordChip(word: solved)],
          ),
        ],
        if (activeDrill.hints.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            "NAMUNA ${activeDrill.upperLetter}-SO'ZLAR",
            style: WBText.caps(color: WBColors.textA(.7)),
          ),
          const SizedBox(height: 9),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final hint in activeDrill.hints)
                if (hint != activeDrill.promptWord)
                  SampleWordChip(
                    word: hint,
                    tone: tone,
                    onTap: onTapWordChip == null ? null : () => onTapWordChip!(hint),
                    semanticLabel: "$hint namuna so'zini sinov maydoniga kiritish",
                  ),
            ],
          ),
        ],
      ],
    );
  }
}

class _DrillSelectorTile extends StatelessWidget {
  const _DrillSelectorTile({
    required this.drill,
    required this.progress,
    required this.selected,
    required this.burstNonce,
    required this.tone,
    required this.onTap,
  });

  final RareLetterDrillDto drill;
  final RareLetterProgress progress;
  final bool selected;
  final int burstNonce;
  final WBTone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final edge = selected ? tone.edge : WBColors.border;

    return Semantics(
      selected: selected,
      button: true,
      label: "${drill.upperLetter} harfi drilli, ${progress.solvedCount} dan ${progress.targetCount} ta so'z",
      child: Pressable.builder(
        onTap: onTap,
        builder: (context, pressed, _) => ChunkyFace(
          face: selected ? tone.tint : WBColors.bgSurface,
          border: edge,
          lip: edge,
          pressed: pressed,
          radius: 18,
          depth: 3,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(11, 9, 8, 9),
            child: Row(
              children: [
                CircularMasteryRing(
                  letter: drill.upperLetter,
                  progress: progress.ratio,
                  accentColor: tone.fill,
                  mastered: progress.isMastered,
                  burstNonce: burstNonce,
                  size: 50,
                  strokeWidth: 6,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        progress.isMastered ? 'USTA · ${drill.upperLetter}' : drill.badge,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WBText.caps(color: (progress.isMastered ? WBTone.green : tone).text),
                      ),
                      Text(
                        '${progress.solvedCount}/${progress.targetCount} so\'z',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WBText.grotesk(size: 17, weight: FontWeight.w700, height: 1.3),
                      ),
                      Text(
                        '${progress.percentage}% mahorat',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WBText.grotesk(size: 12.5, color: WBColors.textA(.72)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
