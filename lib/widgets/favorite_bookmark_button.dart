import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio/sound_effects.dart';
import '../theme.dart';
import 'primary_button.dart';

/// The heart that keeps a word: it fills in, springs and throws off a few sparks
/// when it is turned on.
class FavoriteBookmarkButton extends StatefulWidget {
  const FavoriteBookmarkButton({
    super.key,
    required this.isFavorite,
    required this.onTap,
    this.wordLabel,
    this.size = 40,
    this.compact = false,
    this.white = false,
  });

  final bool isFavorite;
  final VoidCallback? onTap;
  final String? wordLabel;
  final double size;

  /// Draws nothing around the heart until it is filled — for a row that already
  /// has an outline of its own.
  final bool compact;

  /// For a card painted in a colour of its own: white whichever palette is
  /// behind it.
  final bool white;

  @override
  State<FavoriteBookmarkButton> createState() => _FavoriteBookmarkButtonState();
}

class _FavoriteBookmarkButtonState extends State<FavoriteBookmarkButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );

  late final Animation<double> _bounceScale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(begin: 1.0, end: 0.78).chain(CurveTween(curve: Curves.easeOut)),
      weight: 18,
    ),
    TweenSequenceItem(
      tween: Tween(begin: 0.78, end: 1.24).chain(CurveTween(curve: Curves.easeOutBack)),
      weight: 42,
    ),
    TweenSequenceItem(
      tween: Tween(begin: 1.24, end: 0.96).chain(CurveTween(curve: Curves.easeInOut)),
      weight: 20,
    ),
    TweenSequenceItem(
      tween: Tween(begin: 0.96, end: 1.0).chain(CurveTween(curve: Curves.easeOut)),
      weight: 20,
    ),
  ]).animate(_controller);

  @override
  void didUpdateWidget(covariant FavoriteBookmarkButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isFavorite && widget.isFavorite) {
      _controller.forward(from: 0);
    } else if (oldWidget.isFavorite && !widget.isFavorite) {
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleTap() {
    if (widget.onTap == null) return;
    HapticFeedback.lightImpact();
    if (!widget.isFavorite) {
      SoundEffects.instance.playWordSuccess();
    } else {
      SoundEffects.instance.playTap();
    }
    widget.onTap!();
  }

  @override
  Widget build(BuildContext context) {
    final tone = WBTone.rose;
    final wordDesc = widget.wordLabel != null && widget.wordLabel!.isNotEmpty
        ? "${widget.wordLabel} so'zini"
        : "So'zni";
    final semanticsLabel = widget.isFavorite
        ? "$wordDesc sevimlilardan olish"
        : "$wordDesc sevimlilarga saqlash";

    return Semantics(
      button: true,
      selected: widget.isFavorite,
      excludeSemantics: true,
      label: semanticsLabel,
      child: Pressable(
        onTap: _handleTap,
        pressScale: .9,
        borderRadius: BorderRadius.circular(widget.size * .32),
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            final burst = _controller.isAnimating ? _controller.value : 0.0;
            final edge = widget.isFavorite ? tone.edge : WBColors.border;
            final heart = widget.white
                ? tone.onWhite
                : (widget.isFavorite ? tone.text : WBColors.textA(.68));
            return CustomPaint(
              painter: burst > 0 && burst < 1
                  ? _BookmarkSparkPainter(progress: burst, color: tone.fill)
                  : null,
              child: Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  color: widget.white
                      ? Colors.white
                      : widget.isFavorite
                          ? tone.tint
                          : (widget.compact ? Colors.transparent : WBColors.bgSurface),
                  border: widget.white || (widget.compact && !widget.isFavorite)
                      ? null
                      : Border.all(color: edge, width: 2),
                  borderRadius: BorderRadius.circular(widget.size * .32),
                ),
                alignment: Alignment.center,
                child: Transform.scale(
                  scale: _controller.isAnimating ? _bounceScale.value : 1.0,
                  child: Icon(
                    widget.isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                    size: widget.size * .54,
                    color: heart,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _BookmarkSparkPainter extends CustomPainter {
  _BookmarkSparkPainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final baseRadius = math.min(size.width, size.height) * 0.42;
    final eased = Curves.easeOutCubic.transform(progress);
    final fade = (1.0 - progress).clamp(0.0, 1.0);

    // Expanding soft fill pulse ring
    final ringPaint = Paint()
      ..color = color.withValues(alpha: fade * 0.38)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2 * (1.0 - eased * 0.55);
    canvas.drawCircle(center, baseRadius * (0.75 + eased * 0.72), ringPaint);

    // 6 radial micro-sparks
    const count = 6;
    final sparkPaint = Paint()
      ..color = color.withValues(alpha: fade * 0.85)
      ..style = PaintingStyle.fill;
    for (var i = 0; i < count; i++) {
      final angle = (math.pi * 2 / count) * i - math.pi / 6;
      final dist = baseRadius * (0.9 + eased * 0.75);
      final pos = center + Offset(math.cos(angle) * dist, math.sin(angle) * dist);
      canvas.drawCircle(pos, 2.0 * (1.0 - eased * 0.4), sparkPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _BookmarkSparkPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
