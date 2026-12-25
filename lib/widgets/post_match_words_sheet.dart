import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/duel_models.dart';
import '../audio/sound_effects.dart';
import '../theme.dart';
import 'wb_card.dart';
import 'wb_controls.dart';
import 'wb_empty_state.dart';
import 'wb_header.dart';
import 'wb_sheet.dart';
import 'word_definition_sheet.dart';

enum WordsFilter { all, mine, opponent }

/// Every word played in the duel, filterable by player, with its length and how
/// long it took. A tap on one opens its definition.
class PostMatchWordsSheet extends StatefulWidget {
  const PostMatchWordsSheet({
    super.key,
    required this.words,
    this.opponentName = 'Raqib',
    this.onWordTap,
  });

  /// All words played during the match chain.
  final List<ChainWord> words;

  /// Display name of the opponent player.
  final String opponentName;

  /// Optional callback when a word row is tapped (e.g. for definition sheet).
  final ValueChanged<String>? onWordTap;

  /// Opens the [PostMatchWordsSheet] as a modal bottom sheet.
  static Future<void> show(
    BuildContext context, {
    required List<ChainWord> words,
    String opponentName = 'Raqib',
    ValueChanged<String>? onWordTap,
  }) {
    HapticFeedback.lightImpact();
    SoundEffects.instance.playTap();

    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: WBColors.scrim,
      builder: (context) => PostMatchWordsSheet(
        words: words,
        opponentName: opponentName,
        onWordTap: onWordTap ??
            (word) {
              WordDefinitionSheet.show(context, word: word);
            },
      ),
    );
  }

  @override
  State<PostMatchWordsSheet> createState() => _PostMatchWordsSheetState();
}

class _PostMatchWordsSheetState extends State<PostMatchWordsSheet> {
  WordsFilter _filter = WordsFilter.all;

  List<ChainWord> get _filteredWords {
    return switch (_filter) {
      WordsFilter.all => widget.words,
      WordsFilter.mine => widget.words.where((w) => w.mine).toList(),
      WordsFilter.opponent => widget.words.where((w) => !w.mine).toList(),
    };
  }

  int get _myWordsCount => widget.words.where((w) => w.mine).length;
  int get _opponentWordsCount => widget.words.where((w) => !w.mine).length;

  void _show(WordsFilter filter) {
    if (_filter == filter) return;
    HapticFeedback.selectionClick();
    SoundEffects.instance.playTap();
    setState(() => _filter = filter);
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredWords;

    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 420, maxHeight: MediaQuery.sizeOf(context).height * 0.78),
        child: WBSheet(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "JANG SO'ZLARI TAHLILI",
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: WBText.caps(color: WBTone.blue.text),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          "${widget.words.length} ta aytilgan so'z",
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: WBText.title(size: 23),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  WBSquareButton(
                    icon: Icons.close_rounded,
                    iconSize: 21,
                    onTap: () => Navigator.of(context).pop(),
                    semanticLabel: 'Yopish',
                  ),
                ],
              ),
              const SizedBox(height: 14),
              WBSegmentedBar(
                children: [
                  WBSegment(
                    label: 'Barchasi',
                    count: widget.words.length,
                    active: _filter == WordsFilter.all,
                    onTap: () => _show(WordsFilter.all),
                    tone: WBTone.purple,
                  ),
                  WBSegment(
                    label: 'Seniki',
                    count: _myWordsCount,
                    active: _filter == WordsFilter.mine,
                    onTap: () => _show(WordsFilter.mine),
                  ),
                  WBSegment(
                    label: widget.opponentName,
                    count: _opponentWordsCount,
                    active: _filter == WordsFilter.opponent,
                    onTap: () => _show(WordsFilter.opponent),
                    tone: WBTone.rose,
                  ),
                ],
              ),
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: SingleChildScrollView(
                          child: WBEmptyState(
                            icon: Icons.search_off_rounded,
                            tone: WBTone.teal,
                            title: "Bu toifada so'z topilmadi",
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(0, 14, 0, 26),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 9),
                        itemBuilder: (context, index) => _buildWordCard(filtered[index]),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWordCard(ChainWord item) {
    // The colours the two had on the board.
    final tone = item.mine ? WBTone.blue : WBTone.rose;
    final timeLabel = item.spentLabel;

    return WBCard(
      tone: tone,
      onTap: () {
        HapticFeedback.lightImpact();
        SoundEffects.instance.playTap();
        if (widget.onWordTap != null) {
          widget.onWordTap!(item.word);
        } else {
          WordDefinitionSheet.show(context, word: item.word);
        }
      },
      padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
      child: Row(
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 104),
            child: WBPill(
              label: item.mine ? 'SEN' : widget.opponentName.toUpperCase(),
              tone: tone,
              solid: true,
              size: 11.5,
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(item.word, style: WBText.grotesk(size: 18, weight: FontWeight.w700)),
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${item.word.length} harf',
                style: WBText.grotesk(size: 12.5, weight: FontWeight.w600, color: WBColors.textA(.72)),
              ),
              if (timeLabel != null)
                Text(
                  timeLabel,
                  style: WBText.mono(size: 12.5, weight: FontWeight.w700, color: tone.text),
                ),
            ],
          ),
          const SizedBox(width: 4),
          Icon(Icons.chevron_right_rounded, size: 22, color: tone.text),
        ],
      ),
    );
  }
}
