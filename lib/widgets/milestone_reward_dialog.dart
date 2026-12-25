import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio/sound_effects.dart';
import '../theme.dart';
import 'animated_flame.dart';
import 'confetti_cannon.dart';
import 'primary_button.dart';
import 'wb_card.dart';
import 'wb_tiles.dart';

/// Flat rays turning slowly behind the milestone's medal.
class SunburstGlow extends StatefulWidget {
  const SunburstGlow({
    super.key,
    this.size = 280,
    this.rayCount = 14,
    this.color,
    this.animate = true,
  });

  final double size;
  final int rayCount;
  final Color? color;
  final bool animate;

  @override
  State<SunburstGlow> createState() => _SunburstGlowState();
}

class _SunburstGlowState extends State<SunburstGlow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
    );
    if (widget.animate) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rayColor = widget.color ?? WBTone.yellow.fill;

    if (!widget.animate) {
      return SizedBox(
        width: widget.size,
        height: widget.size,
        child: CustomPaint(
          painter: _SunburstPainter(
            rotation: 0.0,
            rayCount: widget.rayCount,
            color: rayColor,
          ),
        ),
      );
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return SizedBox(
          width: widget.size,
          height: widget.size,
          child: CustomPaint(
            painter: _SunburstPainter(
              rotation: _controller.value * 2 * math.pi,
              rayCount: widget.rayCount,
              color: rayColor,
            ),
          ),
        );
      },
    );
  }
}

class _SunburstPainter extends CustomPainter {
  const _SunburstPainter({
    required this.rotation,
    required this.rayCount,
    required this.color,
  });

  final double rotation;
  final int rayCount;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    final angleStep = (2 * math.pi) / rayCount;
    // Half of every step is ray, the other half the gap to the next one.
    final halfRay = angleStep * 0.25;
    final rayPaint = Paint()..color = color;

    for (var i = 0; i < rayCount; i++) {
      final baseAngle = rotation + (i * angleStep);
      final path = Path()
        ..moveTo(center.dx, center.dy)
        ..lineTo(
          center.dx + radius * math.cos(baseAngle - halfRay),
          center.dy + radius * math.sin(baseAngle - halfRay),
        )
        ..arcTo(
          Rect.fromCircle(center: center, radius: radius),
          baseAngle - halfRay,
          halfRay * 2,
          false,
        )
        ..close();

      canvas.drawPath(path, rayPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _SunburstPainter oldDelegate) {
    return oldDelegate.rotation != rotation ||
        oldDelegate.rayCount != rayCount ||
        oldDelegate.color != color;
  }
}

/// A festive celebration modal dialog presented when the player reaches
/// or claims a milestone (such as a 7-day streak or weekly achievement).
class MilestoneRewardDialog extends StatefulWidget {
  const MilestoneRewardDialog({
    super.key,
    this.milestoneDays = 7,
    this.title,
    this.subtitle,
    this.onClaim,
    this.onClose,
    this.animate = true,
  });

  /// The milestone tier achieved in days (defaults to 7).
  final int milestoneDays;

  /// Custom celebration header title.
  final String? title;

  /// Custom motivational subtitle.
  final String? subtitle;

  /// Callback fired when reward is claimed.
  final VoidCallback? onClaim;

  /// Callback fired when dialog is closed.
  final VoidCallback? onClose;

  /// Whether to run continuous entrance and sunburst animations.
  final bool animate;

  /// Opens the dialog with its fanfare; it springs in over the screen.
  static Future<void> show(
    BuildContext context, {
    int milestoneDays = 7,
    String? title,
    String? subtitle,
    VoidCallback? onClaim,
    bool animate = true,
  }) {
    HapticFeedback.heavyImpact();
    SoundEffects.instance.playVictory();

    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Yopish',
      barrierColor: WBColors.scrim,
      transitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (ctx, anim1, anim2) {
        return MilestoneRewardDialog(
          milestoneDays: milestoneDays,
          title: title,
          subtitle: subtitle,
          onClaim: onClaim,
          onClose: () => Navigator.of(ctx).pop(),
          animate: animate,
        );
      },
      transitionBuilder: (ctx, anim1, anim2, child) {
        final curve = CurvedAnimation(parent: anim1, curve: Curves.easeOutBack);
        return ScaleTransition(
          scale: curve,
          child: FadeTransition(opacity: anim1, child: child),
        );
      },
    );
  }

  @override
  State<MilestoneRewardDialog> createState() => _MilestoneRewardDialogState();
}

