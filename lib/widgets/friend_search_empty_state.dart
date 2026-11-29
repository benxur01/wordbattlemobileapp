import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio/sound_effects.dart';
import '../theme.dart';
import '../utils/friend_search_helper.dart';
import 'primary_button.dart';

/// Lively frosted-glass empty state shown when a friend search yields no hits,
/// featuring a gently floating search badge, formatted query feedback, and a
/// one-tap clear button with tactile feedback.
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
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final shouldAnimate = widget.animate && !reduceMotion;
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
    final isLight = WBTheme.isLight;
    final formattedQuery = FriendSearchHelper.formatEmptyQueryLabel(widget.query);
    final subtitle = formattedQuery.isNotEmpty
        ? "«$formattedQuery» bo'yicha o'yinchi topilmadi. Boshqa taxallus bilan urinib ko'ring."
        : "Boshqa taxallus bilan urinib ko'ring.";

    final cardFill = isLight ? WBColors.bgSurface : WBColors.whiteA(.045);
    final cardBorder = isLight ? WBColors.hairlineStrong : WBColors.whiteA(.10);
    final badgeFill = isLight
        ? WBColors.accent.withValues(alpha: .10)
        : WBColors.accentA(.14);
    final badgeBorder = isLight
        ? WBColors.accent.withValues(alpha: .28)
        : WBColors.accentA(.32);

    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          key: const ValueKey('friend_search_empty_state'),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
          decoration: BoxDecoration(
            color: cardFill,
            border: Border.all(color: cardBorder),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedBuilder(
                animation: _floatController,
                builder: (context, child) {
                  final wave = math.sin(_floatController.value * math.pi);
                  final dy = -3.5 * wave;
                  final ringAlpha = .08 + (.12 * wave);
                  return Transform.translate(
                    offset: Offset(0, dy),
                    child: Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: badgeFill,
                        border: Border.all(color: badgeBorder),
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: WBColors.accent.withValues(alpha: ringAlpha),
                            blurRadius: 14,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                      alignment: Alignment.center,
                      child: child,
                    ),
                  );
                },
                child: Icon(
                  Icons.person_search_rounded,
                  size: 24,
                  color: WBColors.accent,
                ),
              ),
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Hech kim topilmadi',
                      textAlign: TextAlign.center,
                      style: WBText.grotesk(
                        size: 15,
                        weight: FontWeight.w700,
                        color: WBColors.text,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      subtitle,
                      textAlign: TextAlign.center,
                      style: WBText.grotesk(
                        size: 12.5,
                        height: 1.45,
                        color: WBColors.textA(.58),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Pressable(
                key: const ValueKey('friend_search_empty_clear_button'),
                onTap: _handleClearTap,
                pressScale: .95,
                hoverColor: WBColors.accentA(.18),
                borderRadius: BorderRadius.circular(12),
                semanticLabel: 'Qidiruvni tozalash',
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: WBColors.accentA(isLight ? .10 : .15),
                    border: Border.all(
                      color: WBColors.accentA(isLight ? .28 : .35),
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.close_rounded, size: 15, color: WBColors.accent),
                      const SizedBox(width: 6),
                      Text(
                        'Qidiruvni tozalash',
                        style: WBText.grotesk(
                          size: 12.5,
                          weight: FontWeight.w600,
                          color: WBColors.accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
