import 'package:flutter/material.dart';

import '../theme.dart';
import 'primary_button.dart';

/// A small square button that is only an icon: back, share, refresh.
class WBSquareButton extends StatelessWidget {
  const WBSquareButton({
    super.key,
    required this.icon,
    required this.onTap,
    required this.semanticLabel,
    this.size = 44,
    this.iconSize = 18,
    this.tone,
    this.active = false,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String semanticLabel;
  final double size;
  final double iconSize;
  final WBTone? tone;

  /// Washes the button in [tone] while what it opens is open.
  final bool active;

  @override
  Widget build(BuildContext context) {
    final tone = this.tone;
    if (!active || tone == null) {
      return WBButton.quiet(
        onTap: onTap,
        tone: tone,
        width: size,
        height: size,
        radius: size * .32,
        padding: EdgeInsets.zero,
        semanticLabel: semanticLabel,
        child: Icon(icon, size: iconSize),
      );
    }
    return SizedBox.square(
      dimension: size,
      child: Pressable.builder(
        onTap: onTap,
        semanticLabel: semanticLabel,
        builder: (context, pressed, _) => ChunkyFace(
          face: tone.tint,
          border: tone.edge,
          lip: tone.edge,
          pressed: pressed,
          radius: size * .32,
          child: Center(child: Icon(icon, size: iconSize, color: tone.text)),
        ),
      ),
    );
  }
}

/// The bar at the top of every screen that has somewhere to go back to: the
/// way out on the left, the title in the middle, up to two actions on the right.
class WBScreenHeader extends StatelessWidget {
  const WBScreenHeader({
    super.key,
    required this.onBack,
    this.title,
    this.subtitle,
    this.center,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(20, 10, 20, 12),
  });

  final VoidCallback onBack;
  final String? title;

  /// The lines under [title], already styled.
  final List<Widget>? subtitle;

  /// Takes the place of the title altogether — the practice screen's switcher.
  final Widget? center;

  /// Null leaves a gap as wide as the back button, so the title stays centred.
  final Widget? trailing;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: WBColors.border, width: 2)),
      ),
      child: Row(
        children: [
          WBSquareButton(icon: Icons.arrow_back_ios_new, iconSize: 16, onTap: onBack, semanticLabel: 'Orqaga'),
          const SizedBox(width: 10),
          Expanded(
            child: center ??
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: WBText.grotesk(size: 18, weight: FontWeight.w700),
                    ),
                    ...?subtitle,
                  ],
                ),
          ),
          const SizedBox(width: 10),
          trailing ?? const SizedBox(width: 44),
        ],
      ),
    );
  }
}
