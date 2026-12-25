import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio/sound_effects.dart';
import '../theme.dart';
import '../utils/word_definition_service.dart';
import 'primary_button.dart';
import 'wb_card.dart';
import 'wb_sheet.dart';
import 'wb_tiles.dart';

/// Modal bottom sheet displaying dictionary definition, word class, syllables,
/// and usage examples for a word played in a duel or viewed in the app.
class WordDefinitionSheet extends StatefulWidget {
  const WordDefinitionSheet({
    super.key,
    required this.word,
    this.meaning,
    this.partOfSpeech,
    this.example,
    this.syllables,
    this.ipa,
  });

  final String word;
  final String? meaning;
  final String? partOfSpeech;
  final String? example;
  final String? syllables;
  final String? ipa;

  /// Opens the sheet, with whatever is not given looked up in the built-in
  /// dictionary.
  static Future<void> show(
    BuildContext context, {
    required String word,
    String? meaning,
    String? partOfSpeech,
    String? example,
    String? syllables,
    String? ipa,
  }) {
    HapticFeedback.lightImpact();
    SoundEffects.instance.playTap();

    final def = WordDefinitionService.getDefinition(word);

    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: WBColors.scrim,
      builder: (context) => WordDefinitionSheet(
        word: word,
        meaning: meaning ?? def.meaning,
        partOfSpeech: partOfSpeech ?? def.partOfSpeech,
        example: example ?? def.example,
        syllables: syllables ?? def.syllables,
        ipa: ipa ?? def.ipa,
      ),
    );
  }

  @override
  State<WordDefinitionSheet> createState() => _WordDefinitionSheetState();
}

class _WordDefinitionSheetState extends State<WordDefinitionSheet> {
  bool _copied = false;
  Timer? _copyTimer;

  @override
  void dispose() {
    _copyTimer?.cancel();
    super.dispose();
  }

  String get _normalizedWord => widget.word.trim().toUpperCase();

  int get _vowelCount {
    const vowels = 'AEIOU\u0410\u0415\u0418\u041E\u0423\u040E\u042D\u042E\u042F';
    int count = 0;
    for (final char in _normalizedWord.runes) {
      final s = String.fromCharCode(char);
      if (vowels.contains(s) || s == "O'" || s == "O’" || s == "G'") {
        count++;
      }
    }
    return count;
  }

  int get _consonantCount {
    final len = _normalizedWord.length;
    final v = _vowelCount;
    return (len - v) < 0 ? 0 : (len - v);
  }

  int get _wordScore {
    // Calculates scrabble-style score based on length and rare letters
    int score = _normalizedWord.length * 2;
    for (final char in _normalizedWord.runes) {
      final c = String.fromCharCode(char);
      if (c == 'F' || c == 'H' || c == 'J' || c == 'Q' || c == 'X' || c == 'V') {
        score += 3;
      }
    }
    return score;
  }

  Future<void> _copyWord() async {
    await Clipboard.setData(ClipboardData(text: _normalizedWord));
    HapticFeedback.selectionClick();
    SoundEffects.instance.playTap();
    if (mounted) {
      setState(() => _copied = true);
      _copyTimer?.cancel();
      _copyTimer = Timer(const Duration(milliseconds: 1600), () {
        if (mounted) setState(() => _copied = false);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final wordUpper = _normalizedWord;
    final def = WordDefinitionService.getDefinition(wordUpper);

    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 420, maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: WBSheet(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  WBPill(
                    label: "SO'Z IZOHI",
                    tone: WBTone.teal,
                    icon: Icons.menu_book_rounded,
                    size: 13,
                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                  ),
                  const Spacer(),
                  WBButton.quiet(
                    onTap: () => Navigator.of(context).pop(),
                    width: 44,
                    height: 44,
                    radius: 14,
                    padding: EdgeInsets.zero,
                    semanticLabel: 'Yopish',
                    child: Text('✕', style: TextStyle(fontSize: 16, height: 1, color: WBColors.text)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildWordCard(
                        word: wordUpper,
                        syllables: widget.syllables ?? def.syllables,
                        facts: [
                          widget.partOfSpeech ?? def.partOfSpeech,
                          '${wordUpper.length} harf',
                          '+$_wordScore ball',
                          if ((widget.ipa ?? def.ipa) case final ipa? when ipa.isNotEmpty) ipa,
                        ],
                      ),
                      const SizedBox(height: 12),
                      _Section(
                        icon: Icons.lightbulb_rounded,
                        tone: WBTone.yellow,
                        title: "MA'NOSI",
                        child: Text(
                          widget.meaning ?? def.meaning,
                          style: WBText.grotesk(size: 16, height: 1.5, weight: FontWeight.w500),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _Section(
                        icon: Icons.format_quote_rounded,
                        tone: WBTone.purple,
                        title: "MISOL VA QO'LLANISHI",
                        child: Text(
                          widget.example ?? def.example,
                          style: WBText.grotesk(
                            size: 15.5,
                            height: 1.5,
                            color: WBColors.textA(.8),
                          ).copyWith(fontStyle: FontStyle.italic),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _buildStats(wordUpper),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              WBButton(
                onTap: () {
                  SoundEffects.instance.playTap();
                  Navigator.of(context).pop();
                },
                tone: WBTone.green,
                label: 'Tushunarli',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWordCard({required String word, required String syllables, required List<String> facts}) {
    final tone = WBTone.teal;
    return WBCard(
      tone: tone,
      solid: true,
      radius: 24,
      padding: const EdgeInsets.fromLTRB(18, 16, 16, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(word, style: WBText.title(size: 34, color: tone.ink)),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      syllables,
                      style: WBText.grotesk(size: 15.5, weight: FontWeight.w600, color: tone.ink),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              WBButton.white(
                onTap: _copyWord,
                tone: tone,
                icon: _copied ? Icons.check_rounded : Icons.copy_rounded,
                label: _copied ? 'Nusxa olindi' : 'Nusxa',
                width: null,
                height: 42,
                radius: 14,
                fontSize: 13.5,
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final fact in facts)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .42),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    fact,
                    style: WBText.grotesk(size: 13, weight: FontWeight.w700, color: tone.ink),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStats(String word) {
    return WBCard(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: _Stat(
              label: 'Bosh / Oxir',
              value: '${word[0]} → ${word[word.length - 1]}',
              tone: WBTone.blue,
            ),
          ),
          Expanded(child: _Stat(label: 'Unlilar', value: '$_vowelCount ta', tone: WBTone.rose)),
          Expanded(child: _Stat(label: 'Undoshlar', value: '$_consonantCount ta', tone: WBTone.orange)),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.icon, required this.tone, required this.title, required this.child});

  final IconData icon;
  final WBTone tone;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return WBCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              WBIconTile(icon: icon, tone: tone, size: 30),
              const SizedBox(width: 10),
              Expanded(child: Text(title, style: WBText.caps(color: tone.text))),
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.tone});

  final String label;
  final String value;
  final WBTone tone;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(value, style: WBText.mono(size: 17, weight: FontWeight.w700, color: tone.text)),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: WBText.grotesk(size: 13, weight: FontWeight.w500, color: WBColors.textA(.68)),
        ),
      ],
    );
  }
}
