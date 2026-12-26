import 'package:flutter/material.dart';

import '../api/models.dart';
import '../audio/sound_effects.dart';
import '../theme.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/leaderboard_skeleton.dart';
import '../widgets/provisional_badge.dart';
import '../widgets/wb_card.dart';
import '../widgets/wb_controls.dart';
import '../widgets/wb_empty_state.dart';
import '../widgets/wb_tiles.dart';

class BoardScreen extends StatelessWidget {
  const BoardScreen({
    super.key,
    required this.board,
    required this.tabGlobal,
    required this.onGlobalTab,
    required this.onClassTab,
    required this.onHome,
    required this.onFriends,
    required this.onProfile,
    required this.friendRequestCount,
    this.previousTab,
  });

  /// Null while the request is in flight.
  final LeaderboardDto? board;
  final bool tabGlobal;
  final VoidCallback onGlobalTab;
  final VoidCallback onClassTab;
  final VoidCallback onHome;
  final VoidCallback onFriends;
  final VoidCallback onProfile;
  final int friendRequestCount;

  /// Which tab the previous screen highlighted, so the bar can animate.
  final WBTab? previousTab;

  /// Gold, silver and bronze, for the three places that earn a medal.
  static WBTone? _medal(int rank) => switch (rank) {
        1 => WBTone.yellow,
        2 => WBTone.silver,
        3 => WBTone.bronze,
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final data = board;

    return Stack(
      children: [
        Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Liderlar taxtasi',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: WBText.title(),
                        ),
                      ),
                      const SizedBox(width: 12),
                      WBIconTile(icon: Icons.emoji_events_rounded, tone: WBTone.yellow),
                    ],
                  ),
                  const SizedBox(height: 14),
                  WBSegmentedBar(
                    children: [
                      WBSegment(label: 'Global', active: tabGlobal, onTap: _switchTo(onGlobalTab)),
                      WBSegment(label: "Do'stlar", active: !tabGlobal, onTap: _switchTo(onClassTab)),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: data == null
                  ? LeaderboardSkeletonLoader()
                  : data.rows.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: BottomNav.height),
                            child: WBEmptyState(
                              icon: tabGlobal ? Icons.emoji_events_rounded : Icons.people_alt_rounded,
                              tone: tabGlobal ? WBTone.yellow : WBTone.blue,
                              title: tabGlobal
                                  ? "Hali hech kim jang qilmagan"
                                  : "Do'stlaringiz yo'q — avval do'st qo'shing",
                            ),
                          ),
                        )
                      : ListView(
                          // The pinned row, when there is one, stands on the
                          // tab bar and takes this much more.
                          padding: EdgeInsets.fromLTRB(
                            18,
                            14,
                            18,
                            BottomNav.height + 14 + (data.me != null ? 86 : 0),
                          ),
                          children: [
                            for (final row in data.rows) ...[_row(row), const SizedBox(height: 9)],
                          ],
                        ),
            ),
          ],
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (data?.me != null)
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
                  decoration: BoxDecoration(
                    color: WBColors.bg,
                    border: Border(top: BorderSide(color: WBColors.border, width: 2)),
                  ),
                  child: _row(data!.me!),
                ),
              BottomNav(
                active: WBTab.board,
                previous: previousTab,
                friendRequestCount: friendRequestCount,
                onHome: onHome,
                onFriends: onFriends,
                onBoard: () {},
                onProfile: onProfile,
              ),
            ],
          ),
        ),
      ],
    );
  }

  VoidCallback _switchTo(VoidCallback tab) => () {
        SoundEffects.instance.playTap();
        tab();
      };

  Widget _row(LeaderboardRow row) {
    final medal = _medal(row.rank);
    // A medal is worth more than being told which row is yours, which the name
    // says as well.
    final tone = medal ?? (row.self ? WBTone.blue : null);

    return WBCard(
      tone: tone,
      padding: const EdgeInsets.fromLTRB(12, 10, 15, 10),
      child: Row(
        children: [
          // Wide enough for three digits. A longer rank widens the column
          // instead of running under the avatar.
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 32),
            child: Center(
              child: medal != null
                  ? WBTile(
                      tone: medal,
                      size: 32,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${row.rank}',
                          style: WBText.grotesk(size: 17, weight: FontWeight.w700, color: medal.ink, height: 1),
                        ),
                      ),
                    )
                  : Text(
                      '${row.rank}',
                      maxLines: 1,
                      style: WBText.mono(
                        size: 15.5,
                        weight: FontWeight.w700,
                        color: tone?.text ?? WBColors.textA(.62),
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 11),
          WBAvatar.of(row.user),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.self ? '${row.user.label} · sen' : row.user.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WBText.grotesk(size: 16, weight: FontWeight.w700),
                ),
                if (row.user.city != null)
                  Text(
                    row.user.city!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: WBText.grotesk(size: 12.5, color: WBColors.textA(.62)),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (row.user.provisional) ...[
            ProvisionalBadge(size: 10),
            const SizedBox(width: 6),
          ],
          Text(
            '${row.user.rating}',
            style: WBText.mono(size: 16.5, weight: FontWeight.w700, color: tone?.text),
          ),
        ],
      ),
    );
  }
}
