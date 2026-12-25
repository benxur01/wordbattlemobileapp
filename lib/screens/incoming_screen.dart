import 'package:flutter/material.dart';

import '../api/duel_models.dart';
import '../theme.dart';
import '../widgets/provisional_badge.dart';
import '../widgets/waiting_parts.dart';

class IncomingScreen extends StatelessWidget {
  const IncomingScreen({
    super.key,
    required this.invite,
    required this.secondsLeft,
    required this.progress,
    required this.onAccept,
    required this.onDismiss,
  });

  /// The challenge waiting for an answer; null once it is gone.
  final PendingInvite? invite;
  final int secondsLeft;
  final double progress;
  final VoidCallback onAccept;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final invite = this.invite;
    if (invite == null) return const SizedBox.shrink();

    return InviteCard(
      tone: WBTone.green,
      badge: "DO'STLIK JANGI",
      picture: InviteCountdown(
        tone: WBTone.green,
        progress: progress,
        initial: invite.user.initial,
        theirTone: WBTone.rose,
      ),
      title: '${invite.user.label} seni chaqirdi',
      details: [
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '${invite.user.rating} reyting',
              style: WBText.grotesk(size: 16, weight: FontWeight.w700, color: WBTone.blue.text),
            ),
            if (invite.user.provisional) ...[
              const SizedBox(width: 7),
              ProvisionalBadge(size: 11),
            ],
          ],
        ),
        const SizedBox(height: 10),
        Text(
          "$secondsLeft soniyadan keyin bekor bo'ladi",
          textAlign: TextAlign.center,
          style: WBText.grotesk(size: 14.5, color: WBColors.textA(.72)),
        ),
      ],
      acceptLabel: 'Qabul qilish',
      onAccept: onAccept,
      onDecline: onDismiss,
    );
  }
}
