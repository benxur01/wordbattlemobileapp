import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../api/duel_models.dart';
import '../api/models.dart';
import '../theme.dart';
import '../widgets/primary_button.dart';
import '../widgets/waiting_parts.dart';
import '../widgets/wb_tiles.dart';

/// The outgoing team-duel invite's "waiting for them to answer" screen —
/// mirrors [InviteScreen], with no "skip to a random opponent" escape hatch:
/// a team is always formed with a specific friend, so there is no matchmaking
/// equivalent to fall back to while this wait is on.
class TeamInviteScreen extends StatelessWidget {
  const TeamInviteScreen({
    super.key,
    required this.me,
    required this.invite,
    required this.clock,
    required this.onCancel,
  });

  final UserDto? me;

  /// The team invite we sent; null once it is answered or expires.
  final PendingTeamInvite? invite;
  final ValueListenable<Duration> clock;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final invite = this.invite;
    if (invite == null) return const SizedBox.shrink();

    return WaitingLayout(
      tone: WBTone.indigo,
      picture: InvitePair(
        me: me?.initial ?? '?',
        them: invite.user.initial,
        theirTone: WBTone.teal,
        between: WBIconTile(icon: Icons.group_rounded, tone: WBTone.indigo, size: 48),
      ),
      title: 'Jamoa taklifi yuborildi',
      body: '${invite.user.label} javobini kutmoqdamiz. Qabul qilsa, ikkovlaringiz birga raqib jamoa qidirasiz.',
      clock: clock,
      actions: [WBButton.quiet(label: 'Bekor qilish', onTap: onCancel, height: 58)],
    );
  }
}
