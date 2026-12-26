import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_exception.dart';
import '../api/models.dart';
import '../audio/sound_effects.dart';
import '../theme.dart';
import '../utils/head_to_head_helper.dart';
import '../utils/match_format.dart';
import 'player_actions.dart';
import 'primary_button.dart';
import 'shimmer.dart';
import 'tug_of_war_ratio_bar.dart';
import 'wb_card.dart';
import 'wb_header.dart';
import 'wb_sheet.dart';
import 'wb_tiles.dart';

/// Everything that has happened between the player and one friend: the score as
/// a tug-of-war, the streak and the longest chain, and the latest duels.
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
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxH = MediaQuery.sizeOf(context).height * 0.82;
    final user = widget.friend.user;

    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 420, maxHeight: maxH),
        child: WBSheet(
          key: const ValueKey('friend_head_to_head_sheet'),
          padding: EdgeInsets.fromLTRB(18, 10, 18, 18 + bottomInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  WBAvatar.of(user, size: 46),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: WBText.grotesk(size: 18, weight: FontWeight.w700),
                        ),
                        // Smaller rather than cut short, as on the friends
                        // screen this opens from.
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '${user.rating} · ${widget.friend.status}',
                            maxLines: 1,
                            style: WBText.grotesk(
                              size: 13,
                              weight: FontWeight.w500,
                              color: widget.friend.online ? WBColors.green : WBColors.textA(.62),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (widget.onPlayerActions != null) ...[
                    PlayerReportButton(onTap: _triggerPlayerActions),
                    const SizedBox(width: 8),
                  ],
                  WBSquareButton(
                    icon: Icons.close_rounded,
                    onTap: () => Navigator.of(context).pop(),
                    semanticLabel: 'Yopish',
                    size: 38,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Flexible(
                child: FutureBuilder<HeadToHeadDto>(
                  future: _future,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return _HeadToHeadSkeleton();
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
    );
  }
}

class _HeadToHeadContent extends StatelessWidget {
  const _HeadToHeadContent({required this.stats, this.onChallenge});

  final HeadToHeadDto stats;
  final VoidCallback? onChallenge;

  @override
  Widget build(BuildContext context) {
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
                child: _StatTile(
                  label: 'JAMI',
                  value: '${stats.totalMatches} jang',
                  tone: WBTone.blue,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: _StatTile(
                  label: 'ENG UZUN',
                  value: '${stats.bestChain} zanjir',
                  tone: WBTone.purple,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: _StatTile(
                  label: 'SERIYA',
                  value: stats.myStreak > 0
                      ? '+${stats.myStreak}'
                      : stats.opponentStreak > 0
                          ? '-${stats.opponentStreak}'
                          : '0',
                  tone: stats.myStreak > 0
                      ? WBTone.green
                      : stats.opponentStreak > 0
                          ? WBTone.rose
                          : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Text(
            streakText,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: WBText.grotesk(size: 13, weight: FontWeight.w500, color: WBColors.textA(.68)),
          ),
          const SizedBox(height: 16),
          if (stats.totalMatches == 0)
            WBCard(
              tone: WBTone.green,
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  WBIconTile(icon: Icons.sports_esports_rounded, tone: WBTone.green, size: 52),
                  const SizedBox(height: 12),
                  Text(
                    "Birinchi o'zaro duelga tayyormisiz?",
                    textAlign: TextAlign.center,
                    style: WBText.grotesk(size: 16.5, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    "Ushbu do'stingiz bilan hali jang qilmagansiz. Birinchi o'yin shu yerda tarix boshlaydi.",
                    textAlign: TextAlign.center,
                    style: WBText.grotesk(size: 13.5, height: 1.45, color: WBColors.textA(.7)),
                  ),
                  if (onChallenge != null) ...[
                    const SizedBox(height: 14),
                    WBButton(
                      onTap: onChallenge,
                      tone: WBTone.green,
                      label: 'Birinchi jangni boshlash',
                      height: 50,
                      fontSize: 15.5,
                    ),
                  ],
                ],
              ),
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    "OXIRGI O'ZARO JANGLAR",
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: WBText.caps(),
                  ),
                ),
                if (onChallenge != null) ...[
                  const SizedBox(width: 10),
                  WBButton(
                    onTap: onChallenge,
                    tone: WBTone.green,
                    label: 'Revansh →',
                    width: null,
                    height: 42,
                    radius: 13,
                    fontSize: 14,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            for (final match in stats.recentMatches) ...[
              _RecentDuelRow(match: match),
              const SizedBox(height: 9),
            ],
          ],
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.label, required this.value, this.tone});

  final String label;
  final String value;
  final WBTone? tone;

  @override
  Widget build(BuildContext context) {
    return WBCard(
      tone: tone,
      radius: 15,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: WBText.caps(size: 10, color: WBColors.textA(.7)),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: WBText.grotesk(size: 15.5, weight: FontWeight.w700, color: tone?.text),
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
    final tone = match.won ? WBTone.green : WBTone.red;
    final deltaText = '${match.delta >= 0 ? '+' : ''}${match.delta}';

    return WBCard(
      radius: 16,
      padding: const EdgeInsets.fromLTRB(11, 10, 14, 10),
      child: Row(
        children: [
          WBIconTile(
            icon: match.won ? Icons.emoji_events_rounded : Icons.close_rounded,
            tone: tone,
            size: 34,
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${match.won ? "G'alaba" : "Mag'lubiyat"} · ${MatchFormat.endReason(match.endReason)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WBText.grotesk(size: 14.5, weight: FontWeight.w700),
                ),
                const SizedBox(height: 1),
                Text(
                  '${match.chainLength} zanjir · ${MatchFormat.dateLabel(match.finishedAt)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WBText.grotesk(size: 12.5, color: WBColors.textA(.62)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (match.rated)
            Text(
              deltaText,
              style: WBText.mono(size: 16, weight: FontWeight.w700, color: tone.text),
            )
          else
            Text(
              'reytingsiz',
              style: WBText.grotesk(size: 11.5, weight: FontWeight.w500, color: WBColors.textA(.62)),
            ),
        ],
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
    final tone = WBTone.red;
    return WBCard(
      tone: tone,
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          WBIconTile(icon: Icons.wifi_off_rounded, tone: tone, size: 48),
          const SizedBox(height: 11),
          Text(
            message,
            textAlign: TextAlign.center,
            style: WBText.grotesk(size: 14.5, weight: FontWeight.w600, color: tone.text),
          ),
          const SizedBox(height: 14),
          WBButton.quiet(
            onTap: onRetry,
            icon: Icons.refresh_rounded,
            label: 'Qayta urinish',
            height: 48,
            fontSize: 15,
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
          ShimmerBox(height: 140, borderRadius: BorderRadius.circular(18)),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: ShimmerBox(height: 58, borderRadius: BorderRadius.circular(15))),
              const SizedBox(width: 9),
              Expanded(child: ShimmerBox(height: 58, borderRadius: BorderRadius.circular(15))),
              const SizedBox(width: 9),
              Expanded(child: ShimmerBox(height: 58, borderRadius: BorderRadius.circular(15))),
            ],
          ),
          const SizedBox(height: 14),
          ShimmerBox(height: 56, borderRadius: BorderRadius.circular(16)),
          const SizedBox(height: 9),
          ShimmerBox(height: 56, borderRadius: BorderRadius.circular(16)),
        ],
      ),
    );
  }
}
