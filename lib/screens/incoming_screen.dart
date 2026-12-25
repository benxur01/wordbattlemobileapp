import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../api/duel_models.dart';
import '../theme.dart';
import '../widgets/provisional_badge.dart';
import '../widgets/waiting_parts.dart';

class IncomingScreen extends StatelessWidget {
  const IncomingScreen({
    super.key,
    required this.invite,
    required this.clock,
    required this.onAccept,
    required this.onDismiss,
  });

  /// The challenge waiting for an answer; null once it is gone.
  final PendingInvite? invite;
  final ValueListenable<Duration> clock;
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
        clock: clock,
        seconds: invite.secondsLeft,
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
