import 'dart:math' as math;
import 'package:flutter/material.dart';

import 'primary_button.dart';

/// Tier of fire intensity based on current streak count.
enum StreakFlameTier {
  gentle,
  vibrant,
  blazing;

  static StreakFlameTier fromDays(int days) {
    if (days >= 7) return StreakFlameTier.blazing;
    if (days >= 3) return StreakFlameTier.vibrant;
    return StreakFlameTier.gentle;
  }

  /// The tongue of the flame. These sit outside [WBTone] because a flame is the
  /// same fire in both palettes, and what tells the tiers apart is how hot it
  /// burns rather than which part of the app it belongs to.
  Color get primaryColor {
    switch (this) {
      case StreakFlameTier.gentle:
        return const Color(0xFFFFAB1A);
      case StreakFlameTier.vibrant:
        return const Color(0xFFFF9600);
      case StreakFlameTier.blazing:
        return const Color(0xFFFF6A13);
    }
  }

  /// The core.
  Color get innerColor {
    switch (this) {
      case StreakFlameTier.gentle:
        return const Color(0xFFFFE38A);
      case StreakFlameTier.vibrant:
        return const Color(0xFFFFD640);
      case StreakFlameTier.blazing:
        return const Color(0xFFFFC800);
    }
  }
}

/// A flat two-colour flame whose tongue sways, with embers rising off it.
class LiveStreakFlame extends StatefulWidget {
  const LiveStreakFlame({
    super.key,
    this.size = 24.0,
    this.tier = StreakFlameTier.vibrant,
    this.animate = true,
    this.showEmbers = true,
  });

  /// Size (width and height bounding box) of the flame.
  final double size;

  /// Fire tier reflecting streak progression.
  final StreakFlameTier tier;

  /// Whether the flame and embers should animate. They hold still regardless
  /// when the phone asks for less motion.
  final bool animate;

  /// Whether to emit floating heat ember sparks.
  final bool showEmbers;

  @override
  State<LiveStreakFlame> createState() => _LiveStreakFlameState();
}

class _LiveStreakFlameState extends State<LiveStreakFlame>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  bool get _moving => widget.animate && !reducedMotion(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _moving ? _controller.repeat() : _controller.stop();
  }

  @override
  void didUpdateWidget(LiveStreakFlame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animate != oldWidget.animate) {
      _moving ? _controller.repeat() : _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final moving = _moving;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return CustomPaint(
          size: Size(s, s * 1.3),
          painter: _FlamePainter(
            progress: moving ? _controller.value : 0.5,
            tier: widget.tier,
            // Frozen embers read as dirt around the flame.
            showEmbers: widget.showEmbers && moving,
          ),
        );
      },
    );
  }
}

class _FlamePainter extends CustomPainter {
  _FlamePainter({
    required this.progress,
    required this.tier,
    required this.showEmbers,
  });

  final double progress;
  final StreakFlameTier tier;
  final bool showEmbers;

  static final List<({double xSeed, double ySeed, double size, double speed})> _embers = [
    (xSeed: -0.22, ySeed: 0.1, size: 1.8, speed: 1.0),
    (xSeed: 0.18, ySeed: 0.35, size: 1.5, speed: 1.2),
    (xSeed: -0.08, ySeed: 0.6, size: 2.2, speed: 0.85),
    (xSeed: 0.28, ySeed: 0.8, size: 1.4, speed: 1.1),
    (xSeed: -0.15, ySeed: 0.95, size: 1.9, speed: 0.95),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;

    final primary = tier.primaryColor;
    final inner = tier.innerColor;

    // 1. Outer tongue
    final wave1 = math.sin(progress * 2 * math.pi) * (w * 0.08);
    final wave2 = math.cos(progress * 2 * math.pi) * (h * 0.04);
    final tipY = (h * 0.08) + wave2;

    final outerPath = Path();
    outerPath.moveTo(cx, tipY);
    // Right side curve
    outerPath.cubicTo(
      cx + (w * 0.5) + wave1,
      h * 0.35,
      cx + (w * 0.52),
      h * 0.8,
      cx + (w * 0.2),
      h * 0.95,
    );
    // Base bottom curve
    outerPath.quadraticBezierTo(cx, h * 0.98, cx - (w * 0.2), h * 0.95);
    // Left side curve
    outerPath.cubicTo(
      cx - (w * 0.52),
      h * 0.8,
      cx - (w * 0.5) - wave1,
      h * 0.35,
      cx,
      tipY,
    );
    outerPath.close();

    canvas.drawPath(outerPath, Paint()..color = primary);

    // 2. Core
    final coreW = w * 0.55;
    final coreTipY = (h * 0.38) + wave2 * 0.5;

    final innerPath = Path();
    innerPath.moveTo(cx, coreTipY);
    innerPath.cubicTo(
      cx + (coreW * 0.5) + wave1 * 0.5,
      h * 0.55,
      cx + (coreW * 0.45),
      h * 0.82,
      cx + (coreW * 0.15),
      h * 0.92,
    );
    innerPath.quadraticBezierTo(cx, h * 0.94, cx - (coreW * 0.15), h * 0.92);
    innerPath.cubicTo(
      cx - (coreW * 0.45),
      h * 0.82,
      cx - (coreW * 0.5) - wave1 * 0.5,
      h * 0.55,
      cx,
      coreTipY,
    );
    innerPath.close();

    canvas.drawPath(innerPath, Paint()..color = inner);

    // 3. Rising embers
    if (showEmbers) {
      final emberPaint = Paint()..style = PaintingStyle.fill;

      for (final ember in _embers) {
        final cycle = (progress * ember.speed + ember.ySeed) % 1.0;
        final emberY = (h * 0.5) - (cycle * h * 0.6);
        final emberX = cx + (ember.xSeed * w) + math.sin(cycle * 3 * math.pi) * (w * 0.12);

        final opacity = (1.0 - cycle).clamp(0.0, 1.0);
        final currentSize = ember.size * (1.0 - cycle * 0.4);

        emberPaint.color = Color.lerp(inner, primary, cycle)!.withValues(alpha: opacity * 0.9);
        canvas.drawCircle(Offset(emberX, emberY), currentSize, emberPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FlamePainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.tier != tier;
  }
}