class _MilestoneRewardDialogState extends State<MilestoneRewardDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _bounceController;
  late final Animation<double> _bounceAnimation;
  final GlobalKey<ConfettiCannonState> _confettiKey = GlobalKey<ConfettiCannonState>();
  Timer? _closeTimer;
  bool _claimed = false;

  @override
  void initState() {
    super.initState();
    _bounceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );

    _bounceAnimation = Tween<double>(begin: 0.0, end: -8.0).animate(
      CurvedAnimation(
        parent: _bounceController,
        curve: Curves.easeInOutSine,
      ),
    );

  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.animate && !reducedMotion(context)) {
      if (!_bounceController.isAnimating) _bounceController.repeat(reverse: true);
    } else {
      _bounceController.stop();
    }
  }

  @override
  void dispose() {
    _closeTimer?.cancel();
    _bounceController.dispose();
    super.dispose();
  }

  void _handleClaim() {
    if (_claimed) return;
    HapticFeedback.heavyImpact();
    SoundEffects.instance.playWordSuccess();
    _confettiKey.currentState?.blast();
    setState(() => _claimed = true);
    widget.onClaim?.call();

    // Auto close after brief acknowledgment delay
    _closeTimer?.cancel();
    _closeTimer = Timer(const Duration(milliseconds: 400), () {
      if (mounted) {
        if (widget.onClose != null) {
          widget.onClose!();
        } else {
          Navigator.of(context).pop();
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final titleText = widget.title ?? '${widget.milestoneDays} KUNLIK CHEMPION!';
    final subtitleText = widget.subtitle ??
        'Ajoyib mahorat! ${widget.milestoneDays} kun ketma-ket g‘alaba qozonib, haftalik marrani zabt etdingiz!';

    return Stack(
      children: [
        Positioned.fill(
          child: ConfettiCannon(
            key: _confettiKey,
            blastOnStart: true,
            animate: widget.animate,
            particleCount: 60,
          ),
        ),
        Center(
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: 340,
              margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
              decoration: BoxDecoration(
                color: WBColors.bgPanel,
                borderRadius: BorderRadius.circular(28),
              ),
              // On top of the content, so the yellow head is outlined too.
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: WBTone.yellow.fill, width: 3),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildHead(),
                  Flexible(
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(18, 18, 18, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(titleText, textAlign: TextAlign.center, style: WBText.title(size: 24)),
                          const SizedBox(height: 7),
                          Text(
                            subtitleText,
                            textAlign: TextAlign.center,
                            style: WBText.grotesk(size: 14.5, color: WBColors.textA(.76), height: 1.4),
                          ),
                          const SizedBox(height: 16),
                          _buildReward(
                            icon: Icons.star_rounded,
                            tone: WBTone.yellow,
                            label: '+50 Reyting Balli',
                            subtitle: 'Umumiy reytingingizga qo‘shiladi',
                          ),
                          const SizedBox(height: 8),
                          _buildReward(
                            icon: Icons.local_fire_department_rounded,
                            tone: WBTone.orange,
                            label: 'Olovli Profil Ramkasi',
                            subtitle: '7 kun davomida faol unvon',
                          ),
                          const SizedBox(height: 8),
                          _buildReward(
                            icon: Icons.ac_unit_rounded,
                            tone: WBTone.blue,
                            label: '1x Streak Himoyasi',
                            subtitle: 'Kutilmagan o‘tkazib yuborishdan himoya',
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(padding: const EdgeInsets.fromLTRB(18, 16, 18, 20), child: _buildClaimButton()),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// The medal in front of its rays, across the top of the card.
  Widget _buildHead() {
    final tone = WBTone.yellow;
    return Container(
      height: 148,
      width: double.infinity,
      color: tone.fill,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            left: -60,
            right: -60,
            top: -160,
            bottom: -160,
            child: FittedBox(
              fit: BoxFit.cover,
              child: SunburstGlow(
                size: 460,
                animate: widget.animate && !reducedMotion(context),
                color: Colors.white.withValues(alpha: .34),
              ),
            ),
          ),
          AnimatedBuilder(
            animation: _bounceAnimation,
            builder: (context, child) =>
                Transform.translate(offset: Offset(0, _bounceAnimation.value + 4), child: child),
            child: SizedBox(
              width: 112,
              height: 104,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Transform.rotate(
                    angle: -.07,
                    child: WBIconTile(icon: Icons.workspace_premium_rounded, tone: WBTone.orange, size: 92),
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                      alignment: Alignment.center,
                      child: LiveStreakFlame(
                        size: 21,
                        tier: StreakFlameTier.blazing,
                        animate: widget.animate,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReward({
    required IconData icon,
    required WBTone tone,
    required String label,
    required String subtitle,
  }) {
    return WBCard(
      tone: tone,
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: Row(
        children: [
          WBIconTile(icon: icon, tone: tone, size: 38),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: WBText.grotesk(size: 15, weight: FontWeight.w700, height: 1.25)),
                Text(
                  subtitle,
                  style: WBText.grotesk(size: 12.5, height: 1.3, color: WBColors.textA(.72)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildClaimButton() {
    const height = 56.0;
    if (!_claimed) {
      return WBButton(onTap: _handleClaim, tone: WBTone.green, label: 'QABUL QILISH', height: height);
    }
    // Lies flat in the button's place until the dialog closes itself.
    final tone = WBTone.green;
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: tone.tint,
        border: Border.all(color: tone.edge, width: 2),
        borderRadius: BorderRadius.circular(16),
      ),
      alignment: Alignment.center,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          'MUKOFOT QABUL QILINDI!',
          style: WBText.grotesk(size: 16, weight: FontWeight.w700, color: tone.text),
        ),
      ),
    );
  }
}
