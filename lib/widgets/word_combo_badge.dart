import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio/sound_effects.dart';
import '../theme.dart';
import 'primary_button.dart';

/// Categories of combo achievements triggered on word submission.
enum WordComboType {
  longWord,
  rareLetter,
  speedDemon,
  megaCombo;

  String get defaultTitle {
    switch (this) {
      case WordComboType.longWord:
        return "UZUN SO'Z!";
      case WordComboType.rareLetter:
        return "NOYOB HARF!";
      case WordComboType.speedDemon:
        return "CHAQMOQ TEZKOR!";
      case WordComboType.megaCombo:
        return "AQLBOVAR QILMAS!";
    }
  }

  WBTone get tone {
    switch (this) {
      case WordComboType.longWord:
        return WBTone.blue;
      case WordComboType.rareLetter:
        return WBTone.yellow;
      case WordComboType.speedDemon:
        return WBTone.green;
      case WordComboType.megaCombo:
        return WBTone.rose;
    }
  }

  IconData get icon {
    switch (this) {
      case WordComboType.longWord:
        return Icons.auto_awesome_rounded;
      case WordComboType.rareLetter:
        return Icons.stars_rounded;
      case WordComboType.speedDemon:
        return Icons.bolt_rounded;
      case WordComboType.megaCombo:
        return Icons.local_fire_department_rounded;
    }
  }
}

/// A sticker that pops onto the board with a burst of sparkles, celebrating an
/// extraordinary word played in a duel.
class WordComboBadge extends StatefulWidget {
  const WordComboBadge({
    super.key,
    required this.type,
    this.title,
    this.subtitle,
    this.bonusPoints,
    this.duration = const Duration(milliseconds: 2100),
    this.onComplete,
    this.enableSound = true,
  });

  /// Category of the combo.
  final WordComboType type;

  /// Custom badge header title (defaults to [WordComboType.defaultTitle]).
  final String? title;

  /// Supporting subtitle description (e.g. "8 ta harf", "Q, X harflari").
  final String? subtitle;

  /// Bonus points awarded (e.g. +12).
  final int? bonusPoints;

  /// Total lifespan of the badge overlay.
  final Duration duration;

  /// Callback when the badge completes its presentation.
  final VoidCallback? onComplete;

  /// Whether to play celebratory audio chime and haptics on entry.
  final bool enableSound;

  @override
  State<WordComboBadge> createState() => _WordComboBadgeState();
}

