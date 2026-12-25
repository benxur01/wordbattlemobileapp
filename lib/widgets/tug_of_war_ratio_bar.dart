import 'package:flutter/material.dart';

import '../theme.dart';
import '../utils/head_to_head_helper.dart';
import 'animated_counter.dart';
import 'primary_button.dart';
import 'wb_card.dart';

/// Tug-of-war ("Arqon tortish"): a rope that has been pulled as far to one side
/// as that player is ahead. The signed-in player has the left end, in blue, the
/// friend the right one, in the opponent's rose.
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
    final balance = HeadToHeadHelper.computeBalance(
      wins: wins,
      losses: losses,
      opponentLabel: opponentLabel,
    );

    final mine = WBTone.blue;
    final theirs = WBTone.rose;

    final semanticSummary = balance.isEmpty
        ? "O'zaro hisob: hali jang o'tkazilmagan"
        : "O'zaro hisob: $myLabel ${balance.wins}, $opponentLabel ${balance.losses}. ${balance.headline}";

    return Semantics(
      container: true,
      label: semanticSummary,
      child: ExcludeSemantics(
        child: WBCard(
          key: const ValueKey('tug_of_war_ratio_card'),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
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
                      color: mine.text,
                      alignEnd: false,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                    child: Text(
                      ':',
                      style: WBText.grotesk(size: 22, weight: FontWeight.w700, color: WBColors.textA(.5)),
                    ),
                  ),
                  Expanded(
                    child: _ScoreSide(
                      name: opponentLabel,
                      count: balance.losses,
                      percent: balance.rightPercent,
                      showPercent: !balance.isEmpty,
                      color: theirs.text,
                      alignEnd: true,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  return TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0.5, end: balance.visualLeftRatio),
                    duration: reducedMotion(context) ? Duration.zero : const Duration(milliseconds: 680),
                    curve: Curves.easeOutBack,
                    builder: (context, ratio, _) {
                      final clamped = ratio.clamp(0.0, 1.0);
                      final leftWidth = width * clamped;
                      final rightWidth = width - leftWidth;
                      final knotLeft =
                          (leftWidth - _knot / 2).clamp(0.0, (width - _knot).clamp(0.0, width));
                      // Whoever is ahead holds the knot.
                      final knotTone = balance.isEmpty
                          ? null
                          : (balance.wins >= balance.losses ? mine : theirs);

                      return SizedBox(
                        height: _knot,
                        child: Stack(
                          alignment: Alignment.centerLeft,
                          children: [
                            Container(
                              height: _rope,
                              width: width,
                              decoration: BoxDecoration(
                                color: WBColors.border,
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(99),
                                child: balance.isEmpty
                                    ? const SizedBox.shrink()
                                    : Row(
                                        children: [
                                          if (leftWidth > 0)
                                            Container(width: leftWidth, height: _rope, color: mine.fill),
                                          if (rightWidth > 0)
                                            Container(width: rightWidth, height: _rope, color: theirs.fill),
                                        ],
                                      ),
                              ),
                            ),
                            Positioned(
                              left: knotLeft,
                              child: Container(
                                key: const ValueKey('tug_of_war_knot'),
                                width: _knot,
                                height: _knot,
                                decoration: BoxDecoration(
                                  color: WBColors.bgSurface,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: knotTone?.fill ?? WBColors.borderStrong,
                                    width: 3,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  'VS',
                                  style: WBText.grotesk(size: 11, weight: FontWeight.w700, height: 1),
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
              const SizedBox(height: 11),
              Center(child: WBPill(label: balance.headline, size: 12.5)),
            ],
          ),
        ),
      ),
    );
  }

  static const _knot = 34.0;
  static const _rope = 18.0;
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
            size: 14,
            weight: FontWeight.w600,
            color: WBColors.textA(.76),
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
                style: WBText.grotesk(size: 13, weight: FontWeight.w600, color: color),
              ),
              const SizedBox(width: 6),
            ],
            AnimatedCounter(
              value: count,
              duration: const Duration(milliseconds: 520),
              enableSpringSettle: false,
              style: WBText.grotesk(size: 32, weight: FontWeight.w700, color: color, height: 1.1),
            ),
            if (!alignEnd && showPercent) ...[
              const SizedBox(width: 6),
              Text(
                '$percent%',
                style: WBText.grotesk(size: 13, weight: FontWeight.w600, color: color),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
