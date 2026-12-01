import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_exception.dart';
import '../api/models.dart';
import '../audio/sound_effects.dart';
import '../screens/board_screen.dart';
import '../theme.dart';
import '../utils/head_to_head_helper.dart';
import '../utils/match_format.dart';
import 'player_actions.dart';
import 'primary_button.dart';
import 'shimmer.dart';
import 'tug_of_war_ratio_bar.dart';

/// Frosted-glass modal bottom sheet presenting the head-to-head tug-of-war
/// scoreline, streak/chain highlights, and recent duels with one friend.
class FriendHeadToHeadSheet extends StatefulWidget {
  const FriendHeadToHeadSheet({
    super.key,
    required this.friend,
    required this.loadStats,
    this.onChallenge,
    this.onPlayerActions,
  });

  final FriendDto friend;
  final Future<HeadToHeadDto> Function() loadStats;
  final VoidCallback? onChallenge;
  final VoidCallback? onPlayerActions;

  static Future<void> show(
    BuildContext context, {
    required FriendDto friend,
    required Future<HeadToHeadDto> Function() loadStats,
    VoidCallback? onChallenge,
    VoidCallback? onPlayerActions,
  }) {
    HapticFeedback.lightImpact();
    SoundEffects.instance.playTap();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: WBColors.scrim,
      builder: (_) => FriendHeadToHeadSheet(
        friend: friend,
        loadStats: loadStats,
        onChallenge: onChallenge,
        onPlayerActions: onPlayerActions,
      ),
    );
  }

  @override
  State<FriendHeadToHeadSheet> createState() => _FriendHeadToHeadSheetState();
}

class _FriendHeadToHeadSheetState extends State<FriendHeadToHeadSheet> {
  late Future<HeadToHeadDto> _future = widget.loadStats();

  void _retry() {
    HapticFeedback.selectionClick();
    SoundEffects.instance.playTap();
    setState(() {
      _future = widget.loadStats();
    });
  }

  void _triggerChallenge() {
    final challenge = widget.onChallenge;
    if (challenge == null) return;
    HapticFeedback.lightImpact();
    SoundEffects.instance.playTap();
    Navigator.of(context).pop();
    challenge();
  }

  void _triggerPlayerActions() {
    final openActions = widget.onPlayerActions;
    if (openActions == null) return;
    HapticFeedback.selectionClick();
    Navigator.of(context).pop();
    openActions();
  }

