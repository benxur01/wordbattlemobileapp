import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../api/models.dart';
import '../theme.dart';
import '../widgets/primary_button.dart';
import '../widgets/waiting_parts.dart';
import '../widgets/wb_tiles.dart';

/// The 2v2 queue's searching screen — [MatchmakingScreen]'s sibling: the same
/// radar, clock and cancel button, with both teammates shown searching
/// together rather than one player's avatar alone.
class TeamQueueScreen extends StatelessWidget {
  const TeamQueueScreen({
    super.key,
    required this.user,
    required this.partner,
    required this.matchClock,
    required this.onCancel,
  });

  final UserDto? user;

  /// The teammate queued alongside [user] — null only in the moment between
  /// `team.formed` and the fields being applied, which should never be long
  /// enough to see.
  final UserDto? partner;
  final ValueListenable<Duration> matchClock;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return WaitingLayout(
      tone: WBTone.green,
      picture: SearchRadar(
        tone: WBTone.green,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            WBAvatar(initial: user?.initial ?? '?', tone: WBTone.blue, size: 68, circle: true),
            const SizedBox(width: 6),
            WBAvatar(initial: partner?.initial ?? '?', tone: WBTone.teal, size: 68, circle: true),
          ],
        ),
      ),
      title: 'Raqib jamoa qidirilmoqda',
      body: partner == null
          ? "Sizga yaqin reytingdagi jamoalar orasidan"
          : "${partner!.label} bilan birga — sizga yaqin reytingdagi jamoalar orasidan",
      clock: matchClock,
      clockLabel: "O'TDI",
      actions: [WBButton.quiet(label: 'Bekor qilish', onTap: onCancel, height: 58)],
    );
  }
}
