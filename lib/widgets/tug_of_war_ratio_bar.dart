import 'package:flutter/material.dart';

import '../theme.dart';
import '../utils/head_to_head_helper.dart';
import 'animated_counter.dart';

/// Tug-of-war ("Arqon tortish") dynamic ratio diagram comparing head-to-head
/// duel wins between the signed-in player (left) and a friend (right).
class TugOfWarRatioBar extends StatelessWidget {
  const TugOfWarRatioBar({
    super.key,
    required this.wins,
    required this.losses,
    required this.opponentLabel,
    this.myLabel = 'Siz',
  });

  final int wins;
  final int losses;
  final String opponentLabel;
  final String myLabel;

  @override
  Widget build(BuildContext context) {
    final isLight = WBTheme.isLight;
    final balance = HeadToHeadHelper.computeBalance(
      wins: wins,
      losses: losses,
      opponentLabel: opponentLabel,
    );

    final cardFill = isLight ? WBColors.bgElevated : WBColors.whiteA(.045);
    final cardBorder = isLight ? WBColors.hairlineStrong : WBColors.whiteA(.10);
    final leftColor = WBColors.green;
    final rightColor = WBColors.flameTop;
    final trackBg = isLight ? WBColors.hairline : WBColors.whiteA(.07);

    final semanticSummary = balance.isEmpty
        ? "O'zaro hisob: hali jang o'tkazilmagan"
        : "O'zaro hisob: $myLabel ${balance.wins}, $opponentLabel ${balance.losses}. ${balance.headline}";

    return Semantics(
      container: true,
      label: semanticSummary,
      child: ExcludeSemantics(
        child: Container(
          key: const ValueKey('tug_of_war_ratio_card'),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            color: cardFill,
            border: Border.all(color: cardBorder),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: _ScoreSide(
                      name: myLabel,
                      count: balance.wins,
                      percent: balance.leftPercent,
                      showPercent: !balance.isEmpty,
                      color: leftColor,
                      alignEnd: false,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Text(
                      ':',
                      style: WBText.mono(
                        size: 18,
                        weight: FontWeight.w700,
                        color: WBColors.textA(.38),
                      ),
                    ),
                  ),
                  Expanded(
                    child: _ScoreSide(
                      name: opponentLabel,
                      count: balance.losses,
                      percent: balance.rightPercent,
                      showPercent: !balance.isEmpty,
                      color: rightColor,
                      alignEnd: true,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  return TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0.5, end: balance.visualLeftRatio),
                    duration: const Duration(milliseconds: 680),
                    curve: Curves.easeOutBack,
                    builder: (context, ratio, _) {
                      final clamped = ratio.clamp(0.0, 1.0);
                      final leftWidth = width * clamped;
                      final rightWidth = width - leftWidth;
                      final knotLeft = (leftWidth - 14).clamp(0.0, (width - 28).clamp(0.0, width));

                      return SizedBox(
                        height: 28,
                        child: Stack(
                          alignment: Alignment.centerLeft,
                          children: [
                            Container(
                              height: 14,
                              width: width,
                              decoration: BoxDecoration(
                                color: trackBg,
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(99),
                                child: balance.isEmpty
                                    ? const SizedBox.shrink()
                                    : Row(
                                        children: [
                                          if (leftWidth > 0)
                                            Container(
                                              width: leftWidth,
                                              height: 14,
                                              decoration: BoxDecoration(
                                                gradient: LinearGradient(
                                                  colors: [
                                                    leftColor.withValues(alpha: .78),
                                                    leftColor,
                                                  ],
                                                ),
                                              ),
                                            ),
                                          if (rightWidth > 0)
                                            Container(
                                              width: rightWidth,
                                              height: 14,
                                              decoration: BoxDecoration(
                                                gradient: LinearGradient(
                                                  colors: [
                                                    rightColor,
                                                    WBColors.flameBottom.withValues(alpha: .85),
                                                  ],
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                              ),
                            ),
                            Positioned(
                              left: knotLeft,
                              child: Container(
                                key: const ValueKey('tug_of_war_knot'),
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color: isLight ? WBColors.bgSurface : WBColors.bgElevated,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: balance.isEmpty
                                        ? WBColors.hairlineStrong
                                        : (balance.wins >= balance.losses ? leftColor : rightColor),
                                    width: 2,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: (balance.isEmpty
                                              ? WBColors.shadow
                                              : (balance.wins >= balance.losses ? leftColor : rightColor))
                                          .withValues(alpha: isLight ? .22 : .32),
                                      blurRadius: 10,
                                    ),
                                  ],
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  'VS',
                                  style: WBText.mono(
                                    size: 8.5,
                                    weight: FontWeight.w700,
                                    color: WBColors.text,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
              const SizedBox(height: 10),
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: isLight ? WBColors.bgSurface : WBColors.whiteA(.05),
                    border: Border.all(color: WBColors.hairline),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    balance.headline,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: WBText.grotesk(
                      size: 11.5,
                      weight: FontWeight.w600,
                      color: WBColors.textA(.78),
                    ),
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

class _ScoreSide extends StatelessWidget {
  const _ScoreSide({
    required this.name,
    required this.count,
    required this.percent,
    required this.showPercent,
    required this.color,
    required this.alignEnd,
  });

  final String name;
  final int count;
  final int percent;
  final bool showPercent;
  final Color color;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    final crossAxis = alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start;
    return Column(
      crossAxisAlignment: crossAxis,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: alignEnd ? TextAlign.end : TextAlign.start,
          style: WBText.grotesk(
            size: 12.5,
            weight: FontWeight.w600,
            color: WBColors.textA(.72),
          ),
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisAlignment: alignEnd ? MainAxisAlignment.end : MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            if (alignEnd && showPercent) ...[
              Text(
                '$percent%',
                style: WBText.mono(size: 11, weight: FontWeight.w600, color: color.withValues(alpha: .85)),
              ),
              const SizedBox(width: 6),
            ],
            AnimatedCounter(
              value: count,
              duration: const Duration(milliseconds: 520),
              enableSpringSettle: false,
              style: WBText.mono(size: 24, weight: FontWeight.w700, color: color),
            ),
            if (!alignEnd && showPercent) ...[
              const SizedBox(width: 6),
              Text(
                '$percent%',
                style: WBText.mono(size: 11, weight: FontWeight.w600, color: color.withValues(alpha: .85)),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
