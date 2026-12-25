import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../api/duel_models.dart';
import '../theme.dart';
import '../widgets/waiting_parts.dart';

/// The incoming team-duel invite, to accept or decline — mirrors
/// [IncomingScreen] exactly, badged and worded for a team rather than a duel.
class TeamIncomingScreen extends StatelessWidget {
  const TeamIncomingScreen({
    super.key,
    required this.invite,
    required this.clock,
    required this.onAccept,
    required this.onDismiss,
  });

  /// The invite waiting for an answer; null once it is gone.
  final PendingTeamInvite? invite;
  final ValueListenable<Duration> clock;
  final VoidCallback onAccept;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final invite = this.invite;
    if (invite == null) return const SizedBox.shrink();

    return InviteCard(
      tone: WBTone.indigo,
      badge: 'JAMOA TAKLIFI',
      picture: InviteCountdown(
        tone: WBTone.indigo,
        clock: clock,
        seconds: invite.secondsLeft,
        initial: invite.user.initial,
        theirTone: WBTone.teal,
      ),
      title: '${invite.user.label} sizni jamoaga taklif qilmoqda',
      details: [
        const SizedBox(height: 6),
        Text(
          "birga 2v2 raqib jamoa qidirasiz",
          textAlign: TextAlign.center,
          style: WBText.grotesk(size: 16, weight: FontWeight.w600, color: WBTone.indigo.text),
        ),
        const SizedBox(height: 10),
        ValueListenableBuilder<Duration>(
          valueListenable: clock,
          builder: (context, left, _) => Text(
            "${left.inSeconds} soniyadan keyin bekor bo'ladi",
            textAlign: TextAlign.center,
            style: WBText.grotesk(size: 14.5, color: WBColors.textA(.72)),
          ),
        ),
      ],
      acceptLabel: 'Qabul qilish',
      onAccept: onAccept,
      onDecline: onDismiss,
    );
  }
}