  @override
  Widget build(BuildContext context) {
    final isLight = WBTheme.isLight;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxH = MediaQuery.sizeOf(context).height * 0.82;
    final user = widget.friend.user;

    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 420, maxHeight: maxH),
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: Container(
              key: const ValueKey('friend_head_to_head_sheet'),
              padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + bottomInset),
              decoration: BoxDecoration(
                color: isLight
                    ? WBColors.bgSurface.withValues(alpha: .96)
                    : WBColors.bgSurface.withValues(alpha: .94),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border(top: BorderSide(color: WBColors.hairlineStrong)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: WBColors.hairlineStrong,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          gradient: BoardScreen.gradientFor(user.id),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          user.initial,
                          style: WBText.grotesk(
                            size: 16,
                            weight: FontWeight.w700,
                            color: BoardScreen.textColorFor(user.id),
                          ),
                        ),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: WBText.grotesk(size: 16, weight: FontWeight.w700),
                            ),
                            Text(
                              '${user.rating} · ${widget.friend.status}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: WBText.mono(
                                size: 11,
                                color: widget.friend.online ? WBColors.green : WBColors.textA(.5),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (widget.onPlayerActions != null) ...[
                        PlayerReportButton(onTap: _triggerPlayerActions),
                        const SizedBox(width: 8),
                      ],
                      Pressable(
                        onTap: () => Navigator.of(context).pop(),
                        pressScale: .92,
                        borderRadius: BorderRadius.circular(10),
                        semanticLabel: 'Yopish',
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: WBColors.bgElevated,
                            border: Border.all(color: WBColors.hairline),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          alignment: Alignment.center,
                          child: Icon(Icons.close_rounded, size: 17, color: WBColors.textA(.7)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Flexible(
                    child: FutureBuilder<HeadToHeadDto>(
                      future: _future,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState == ConnectionState.waiting) {
                          return const _HeadToHeadSkeleton();
                        }
                        if (snapshot.hasError) {
                          final message = snapshot.error is ApiException
                              ? (snapshot.error! as ApiException).message
                              : "O'zaro statistika yuklanmadi";
                          return _HeadToHeadError(message: message, onRetry: _retry);
                        }
                        final data = snapshot.data!;
                        return _HeadToHeadContent(
                          stats: data,
                          onChallenge: widget.onChallenge != null ? _triggerChallenge : null,
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HeadToHeadContent extends StatelessWidget {
  const _HeadToHeadContent({required this.stats, this.onChallenge});

  final HeadToHeadDto stats;
  final VoidCallback? onChallenge;

  @override
  Widget build(BuildContext context) {
    final isLight = WBTheme.isLight;
    final streakText = HeadToHeadHelper.streakLabel(stats);

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TugOfWarRatioBar(
            wins: stats.wins,
            losses: stats.losses,
            opponentLabel: stats.opponent.label,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _StatPill(
                  label: 'JAMI',
                  value: '${stats.totalMatches} jang',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _StatPill(
                  label: 'ENG UZUN',
                  value: '${stats.bestChain} zanjir',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _StatPill(
                  label: 'SERIYA',
                  value: stats.myStreak > 0
                      ? '+${stats.myStreak}'
                      : stats.opponentStreak > 0
                          ? '-${stats.opponentStreak}'
                          : '0',
                  accentColor: stats.myStreak > 0
                      ? WBColors.green
                      : stats.opponentStreak > 0
                          ? WBColors.flameTop
                          : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            streakText,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: WBText.grotesk(size: 11.5, color: WBColors.textA(.55)),
          ),
          const SizedBox(height: 14),
          if (stats.totalMatches == 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
              decoration: BoxDecoration(
                color: isLight ? WBColors.bgElevated : WBColors.whiteA(.04),
                border: Border.all(color: WBColors.hairline),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.sports_esports_outlined, size: 28, color: WBColors.accent),
                  const SizedBox(height: 8),
                  Text(
                    "Birinchi o'zaro duelga tayyormisiz?",
                    textAlign: TextAlign.center,
                    style: WBText.grotesk(size: 14, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    "Ushbu do'stingiz bilan hali jang qilmagansiz. Birinchi o'yin shu yerda tarix boshlaydi.",
                    textAlign: TextAlign.center,
                    style: WBText.grotesk(size: 12, height: 1.45, color: WBColors.textA(.55)),
                  ),
                  if (onChallenge != null) ...[
                    const SizedBox(height: 12),
                    _ChallengePill(label: 'Birinchi jangni boshlash', onTap: onChallenge!),
                  ],
                ],
              ),
            )
          else ...[
            Row(
              children: [
                Text(
                  "OXIRGI O'ZARO JANGLAR",
                  style: WBText.mono(
                    size: 10,
                    weight: FontWeight.w600,
                    color: WBColors.textA(.45),
                    letterSpacing: .12,
                  ),
                ),
                const Spacer(),
                if (onChallenge != null)
                  Pressable(
                    onTap: onChallenge,
                    pressScale: .95,
                    borderRadius: BorderRadius.circular(9),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      child: Text(
                        'Revansh →',
                        style: WBText.grotesk(
                          size: 12,
                          weight: FontWeight.w700,
                          color: WBColors.accent,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            for (final match in stats.recentMatches) ...[
              _RecentDuelRow(match: match),
              const SizedBox(height: 8),
            ],
          ],
        ],
      ),
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({required this.label, required this.value, this.accentColor});

  final String label;
  final String value;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final isLight = WBTheme.isLight;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: isLight ? WBColors.bgElevated : WBColors.whiteA(.04),
        border: Border.all(color: WBColors.hairline),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: WBText.mono(size: 9, weight: FontWeight.w600, color: WBColors.textA(.42), letterSpacing: .08),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: WBText.mono(
              size: 12.5,
              weight: FontWeight.w700,
              color: accentColor ?? WBColors.text,
            ),
          ),
        ],
      ),
    );
  }
}

class _RecentDuelRow extends StatelessWidget {
  const _RecentDuelRow({required this.match});

  final MatchSummaryDto match;

  @override
  Widget build(BuildContext context) {
    final isLight = WBTheme.isLight;
    final accent = match.won ? WBColors.green : WBColors.redSoft;
    final deltaText = '${match.delta >= 0 ? '+' : ''}${match.delta}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isLight ? WBColors.bgElevated : WBColors.whiteA(.04),
        border: Border.all(color: WBColors.hairline),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 28,
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${match.won ? "G'alaba" : "Mag'lubiyat"} · ${MatchFormat.endReason(match.endReason)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WBText.grotesk(size: 13, weight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  '${match.chainLength} zanjir · ${MatchFormat.dateLabel(match.finishedAt)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WBText.mono(size: 10.5, color: WBColors.textA(.48)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (match.rated)
            Text(
              deltaText,
              style: WBText.mono(size: 14, weight: FontWeight.w700, color: accent),
            ),
        ],
      ),
    );
  }
}

class _ChallengePill extends StatelessWidget {
  const _ChallengePill({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      pressScale: .96,
      borderRadius: BorderRadius.circular(13),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          gradient: wbAccentGradient,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: WBText.grotesk(size: 13, weight: FontWeight.w700, color: WBColors.accentInk),
        ),
      ),
    );
  }
}

class _HeadToHeadError extends StatelessWidget {
  const _HeadToHeadError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      decoration: BoxDecoration(
        color: WBColors.bannerFill,
        border: Border.all(color: WBColors.redA(.28)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.wifi_off_rounded, size: 26, color: WBColors.redSoft),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: WBText.grotesk(size: 13, color: WBColors.redSoft),
          ),
          const SizedBox(height: 12),
          Pressable(
            onTap: onRetry,
            pressScale: .95,
            borderRadius: BorderRadius.circular(11),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: WBColors.whiteA(.08),
                border: Border.all(color: WBColors.hairlineStrong),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Text(
                'Qayta urinish',
                style: WBText.grotesk(size: 12.5, weight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeadToHeadSkeleton extends StatelessWidget {
  const _HeadToHeadSkeleton();

  @override
  Widget build(BuildContext context) {
    return ShimmerScope(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShimmerBox(height: 126, borderRadius: BorderRadius.circular(18)),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: ShimmerBox(height: 52, borderRadius: BorderRadius.circular(13))),
              const SizedBox(width: 8),
              Expanded(child: ShimmerBox(height: 52, borderRadius: BorderRadius.circular(13))),
              const SizedBox(width: 8),
              Expanded(child: ShimmerBox(height: 52, borderRadius: BorderRadius.circular(13))),
            ],
          ),
          const SizedBox(height: 14),
          ShimmerBox(height: 54, borderRadius: BorderRadius.circular(14)),
          const SizedBox(height: 8),
          ShimmerBox(height: 54, borderRadius: BorderRadius.circular(14)),
        ],
      ),
    );
  }
}
