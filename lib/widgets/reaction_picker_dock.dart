import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio/sound_effects.dart';
import '../theme.dart';

/// The default fixed reaction set accepted by the server.
const List<String> kDefaultDuelReactions = ['🔥', '😂', '👏', '😮', '🤝', '😢'];

/// The row of emoji a player reacts with. The one under the finger lifts out of
/// the row and grows, the way a dock icon does, with a tick and a chime when it
/// is let go.
class ReactionPickerDock extends StatelessWidget {
  const ReactionPickerDock({
    super.key,
    required this.onReact,
    this.reactions = kDefaultDuelReactions,
    this.itemSize = 32.0,
    this.spacing = 5.0,
    this.enableHaptics = true,
    this.enableAudio = true,
    this.onHapticFeedback,
    this.onAudioFeedback,
  });

  /// Invoked with the selected emoji string when tapped.
  final ValueChanged<String> onReact;

  /// The list of emoji strings to render in the dock.
  final List<String> reactions;

  /// The default width and height of each unmagnified emoji tile.
  final double itemSize;

  /// The horizontal gap between adjacent emoji tiles.
  final double spacing;

  /// Whether to fire light tactile haptics on selection.
  final bool enableHaptics;

  /// Whether to trigger the crisp UI tap chime on selection.
  final bool enableAudio;

  /// Optional custom callback when haptic feedback triggers (useful for tests).
  final VoidCallback? onHapticFeedback;

  /// Optional custom callback when audio triggers (useful for tests).
  final VoidCallback? onAudioFeedback;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      decoration: BoxDecoration(
        color: WBColors.bgElevated,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (int i = 0; i < reactions.length; i++) ...[
            _DockEmojiItem(
              emoji: reactions[i],
              size: itemSize,
              onSelect: (emoji) {
                if (enableHaptics) {
                  if (onHapticFeedback != null) {
                    onHapticFeedback!();
                  } else {
                    HapticFeedback.lightImpact();
                  }
                }
                if (enableAudio) {
                  if (onAudioFeedback != null) {
                    onAudioFeedback!();
                  } else {
                    SoundEffects.instance.playReaction();
                  }
                }
                onReact(emoji);
              },
            ),
            if (i < reactions.length - 1) SizedBox(width: spacing),
          ],
        ],
      ),
    );
  }
}

class _DockEmojiItem extends StatefulWidget {
  const _DockEmojiItem({
    required this.emoji,
    required this.size,
    required this.onSelect,
  });

  final String emoji;
  final double size;
  final ValueChanged<String> onSelect;

  @override
  State<_DockEmojiItem> createState() => _DockEmojiItemState();
}

class _DockEmojiItemState extends State<_DockEmojiItem>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;
  late final Animation<double> _liftAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 140),
      reverseDuration: const Duration(milliseconds: 260),
    );

    _scaleAnimation = Tween<double>(begin: 1.0, end: 1.36).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Curves.easeOutQuad,
        reverseCurve: Curves.easeOutBack,
      ),
    );

    _liftAnimation = Tween<double>(begin: 0.0, end: -6.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Curves.easeOutQuad,
        reverseCurve: Curves.easeOutBack,
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onTapDown(TapDownDetails _) {
    HapticFeedback.selectionClick();
    _controller.forward();
  }

  void _onTapUp(TapUpDetails _) {
    _controller.reverse();
    widget.onSelect(widget.emoji);
  }

  void _onTapCancel() {
    _controller.reverse();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: 'Reaksiya: ${widget.emoji}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: _onTapDown,
        onTapUp: _onTapUp,
        onTapCancel: _onTapCancel,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            final lift = _liftAnimation.value;
            final scale = _scaleAnimation.value;
            final held = _controller.value;
            final tone = WBTone.blue;

            return Transform.translate(
              offset: Offset(0, lift),
              child: Transform.scale(
                scale: scale,
                child: Container(
                  width: widget.size,
                  height: widget.size,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: tone.tint.withValues(alpha: held),
                    border: Border.all(color: tone.edge.withValues(alpha: held), width: 1.5),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  // Large type would push the emoji out of its tile.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      widget.emoji,
                      style: TextStyle(
                        fontSize: widget.size * 0.58,
                        height: 1.1,
                      ),
                    ),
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
