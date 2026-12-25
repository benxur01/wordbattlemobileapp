import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';
import 'primary_button.dart';

export 'confetti_cannon.dart';

/// Confetti falling down the win screen. Every piece has its own place, size,
/// colour, speed and delay, so the fall never repeats itself visibly.
class ConfettiRain extends StatelessWidget {
  const ConfettiRain({super.key});

  static List<_Piece> get _pieces => [
        _Piece(left: .05, width: 11, height: 18, color: WBTone.yellow.fill, durationMs: 3600, delayMs: 0),
        _Piece(left: .13, width: 9, height: 14, color: WBTone.rose.fill, durationMs: 4200, delayMs: 2100),
        _Piece(left: .22, width: 10, height: 16, color: WBTone.blue.fill, durationMs: 3900, delayMs: 1200),
        _Piece(left: .33, width: 9, height: 15, color: WBTone.purple.fill, durationMs: 4400, delayMs: 400),
        _Piece(left: .42, width: 11, height: 12, color: WBTone.orange.fill, durationMs: 3700, delayMs: 2700),
        _Piece(left: .55, width: 9, height: 17, color: WBTone.yellow.fill, durationMs: 4100, delayMs: 900),
        _Piece(left: .64, width: 10, height: 13, color: WBTone.teal.fill, durationMs: 3800, delayMs: 1900),
        _Piece(left: .73, width: 9, height: 16, color: WBTone.rose.fill, durationMs: 4300, delayMs: 200),
        _Piece(left: .82, width: 11, height: 15, color: WBTone.blue.fill, durationMs: 3600, delayMs: 1500),
        _Piece(left: .92, width: 10, height: 18, color: WBTone.yellow.fill, durationMs: 4000, delayMs: 3000),
      ];

  @override
  Widget build(BuildContext context) {
    if (reducedMotion(context)) return const SizedBox.shrink();
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          return Stack(
            children: [
              for (final p in _pieces)
                Positioned(
                  left: constraints.maxWidth * p.left,
                  top: 0,
                  child: _FallingPiece(piece: p, travel: constraints.maxHeight * .8),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Piece {
  const _Piece({
    required this.left,
    required this.width,
    required this.height,
    required this.color,
    required this.durationMs,
    required this.delayMs,
  });

  final double left;
  final double width;
  final double height;
  final Color color;
  final int durationMs;
  final int delayMs;
}

class _FallingPiece extends StatefulWidget {
  const _FallingPiece({required this.piece, required this.travel});

  final _Piece piece;
  final double travel;

  @override
  State<_FallingPiece> createState() => _FallingPieceState();
}

class _FallingPieceState extends State<_FallingPiece> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.piece.durationMs),
  )..repeat();

  /// The delay as a phase offset, so no extra timer has to be scheduled (and
  /// left dangling) per confetti piece.
  late final double _phase = widget.piece.delayMs / widget.piece.durationMs;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        final t = (_c.value + 1 - _phase % 1) % 1.0;
        final y = -40 + widget.travel * t;
        // Solid until near the end: half-transparent, a piece passing over a line
        // of text looks like a stain on it.
        final opacity = t < 0.08 ? t / 0.08 : (1 - t) / .2;
        return Transform.translate(
          offset: Offset(0, y),
          child: Transform.rotate(
            angle: t * 420 * math.pi / 180,
            child: Opacity(opacity: opacity.clamp(0.0, 1.0), child: child),
          ),
        );
      },
      child: Container(
        width: widget.piece.width,
        height: widget.piece.height,
        decoration: BoxDecoration(color: widget.piece.color, borderRadius: BorderRadius.circular(3)),
      ),
    );
  }
}
