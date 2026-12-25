import 'package:flutter/material.dart';

import '../api/models.dart';
import '../theme.dart';
import '../utils/word_share_service.dart';
import 'primary_button.dart';

/// The word of the day as a picture to send to friends: the word on a white
/// plate, on a card of flat colour. It leaves the app, so it looks the same
/// whichever palette the app is in.
class WordShareCard extends StatelessWidget {
  const WordShareCard({
    super.key,
    required this.word,
    this.style = WordShareStyle.indigoGlass,
    this.practicedCount = 0,
  });

  final PracticeWordDto word;
  final WordShareStyle style;
  final int practicedCount;

  static const double cardWidth = 360;
  static const double cardHeight = 450;

  String get _endingLetter {
    final clean = word.word.trim();
    if (clean.isEmpty) return '·';
    return clean.substring(clean.length - 1).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final tone = style.tone;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      width: cardWidth,
      height: cardHeight,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: tone.fill, borderRadius: BorderRadius.circular(28)),
      child: Stack(
        children: [
          // Two blank tiles falling out of the corners.
          Positioned(top: -52, right: -34, child: _BlankTile(color: tone.lip, size: 150, angle: .34)),
          Positioned(bottom: -58, left: -40, child: _BlankTile(color: tone.lip, size: 160, angle: -.3)),
          Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'WORD OF THE DAY',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WBText.caps(size: 15, color: tone.ink),
                      ),
                    ),
                    const SizedBox(width: 10),
                    _LetterPlate(letter: _endingLetter, tone: tone, size: 46),
                  ],
                ),
                const SizedBox(height: 14),
                Expanded(child: _buildPlate(tone)),
                const SizedBox(height: 16),
                _buildFooter(tone),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlate(WBTone tone) {
    return ChunkyFace(
      face: Colors.white,
      lip: tone.lip,
      border: null,
      pressed: false,
      radius: 24,
      depth: 5,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // A long word gets smaller rather than broken in two.
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(word.word, maxLines: 1, style: WBText.title(size: 46, color: tone.ink)),
            ),
            if (word.ipa.trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                word.ipa,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: WBText.mono(size: 17, weight: FontWeight.w600, color: tone.onWhite),
              ),
            ],
            const SizedBox(height: 14),
            Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(color: tone.fill, borderRadius: BorderRadius.circular(99)),
            ),
            const SizedBox(height: 14),
            Flexible(
              child: Text(
                word.meaning,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: WBText.grotesk(size: 18, weight: FontWeight.w500, height: 1.4, color: tone.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFooter(WBTone tone) {
    return Row(
      children: [
        _LetterPlate(letter: 'W', tone: tone, size: 40),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Word Battle',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: WBText.grotesk(size: 17, weight: FontWeight.w700, height: 1.15, color: tone.ink),
              ),
              Text(
                'KUNLIK MASHQ',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: WBText.caps(size: 11, color: tone.ink),
              ),
            ],
          ),
        ),
        if (practicedCount > 0) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(99)),
            child: Text(
              "+$practicedCount so'z",
              style: WBText.grotesk(size: 15, weight: FontWeight.w700, color: WBTone.green.onWhite),
            ),
          ),
        ],
      ],
    );
  }
}

/// A white letter tile, for the card's own colour to be the ground under it.
class _LetterPlate extends StatelessWidget {
  const _LetterPlate({required this.letter, required this.tone, required this.size});

  final String letter;
  final WBTone tone;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: ChunkyFace(
        face: Colors.white,
        lip: tone.lip,
        border: null,
        pressed: false,
        radius: size * .3,
        child: Center(
          child: Text(
            letter,
            style: WBText.grotesk(
              size: size * .5,
              weight: FontWeight.w700,
              height: 1,
              color: tone.onWhite,
            ),
          ),
        ),
      ),
    );
  }
}

class _BlankTile extends StatelessWidget {
  const _BlankTile({required this.color, required this.size, required this.angle});

  final Color color;
  final double size;
  final double angle;

  @override
  Widget build(BuildContext context) => Transform.rotate(
        angle: angle,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: color.withValues(alpha: .45),
            borderRadius: BorderRadius.circular(size * .24),
          ),
        ),
      );
}
