import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio/sound_effects.dart';
import '../theme.dart';
import 'animated_flame.dart';
import 'milestone_reward_dialog.dart';
import 'primary_button.dart';
import 'wb_card.dart';
import 'wb_controls.dart';
import 'wb_sheet.dart';
import 'wb_tiles.dart';

export 'milestone_reward_dialog.dart';

/// The streak in full: the flame and the number, how far into the week it has
/// got, the chest at the end of it, and whether a missed day is covered.
class StreakMilestoneTracker extends StatefulWidget {
  const StreakMilestoneTracker({
    super.key,
    required this.streakDays,
    this.hasFreeze = false,
    this.onClaim,
    this.onClose,
  });

  /// Total consecutive days the user has maintained their streak.
  final int streakDays;

  /// Whether the user has an active streak freeze shield.
  final bool hasFreeze;

  /// Callback when the 7-day milestone reward is claimed.
  final VoidCallback? onClaim;

  /// Callback when the sheet is closed.
  final VoidCallback? onClose;

  /// Opens the tracker as a bottom sheet.
  static Future<void> show(
    BuildContext context, {
    required int streakDays,
    bool hasFreeze = false,
    VoidCallback? onClaim,
  }) {
    HapticFeedback.lightImpact();
    SoundEffects.instance.playTap();

    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: WBColors.scrim,
      builder: (ctx) => StreakMilestoneTracker(
        streakDays: streakDays,
        hasFreeze: hasFreeze,
        onClaim: onClaim,
        onClose: () => Navigator.of(ctx).pop(),
      ),
    );
  }

  @override
  State<StreakMilestoneTracker> createState() => _StreakMilestoneTrackerState();
}

