import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio/sound_effects.dart';
import '../theme.dart';
import '../utils/friend_search_helper.dart';
import 'primary_button.dart';
import 'wb_card.dart';
import 'wb_tiles.dart';

/// Shown when a friend search finds nobody: a tile that floats a little, the
/// query as it was understood, and a button that clears it in one tap.
class FriendSearchEmptyState extends StatefulWidget {
  const FriendSearchEmptyState({
    super.key,
    required this.query,
    required this.onClear,
    this.animate = true,
  });

  final String query;
  final VoidCallback onClear;
  final bool animate;

  @override
  State<FriendSearchEmptyState> createState() => _FriendSearchEmptyStateState();
}

class _FriendSearchEmptyStateState extends State<FriendSearchEmptyState>
    with SingleTickerProviderStateMixin {
  late final AnimationController _floatController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant FriendSearchEmptyState oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    final shouldAnimate = widget.animate && !reducedMotion(context);
    if (shouldAnimate && !_floatController.isAnimating) {
      _floatController.repeat(reverse: true);
    } else if (!shouldAnimate && _floatController.isAnimating) {
      _floatController.stop();
      _floatController.value = 0.0;
    }
  }

  @override
  void dispose() {
    _floatController.dispose();
    super.dispose();
  }

  void _handleClearTap() {
    HapticFeedback.selectionClick();
    SoundEffects.instance.playTap();
    widget.onClear();
  }

  @override
  Widget build(BuildContext context) {
    final formattedQuery = FriendSearchHelper.formatEmptyQueryLabel(widget.query);
    final subtitle = formattedQuery.isNotEmpty
        ? "«$formattedQuery» bo'yicha o'yinchi topilmadi. Boshqa taxallus bilan urinib ko'ring."
        : "Boshqa taxallus bilan urinib ko'ring.";

    return WBCard(
      key: const ValueKey('friend_search_empty_state'),
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedBuilder(
            animation: _floatController,
            builder: (context, child) => Transform.translate(
              offset: Offset(0, -5 * math.sin(_floatController.value * math.pi)),
              child: child,
            ),
            child: Transform.rotate(
              angle: -.07,
              child: WBIconTile(icon: Icons.person_search_rounded, tone: WBTone.blue, size: 60),
            ),
          ),
          const SizedBox(height: 14),
          Semantics(
            liveRegion: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Hech kim topilmadi',
                  textAlign: TextAlign.center,
                  style: WBText.grotesk(size: 17.5, weight: FontWeight.w700),
                ),
                const SizedBox(height: 5),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: WBText.grotesk(size: 13.5, height: 1.45, color: WBColors.textA(.68)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 15),
          WBButton.quiet(
            key: const ValueKey('friend_search_empty_clear_button'),
            onTap: _handleClearTap,
            tone: WBTone.blue,
            icon: Icons.close_rounded,
            label: 'Qidiruvni tozalash',
            width: null,
            height: 44,
            radius: 14,
            fontSize: 14,
          ),
        ],
      ),
    );
  }
}
