import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../api/models.dart';
import '../theme.dart';
import 'primary_button.dart';
import 'wb_mark.dart';

/// A solid square of one hue with its own darker bottom edge — the block the
/// icons and the letters are printed on.
class WBTile extends StatelessWidget {
  const WBTile({
    super.key,
    required this.tone,
    required this.child,
    this.size = 44,
    this.radius,
  });

  final WBTone tone;
  final Widget child;
  final double size;

  /// Follows [size] unless it is given.
  final double? radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tone.fill,
        borderRadius: BorderRadius.circular(radius ?? size * .3),
        border: Border(bottom: BorderSide(color: tone.lip, width: (size * .075).clamp(2, 7))),
      ),
      alignment: Alignment.center,
      child: child,
    );
  }
}

/// The coloured tile that opens a card or a row and says which part of the app
/// it belongs to.
class WBIconTile extends StatelessWidget {
  const WBIconTile({super.key, required this.icon, required this.tone, this.size = 44, this.radius});

  final IconData icon;
  final WBTone tone;
  final double size;
  final double? radius;

  @override
  Widget build(BuildContext context) => WBTile(
        tone: tone,
        size: size,
        radius: radius,
        child: Icon(icon, size: size * .54, color: tone.ink),
      );
}

/// One letter on a tile: those lying around the logo, and the letter the next
/// word has to begin with.
class LetterTile extends StatelessWidget {
  const LetterTile({super.key, required this.letter, required this.tone, this.size = 44});

  final String letter;
  final WBTone tone;
  final double size;

  @override
  Widget build(BuildContext context) => WBTile(
        tone: tone,
        size: size,
        // The tile does not grow with the type, so a letter too large for it
        // shrinks instead of losing its sides.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            letter,
            style: WBText.grotesk(size: size * .54, weight: FontWeight.w700, color: tone.ink, height: 1),
          ),
        ),
      );
}

/// The colour a player is drawn in wherever they are one of many: picked from
/// their id, so the same person keeps it on every list in the app.
WBTone avatarTone(int userId) {
  final tones = [
    WBTone.rose,
    WBTone.teal,
    WBTone.purple,
    WBTone.orange,
    WBTone.blue,
    WBTone.green,
  ];
  return tones[userId.abs() % tones.length];
}

/// A player's initial on a flat patch of colour.
class WBAvatar extends StatelessWidget {
  const WBAvatar({
    super.key,
    required this.initial,
    required this.tone,
    this.size = 42,
    this.circle = false,
    this.ring,
  });

  /// [user] in their own colour — see [avatarTone].
  WBAvatar.of(UserDto user, {super.key, this.size = 42, this.circle = false, this.ring})
      : initial = user.initial,
        tone = avatarTone(user.id);

  final String initial;
  final WBTone tone;
  final double size;
  final bool circle;

  /// A line around the avatar, set off from it by a gap — whose turn it is.
  final Color? ring;

  @override
  Widget build(BuildContext context) {
    final radius = size * .32;
    final face = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tone.fill,
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : BorderRadius.circular(radius),
      ),
      alignment: Alignment.center,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          initial,
          style: WBText.grotesk(size: size * .42, weight: FontWeight.w700, color: tone.ink, height: 1),
        ),
      ),
    );
    final ring = this.ring;
    if (ring == null) return face;

    // Drawn outside the avatar's own box, so taking the turn does not move
    // whatever is laid out beside it.
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: -5,
          top: -5,
          right: -5,
          bottom: -5,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: circle ? BoxShape.circle : BoxShape.rectangle,
              borderRadius: circle ? null : BorderRadius.circular(radius + 5),
              border: Border.all(color: ring, width: 3),
            ),
          ),
        ),
        face,
      ],
    );
  }
}

/// Where one tile of a [LetterPile] lies: its centre as a fraction of the pile,
/// its edge as a fraction of the pile's width, and how far it is turned.
typedef _PiledLetter = ({String letter, WBTone tone, double x, double y, double size, double turn});

/// Letter tiles thrown down at angles: the app's own picture of a word being
/// put together. It stands where another app would put a mascot — the hero card,
/// the sign-in screen, the loading screen. The tiles bob where they lie, unless
/// the phone asks for less motion.
class LetterPile extends StatefulWidget {
  /// "SO'Z", the word for word.
  LetterPile.word({super.key, this.width = 112, this.height = 104})
      : _mark = null,
        _tiles = [
          (letter: 'S', tone: WBTone.yellow, x: .24, y: .60, size: .40, turn: -.035),
          (letter: "O'", tone: WBTone.rose, x: .55, y: .27, size: .36, turn: .02),
          (letter: 'Z', tone: WBTone.blue, x: .78, y: .68, size: .42, turn: .03),
        ];

  /// The mark from the app's icon, with letters thrown down around it.
  LetterPile.logo({super.key, this.width = 220, this.height = 150})
      : _mark = .56,
        // Two of them in the corners the mark leaves empty, two beside it.
        _tiles = [
          (letter: 'O', tone: WBTone.yellow, x: .10, y: .40, size: .20, turn: -.045),
          (letter: 'R', tone: WBTone.rose, x: .75, y: .19, size: .18, turn: .04),
          (letter: 'D', tone: WBTone.purple, x: .90, y: .64, size: .20, turn: -.03),
          (letter: 'S', tone: WBTone.orange, x: .26, y: .85, size: .18, turn: .035),
        ];

  final List<_PiledLetter> _tiles;

  /// How much of the pile's width the [WBMark] in the middle of it takes, on
  /// top of the rest. Null for a pile of letters alone.
  final double? _mark;
  final double width;
  final double height;

  @override
  State<LetterPile> createState() => _LetterPileState();
}

class _LetterPileState extends State<LetterPile> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    reducedMotion(context) ? _c.stop() : _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// Each piece a little behind the one before it, so the pile never moves as a
  /// block.
  Widget _bobbing(int i, Widget child) => AnimatedBuilder(
        animation: _c,
        builder: (context, child) => Transform.translate(
          offset: Offset(0, math.sin((_c.value + i * .21) * 2 * math.pi) * widget.width * .014),
          child: child,
        ),
        child: child,
      );

  @override
  Widget build(BuildContext context) {
    final mark = widget._mark;
    return ExcludeSemantics(
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (final (i, tile) in widget._tiles.indexed)
              Positioned(
                left: tile.x * widget.width - tile.size * widget.width / 2,
                top: tile.y * widget.height - tile.size * widget.width / 2,
                child: _bobbing(
                  i,
                  Transform.rotate(
                    angle: tile.turn * 2 * math.pi,
                    child: LetterTile(letter: tile.letter, tone: tile.tone, size: tile.size * widget.width),
                  ),
                ),
              ),
            if (mark != null)
              Positioned.fill(
                child: _bobbing(
                  widget._tiles.length,
                  Center(child: WBMark(width: mark * widget.width)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
