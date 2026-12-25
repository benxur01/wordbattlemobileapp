import 'package:flutter/material.dart';

import '../theme.dart';
import 'primary_button.dart';

/// The surface everything on a screen is grouped on: a 2px outline with a
/// thicker bottom edge, so a card looks like something that can be picked up.
///
/// With a [tone] the card is washed in that hue; [solid] paints it in the hue
/// itself, for the one card on a screen that has to be seen first. Given an
/// [onTap] it sinks onto its bottom edge the way a [WBButton] does.
class WBCard extends StatelessWidget {
  const WBCard({
    super.key,
    required this.child,
    this.tone,
    this.solid = false,
    this.padding = const EdgeInsets.all(16),
    this.radius = 18,
    this.onTap,
    this.semanticLabel,
  }) : assert(!solid || tone != null, 'a solid card needs a hue to be painted in');

  final Widget child;
  final WBTone? tone;
  final bool solid;
  final EdgeInsets padding;
  final double radius;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    if (onTap == null) return _surface(pressed: false, hovered: false);
    return Pressable.builder(
      onTap: onTap,
      semanticLabel: semanticLabel,
      builder: (context, pressed, hovered) => _surface(pressed: pressed, hovered: hovered),
    );
  }

  Widget _surface({required bool pressed, required bool hovered}) {
    final tone = this.tone;
    final face = solid ? tone!.fill : (tone?.tint ?? WBColors.bgSurface);
    final edge = solid ? tone!.lip : (tone?.edge ?? WBColors.border);
    return ChunkyFace(
      face: hovered ? Color.alphaBlend(WBColors.whiteA(.05), face) : face,
      lip: edge,
      border: solid ? null : edge,
      pressed: pressed,
      radius: radius,
      depth: solid ? 5 : 2,
      child: Padding(padding: padding, child: child),
    );
  }
}

/// A short status or label in a rounded tag. Without a [tone] it is a quiet
/// grey one; [solid] is for the few that have to stand out on a coloured card.
class WBPill extends StatelessWidget {
  const WBPill({
    super.key,
    required this.label,
    this.tone,
    this.solid = false,
    this.icon,
    this.size = 12,
    this.padding = const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
  });

  final String label;
  final WBTone? tone;
  final bool solid;
  final IconData? icon;
  final double size;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final tone = this.tone;
    final foreground = solid ? tone!.ink : (tone?.text ?? WBColors.textA(.68));
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: solid ? tone!.fill : (tone?.tint ?? WBColors.bgElevated),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: size + 3, color: foreground),
            SizedBox(width: size * .45),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: WBText.grotesk(
                size: size,
                weight: FontWeight.w700,
                color: foreground,
                letterSpacing: .03,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