class _StreakMilestoneTrackerState extends State<StreakMilestoneTracker>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  late final Animation<double> _pulseScale;
  bool _claimed = false;

  static const List<String> _dayNames = [
    'Dush',
    'Sesh',
    'Chor',
    'Pay',
    'Jum',
    'Shan',
    'Yak',
  ];

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );

    _pulseScale = Tween<double>(begin: 0.96, end: 1.04).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOutSine),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reducedMotion(context)) {
      _pulseController.stop();
    } else if (!_pulseController.isAnimating) {
      _pulseController.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  /// Calculates completed days in current 7-day cycle (0..7).
  int get _cycleCompleted {
    if (widget.streakDays <= 0) return 0;
    final mod = widget.streakDays % 7;
    return mod == 0 ? 7 : mod;
  }

  bool get _isMilestoneReady => _cycleCompleted == 7 && !_claimed;

  StreakFlameTier get _tier => StreakFlameTier.fromDays(widget.streakDays);

  String get _motivationalQuote {
    if (widget.streakDays == 0) {
      return "Bugun 1 ta o'yinda g'alaba qozoning va birinchi seriyangizni yoqing!";
    } else if (widget.streakDays < 3) {
      return "Ajoyib boshlanish! Olovni o'chirmaslik uchun har kuni o'ynang!";
    } else if (widget.streakDays < 7) {
      return "Olov alangalamoqda! 7 kunlik marraga oz qoldi!";
    } else {
      return "Afsonaviy olov! Siz haqiqiy so'z jangchisiz!";
    }
  }

  void _handleClaim() {
    if (!_isMilestoneReady) return;
    HapticFeedback.heavyImpact();
    SoundEffects.instance.playWordSuccess();
    setState(() {
      _claimed = true;
    });
    widget.onClaim?.call();

    MilestoneRewardDialog.show(
      context,
      milestoneDays: widget.streakDays == 0 ? 7 : widget.streakDays,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 420, maxHeight: MediaQuery.sizeOf(context).height * 0.88),
        child: WBSheet(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHero(),
                  const SizedBox(height: 12),
                  _buildWeek(),
                  const SizedBox(height: 12),
                  _buildChest(),
                  const SizedBox(height: 12),
                  _buildFreeze(),
                  const SizedBox(height: 16),
                  WBButton.quiet(
                    onTap: () {
                      HapticFeedback.lightImpact();
                      SoundEffects.instance.playTap();
                      widget.onClose != null ? widget.onClose!() : Navigator.of(context).pop();
                    },
                    label: 'TUSHUNARLI',
                    height: 54,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHero() {
    final tone = WBTone.orange;
    return WBCard(
      tone: tone,
      solid: true,
      radius: 24,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      child: Column(
        children: [
          Row(
            children: [
              // An orange flame needs a plate of its own on an orange card.
              Transform.rotate(
                angle: -.07,
                child: Container(
                  width: 104,
                  height: 104,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(30),
                    border: Border(bottom: BorderSide(color: tone.lip, width: 6)),
                  ),
                  alignment: Alignment.center,
                  child: ScaleTransition(
                    scale: _pulseScale,
                    child: LiveStreakFlame(size: 56, tier: _tier),
                  ),
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          _tier == StreakFlameTier.blazing
                              ? 'ALANGALI SERIYA'
                              : (_tier == StreakFlameTier.vibrant ? 'QIZG‘IN SERIYA' : 'YANGI SERIYA'),
                          style: WBText.caps(color: tone.onWhite),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${widget.streakDays}',
                        style: WBText.title(size: 56, color: tone.ink).copyWith(height: 1.05),
                      ),
                    ),
                    Text('KUNLIK SERIYA', style: WBText.caps(size: 14, color: tone.ink)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            _motivationalQuote,
            textAlign: TextAlign.center,
            style: WBText.grotesk(size: 15, weight: FontWeight.w600, color: tone.ink, height: 1.35),
          ),
        ],
      ),
    );
  }

  Widget _buildWeek() {
    final completed = _cycleCompleted;
    const node = 38.0;

    return WBCard(
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 13),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: [
                Expanded(child: Text('7 KUNLIK MARRA', style: WBText.caps(color: WBColors.textA(.7)))),
                const SizedBox(width: 8),
                Text(
                  '$completed / 7 kun',
                  style: WBText.grotesk(size: 14.5, weight: FontWeight.w700, color: WBTone.orange.text),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Stack(
            children: [
              // The road the days stand on, from the middle of the first to the
              // middle of the last.
              Positioned.fill(
                bottom: null,
                child: SizedBox(
                  height: node,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final step = constraints.maxWidth / 7;
                      Widget road(int days, Color color) => Positioned(
                            left: step / 2,
                            top: node / 2 - 4,
                            width: step * (days - 1),
                            height: 8,
                            child: ColoredBox(color: color),
                          );
                      return Stack(
                        children: [
                          road(7, WBColors.border),
                          if (completed > 1) road(completed, WBTone.orange.fill),
                        ],
                      );
                    },
                  ),
                ),
              ),
              Row(
                children: [
                  for (final (i, name) in _dayNames.indexed)
                    Expanded(child: _buildDay(day: i + 1, name: name, completed: completed, size: node)),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDay({required int day, required String name, required int completed, required double size}) {
    final done = day <= completed;
    final today = day == (widget.streakDays == 0 ? 1 : completed);
    final milestone = day == 7;

    final Widget node;
    if (done) {
      final tone = milestone ? WBTone.yellow : WBTone.orange;
      node = WBIconTile(
        icon: milestone ? Icons.workspace_premium_rounded : Icons.check_rounded,
        tone: tone,
        size: size,
        radius: size / 2,
      );
    } else {
      node = Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: today ? WBTone.orange.tint : WBColors.bgElevated,
          border: Border.all(color: today ? WBTone.orange.edge : WBColors.border, width: 2),
        ),
        alignment: Alignment.center,
        child: today
            ? const LiveStreakFlame(size: 17, tier: StreakFlameTier.gentle)
            : milestone
                ? Icon(Icons.lock_rounded, size: 18, color: WBColors.textA(.6))
                : Text(
                    '$day',
                    style: WBText.grotesk(size: 14.5, weight: FontWeight.w700, color: WBColors.textA(.6)),
                  ),
      );
    }

    return Column(
      children: [
        node,
        const SizedBox(height: 6),
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.clip,
          softWrap: false,
          style: WBText.grotesk(
            size: 12.5,
            weight: done || today ? FontWeight.w700 : FontWeight.w500,
            color: done || today ? WBColors.text : WBColors.textA(.62),
          ),
        ),
      ],
    );
  }

  Widget _buildChest() {
    final completed = _cycleCompleted;
    final tone = WBTone.yellow;

    return WBCard(
      tone: tone,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              WBIconTile(icon: Icons.military_tech_rounded, tone: tone, size: 52),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '7 Kunlik Chempion Sandig‘i',
                      style: WBText.grotesk(size: 17, weight: FontWeight.w700, height: 1.25),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '+50 Reyting • Olovli Profil • Himoya',
                      style: WBText.grotesk(size: 13.5, color: WBColors.textA(.76)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          WBProgressBar(value: completed / 7, tone: tone, track: tone.edge.withValues(alpha: .5)),
          const SizedBox(height: 14),
          if (_isMilestoneReady)
            WBButton(onTap: _handleClaim, tone: WBTone.green, label: 'MUKOFOTNI OLISH')
          else
            Text(
              _claimed ? 'Mukofot qabul qilindi' : 'Yana ${7 - completed} kunlik seriya kerak',
              textAlign: TextAlign.center,
              style: WBText.grotesk(
                size: 15,
                weight: FontWeight.w700,
                color: _claimed ? WBTone.green.text : tone.text,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFreeze() {
    final tone = widget.hasFreeze ? WBTone.blue : null;
    return WBCard(
      tone: tone,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          WBIconTile(icon: Icons.ac_unit_rounded, tone: tone ?? WBTone.silver, size: 44),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Streak Muzlatgich (Himoya)',
                  style: WBText.grotesk(size: 15.5, weight: FontWeight.w700, height: 1.25),
                ),
                const SizedBox(height: 2),
                Text(
                  widget.hasFreeze
                      ? 'Faol: seriyangiz 1 kun o‘tkazib yuborilsa ham saqlanadi.'
                      : 'O‘tkazib yuborilgan kunlarda seriyani saqlab qoladi.',
                  style: WBText.grotesk(size: 13, height: 1.35, color: WBColors.textA(.72)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          WBPill(label: widget.hasFreeze ? 'FAOL' : 'YO‘Q', tone: tone, solid: widget.hasFreeze),
        ],
      ),
    );
  }
}
