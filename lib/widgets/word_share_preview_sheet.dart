import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/models.dart';
import '../audio/sound_effects.dart';
import '../theme.dart';
import '../utils/word_share_service.dart';
import 'primary_button.dart';
import 'wb_controls.dart';
import 'wb_header.dart';
import 'wb_sheet.dart';
import 'word_share_card.dart';

/// Shows the word-of-the-day card before it is sent: pick its colour, copy the
/// caption, or share it as a high-resolution PNG to Instagram Stories and
/// Telegram.
class WordSharePreviewSheet extends StatefulWidget {
  const WordSharePreviewSheet({
    super.key,
    required this.word,
    this.practicedCount = 0,
  });

  final PracticeWordDto word;
  final int practicedCount;

  /// Presents [WordSharePreviewSheet] over the active scaffold.
  static Future<void> show(
    BuildContext context, {
    required PracticeWordDto word,
    int practicedCount = 0,
  }) {
    HapticFeedback.lightImpact();
    SoundEffects.instance.playTap();

    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 420),
      backgroundColor: Colors.transparent,
      barrierColor: WBColors.scrim,
      builder: (context) => WordSharePreviewSheet(
        word: word,
        practicedCount: practicedCount,
      ),
    );
  }

  @override
  State<WordSharePreviewSheet> createState() => _WordSharePreviewSheetState();
}

class _WordSharePreviewSheetState extends State<WordSharePreviewSheet> {
  final GlobalKey _cardBoundaryKey = GlobalKey();
  WordShareStyle _selectedStyle = WordShareStyle.indigoGlass;
  bool _copySuccess = false;
  bool _sharing = false;
  Timer? _copyTimer;

  @override
  void dispose() {
    _copyTimer?.cancel();
    super.dispose();
  }

  void _selectStyle(WordShareStyle style) {
    if (_selectedStyle == style) return;
    HapticFeedback.selectionClick();
    SoundEffects.instance.playTap();
    setState(() => _selectedStyle = style);
  }

  Future<void> _copyCaption() async {
    final text = WordShareService.buildCaption(
      widget.word,
      practicedCount: widget.practicedCount,
    );
    await Clipboard.setData(ClipboardData(text: text));
    HapticFeedback.selectionClick();
    SoundEffects.instance.playTap();
    if (!mounted) return;
    setState(() => _copySuccess = true);
    _copyTimer?.cancel();
    _copyTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _copySuccess = false);
    });
  }

  Future<void> _shareImage() async {
    if (_sharing) return;
    HapticFeedback.mediumImpact();
    setState(() => _sharing = true);
    try {
      await WordShareService.shareWordCard(
        boundaryKey: _cardBoundaryKey,
        word: widget.word,
        practicedCount: widget.practicedCount,
      );
      SoundEffects.instance.playWordSuccess();
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final previewMaxHeight = (media.size.height * 0.40).clamp(200.0, 320.0);

    return WBSheet(
      padding: EdgeInsets.fromLTRB(18, 10, 18, 18 + media.padding.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Kartani ulashish',
                      style: WBText.grotesk(size: 21, weight: FontWeight.w700, height: 1.2),
                    ),
                    Text(
                      'Instagram va Telegram uchun HD rasm',
                      style: WBText.grotesk(size: 13.5, color: WBColors.textA(.72)),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              WBSquareButton(
                icon: Icons.close_rounded,
                iconSize: 22,
                onTap: () => Navigator.of(context).pop(),
                semanticLabel: 'Yopish',
              ),
            ],
          ),
          const SizedBox(height: 16),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: previewMaxHeight),
                    child: FittedBox(
                      fit: BoxFit.contain,
                      child: RepaintBoundary(
                        key: _cardBoundaryKey,
                        child: WordShareCard(
                          word: widget.word,
                          style: _selectedStyle,
                          practicedCount: widget.practicedCount,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      for (final style in WordShareStyle.values)
                        WBChoiceChip(
                          label: style.label,
                          dot: style.accent,
                          selected: style == _selectedStyle,
                          tone: style.tone,
                          onTap: () => _selectStyle(style),
                          semanticLabel: '${style.label} karta uslubi',
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              WBButton.quiet(
                onTap: _copyCaption,
                tone: _copySuccess ? WBTone.green : WBTone.blue,
                icon: _copySuccess ? Icons.check_rounded : Icons.copy_rounded,
                label: _copySuccess ? 'Nusxalandi' : 'Matn',
                width: null,
                height: 54,
                fontSize: 15,
                padding: const EdgeInsets.symmetric(horizontal: 15),
                semanticLabel: 'Matnni nusxalash',
              ),
              const SizedBox(width: 10),
              Expanded(
                child: WBButton(
                  onTap: _shareImage,
                  loading: _sharing,
                  tone: WBTone.green,
                  icon: Icons.ios_share,
                  label: 'Rasmni ulashish',
                  height: 54,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  semanticLabel: 'Rasmni ulashish',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
