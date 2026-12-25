import 'package:flutter/material.dart';

import '../api/tournament_models.dart';
import '../theme.dart';
import '../widgets/waiting_parts.dart';
import '../widgets/wb_tiles.dart';

/// A tournament invite waiting for Accept/Decline — the closest analogue is
/// `IncomingScreen`, adapted for a challenge that comes from the admin rather
/// than a friend, and names a format instead of a rating.
///
/// A weekly Global bracket sends the same card with nobody behind it: the
/// player was picked off the top of the ladder, so it says that rather than
/// crediting an admin who did nothing. That one does expire, quietly and on
/// the server — see `TournamentService#expireStaleGlobalInvites` — where every
/// other invite here waits as long as it takes.
class TournamentInviteScreen extends StatelessWidget {
  const TournamentInviteScreen({
    super.key,
    required this.invite,
    required this.onAccept,
    required this.onDecline,
  });

  /// The invite waiting for an answer; null once it is gone.
  final TournamentInvite? invite;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    final invite = this.invite;
    if (invite == null) return const SizedBox.shrink();

    return InviteCard(
      tone: WBTone.yellow,
      badge: 'TURNIR TAKLIFI',
      picture: Transform.rotate(
        angle: -.07,
        child: WBIconTile(icon: Icons.emoji_events_rounded, tone: WBTone.orange, size: 156),
      ),
      title: invite.name,
      details: [
        const SizedBox(height: 6),
        Text(
          invite.isTeam
              ? "${invite.size} jamoa · 2v2 · yagona eliminatsiya"
              : "${invite.size} o'yinchi · yagona eliminatsiya",
          textAlign: TextAlign.center,
          style: WBText.grotesk(size: 15.5, weight: FontWeight.w700, color: WBTone.yellow.text),
        ),
        if (invite.teammate != null) ...[
          const SizedBox(height: 6),
          Text(
            "${invite.teammate!.label} bilan bir jamoada o'ynaysiz",
            textAlign: TextAlign.center,
            style: WBText.grotesk(size: 15.5, weight: FontWeight.w600, color: WBTone.teal.text),
          ),
        ],
        const SizedBox(height: 12),
        Text(
          invite.isGlobal
              ? "Reytingingizga ko'ra ushbu haftalik global turnirga tanlandingiz. Qatnashish uchun quyidagi tugmani bosing."
              : "${invite.organizer?.label ?? 'Admin'} sizni ushbu turnirga taklif qildi. Qatnashish uchun quyidagi tugmani bosing.",
          textAlign: TextAlign.center,
          style: WBText.grotesk(size: 14.5, height: 1.4, color: WBColors.textA(.76)),
        ),
      ],
      acceptLabel: 'Qatnashaman',
      onAccept: onAccept,
      onDecline: onDecline,
    );
  }
}