class _WordComboBadgeState extends State<WordComboBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;
  late final Animation<double> _opacityAnimation;
  late final Animation<double> _particleProgress;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    );

    // Elastic pop entry (0.0 to 0.3)
    _scaleAnimation = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 0.0, end: 1.18)
            .chain(CurveTween(curve: Curves.easeOutBack)),
        weight: 35,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.18, end: 1.0)
            .chain(CurveTween(curve: Curves.easeInOut)),
        weight: 15,
      ),
      TweenSequenceItem(
        tween: ConstantTween<double>(1.0),
        weight: 35,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.0, end: 0.75)
            .chain(CurveTween(curve: Curves.easeInBack)),
        weight: 15,
      ),
    ]).animate(_controller);

    // Fade in and out
    _opacityAnimation = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 0.0, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 18,
      ),
      TweenSequenceItem(
        tween: ConstantTween<double>(1.0),
        weight: 64,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.0, end: 0.0)
            .chain(CurveTween(curve: Curves.easeInCubic)),
        weight: 18,
      ),
    ]).animate(_controller);

    // Sparkle particle expansion
    _particleProgress = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.08, 0.7, curve: Curves.easeOutQuart),
    );

    if (widget.enableSound) {
      SoundEffects.instance.playWordSuccess();
      HapticFeedback.mediumImpact();
    }

    _controller.forward().then((_) {
      if (mounted) {
        widget.onComplete?.call();
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = reducedMotion(context);
    final badge = FittedBox(fit: BoxFit.scaleDown, child: _badge());

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final opacity = _opacityAnimation.value;
        if (opacity <= 0.0) return const SizedBox.shrink();

        return Opacity(
          opacity: opacity.clamp(0.0, 1.0),
          child: Transform.scale(
            scale: still ? 1 : _scaleAnimation.value,
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                if (!still)
                  CustomPaint(
                    size: const Size(260, 100),
                    painter: _SparkleParticlesPainter(progress: _particleProgress.value),
                  ),
                child!,
              ],
            ),
          ),
        );
      },
      child: badge,
    );
  }

  Widget _badge() {
    final tone = widget.type.tone;
    final subtitle = widget.subtitle;
    final bonus = widget.bonusPoints ?? 0;

    // Turned a little, as if it had been stuck on in a hurry.
    return Transform.rotate(
      angle: -.03,
      child: ChunkyFace(
        face: tone.fill,
        lip: tone.lip,
        radius: 20,
        depth: 5,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 16, 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                alignment: Alignment.center,
                child: Icon(widget.type.icon, color: tone.onWhite, size: 25),
              ),
              const SizedBox(width: 11),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title ?? widget.type.defaultTitle,
                    style: WBText.grotesk(size: 17, weight: FontWeight.w700, color: tone.ink, height: 1.2),
                  ),
                  if (subtitle != null && subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      style: WBText.grotesk(size: 13, weight: FontWeight.w600, color: tone.ink, height: 1.25),
                    ),
                ],
              ),
              if (bonus > 0) ...[
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(color: tone.ink, borderRadius: BorderRadius.circular(11)),
                  child: Text(
                    '+$bonus',
                    style: WBText.mono(size: 15, weight: FontWeight.w700, color: tone.fill, height: 1.1),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The sparkles that fly out from behind the badge, in the colours of the
/// letter tiles.
class _SparkleParticlesPainter extends CustomPainter {
  _SparkleParticlesPainter({required this.progress});

  final double progress;

  static final List<({double angle, double distance, double size, double phase})> _particles = [
    (angle: 0.25, distance: 150.0, size: 9.0, phase: 0.1),
    (angle: 0.85, distance: 130.0, size: 7.0, phase: 0.3),
    (angle: 1.55, distance: 100.0, size: 9.0, phase: 0.0),
    (angle: 2.20, distance: 140.0, size: 7.5, phase: 0.2),
    (angle: 3.45, distance: 155.0, size: 9.5, phase: 0.15),
    (angle: 4.10, distance: 125.0, size: 7.0, phase: 0.25),
    (angle: 4.95, distance: 110.0, size: 10.0, phase: 0.05),
    (angle: 5.80, distance: 140.0, size: 8.0, phase: 0.18),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0.0 || progress >= 1.0) return;

    final center = Offset(size.width / 2, size.height / 2);
    final paint = Paint()..style = PaintingStyle.fill;
    final tones = [WBTone.yellow, WBTone.rose, WBTone.green, WBTone.purple];

    for (final (i, p) in _particles.indexed) {
      final effectiveProgress = (progress + p.phase).clamp(0.0, 1.0);
      final currentDistance = p.distance * effectiveProgress;
      final x = center.dx + math.cos(p.angle) * currentDistance;
      final y = center.dy + math.sin(p.angle) * (currentDistance * 0.6); // slight ellipse

      final opacity = (1.0 - effectiveProgress).clamp(0.0, 1.0);
      final particleSize = p.size * (1.0 - effectiveProgress * 0.5);

      paint.color = tones[i % tones.length].fill.withValues(alpha: opacity);

      // Draw diamond / 4-pointed star
      final path = Path()
        ..moveTo(x, y - particleSize)
        ..lineTo(x + particleSize * 0.5, y)
        ..lineTo(x, y + particleSize)
        ..lineTo(x - particleSize * 0.5, y)
        ..close();

      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SparkleParticlesPainter oldDelegate) => oldDelegate.progress != progress;
}
