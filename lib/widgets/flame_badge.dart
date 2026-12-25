import 'package:flutter/material.dart';
import 'animated_flame.dart';
import 'primary_button.dart';

export 'animated_flame.dart';

/// The flickering flame beside every streak counter. From 12px up it is the
/// full two-colour [LiveStreakFlame]; below that there is only room for its
/// outline.
class FlameIcon extends StatefulWidget {
  const FlameIcon({
    super.key,
    this.width = 8,
    this.height = 11,
    this.animate = true,
    this.tier = StreakFlameTier.vibrant,
    this.showEmbers,
  });

  final double width;
  final double height;

  /// The lose screen and the profile badge draw the same shape holding still.
  final bool animate;

  /// Fire tier reflecting streak level.
  final StreakFlameTier tier;

  /// Whether to emit ember particles (defaults to true for icons >= 14px).
  final bool? showEmbers;

  @override
  State<FlameIcon> createState() => _FlameIconState();
}

class _FlameIconState extends State<FlameIcon> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.animate && !reducedMotion(context) ? _c.repeat(reverse: true) : _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.width >= 12) {
      return LiveStreakFlame(
        size: widget.width,
        tier: widget.tier,
        animate: widget.animate,
        showEmbers: widget.showEmbers ?? (widget.width >= 14),
      );
    }

    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        final t = Curves.easeInOut.transform(_c.value);
        return Transform.translate(
          offset: Offset(0, -2 * t),
          child: Transform.scale(
            scaleY: 1.0 + 0.14 * t,
            child: Opacity(opacity: 0.95 + 0.05 * t, child: child),
          ),
        );
      },
      child: Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: widget.tier.primaryColor,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(100),
            topRight: Radius.circular(100),
            bottomLeft: Radius.circular(60),
            bottomRight: Radius.circular(60),
          ),
        ),
      ),
    );
  }
}
