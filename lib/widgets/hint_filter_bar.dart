import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio/sound_effects.dart';
import '../theme.dart';
import '../utils/hint_filter.dart';
import 'primary_button.dart';
import 'wb_controls.dart';

/// Narrows the practice hints down: a strip of letters to begin with, and a
/// word-length selector whose pill slides to the choice.
class HintFilterBar extends StatefulWidget {
  const HintFilterBar({
    super.key,
    required this.selectedLetter,
    required this.defaultLetter,
    required this.selectedLength,
    required this.onLetterSelected,
    required this.onLengthSelected,
  });

  /// Active starting letter (`a`..`z`), or null when disabled.
  final String? selectedLetter;

  /// Ending letter of the current word of the day, pinned first in the strip.
  final String? defaultLetter;

  /// Active word length filter bucket.
  final HintLengthFilter selectedLength;

  final ValueChanged<String> onLetterSelected;
  final ValueChanged<HintLengthFilter> onLengthSelected;

  @override
  State<HintFilterBar> createState() => _HintFilterBarState();
}

class _HintFilterBarState extends State<HintFilterBar> {
  final ScrollController _letterScroll = ScrollController();

  @override
  void dispose() {
    _letterScroll.dispose();
    super.dispose();
  }

  void _selectLetter(String letter) {
    final normalized = HintFilterHelper.normalizeLetter(letter);
    if (normalized == null || normalized == HintFilterHelper.normalizeLetter(widget.selectedLetter)) {
      return;
    }
    HapticFeedback.selectionClick();
    SoundEffects.instance.playTap();
    widget.onLetterSelected(normalized);
  }

  void _selectLength(HintLengthFilter next) {
    if (next == widget.selectedLength) return;
    HapticFeedback.selectionClick();
    SoundEffects.instance.playTap();
    widget.onLengthSelected(next);
  }

  List<String> get _orderedLetters {
    final def = HintFilterHelper.normalizeLetter(widget.defaultLetter);
    if (def == null) return HintFilterHelper.alphabet;
    return [def, ...HintFilterHelper.alphabet.where((l) => l != def)];
  }

  @override
  Widget build(BuildContext context) {
    final def = HintFilterHelper.normalizeLetter(widget.defaultLetter);
    final active = HintFilterHelper.normalizeLetter(widget.selectedLetter) ?? def;
    final showResetLetter = def != null && active != null && active != def;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          // The same height with and without the way back in it.
          constraints: const BoxConstraints(minHeight: 36),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'FILTR · BOSHLANISH HARFI',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WBText.caps(color: WBColors.textA(.7)),
                ),
              ),
              if (showResetLetter)
                WBTextLink(
                  onTap: () {
                    if (_letterScroll.hasClients) {
                      _letterScroll.animateTo(
                        0,
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                      );
                    }
                    _selectLetter(def);
                  },
                  size: 13.5,
                  label: 'Asl harf (${def.toUpperCase()})',
                  semanticLabel: "Asl harf ${def.toUpperCase()} ga qaytarish",
                ),
            ],
          ),
        ),
        _buildStartingLetterStrip(active: active, defaultNorm: def),
        const SizedBox(height: 10),
        _buildLengthSegmentedBar(),
      ],
    );
  }

  Widget _buildStartingLetterStrip({required String? active, required String? defaultNorm}) {
    final letters = _orderedLetters;
    final tone = WBTone.teal;
    return SizedBox(
      height: 44,
      child: ListView.separated(
        controller: _letterScroll,
        scrollDirection: Axis.horizontal,
        itemCount: letters.length,
        separatorBuilder: (_, _) => const SizedBox(width: 7),
        itemBuilder: (context, index) {
          final letter = letters[index];
          final selected = letter == active;
          // The letter the word of the day leaves behind stays marked after
          // another has been picked.
          final isWordDefault = letter == defaultNorm;
          final upper = letter.toUpperCase();
          final edge = selected ? tone.lip : (isWordDefault ? tone.edge : WBColors.border);

          return Semantics(
            selected: selected,
            button: true,
            label: "$upper harfi bilan boshlanadigan maslahatlar",
            child: Pressable.builder(
              onTap: () => _selectLetter(letter),
              builder: (context, pressed, _) => ChunkyFace(
                face: selected ? tone.fill : WBColors.bgSurface,
                border: selected ? null : edge,
                lip: edge,
                pressed: pressed,
                radius: 13,
                depth: 3,
                child: SizedBox(
                  width: 42,
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        upper,
                        style: WBText.grotesk(
                          size: 17,
                          weight: FontWeight.w700,
                          color: selected
                              ? tone.ink
                              : (isWordDefault ? tone.text : WBColors.textA(.76)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildLengthSegmentedBar() {
    const filters = HintLengthFilter.values;
    final activeIndex = filters.indexOf(widget.selectedLength);

    return Container(
      height: 50,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: WBColors.bgDeep,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: WBColors.border, width: 2),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final segmentWidth = constraints.maxWidth / filters.length;
          return Stack(
            children: [
              AnimatedPositioned(
                key: const ValueKey('hint_length_sliding_pill'),
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                left: segmentWidth * activeIndex,
                top: 0,
                bottom: 0,
                width: segmentWidth,
                child: Container(
                  decoration: BoxDecoration(
                    color: WBTheme.isLight ? Colors.white : WBColors.bgPressed,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: WBTone.teal.edge, width: 2),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final filter in filters)
                    Expanded(
                      child: Semantics(
                        selected: filter == widget.selectedLength,
                        button: true,
                        label: filter.semanticDescription,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _selectLength(filter),
                          // Shrunk to fit when the phone's own text size is set
                          // large: the bar's height is not up to it.
                          child: Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: _lengthLabel(filter, active: filter == widget.selectedLength),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _lengthLabel(HintLengthFilter filter, {required bool active}) {
    final tone = WBTone.teal;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          filter.label,
          maxLines: 1,
          style: WBText.grotesk(
            size: 13.5,
            weight: active ? FontWeight.w700 : FontWeight.w600,
            color: active ? tone.text : WBColors.textA(.68),
            height: 1.2,
          ),
        ),
        if (filter.rangeBadge != null)
          Text(
            filter.rangeBadge!,
            style: WBText.mono(
              size: 11.5,
              weight: FontWeight.w600,
              color: WBColors.textA(active ? .76 : .62),
              height: 1.2,
            ),
          ),
      ],
    );
  }
}
