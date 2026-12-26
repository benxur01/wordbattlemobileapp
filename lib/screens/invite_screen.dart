import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../api/duel_models.dart';
import '../api/models.dart';
import '../theme.dart';
import '../widgets/primary_button.dart';
import '../widgets/waiting_parts.dart';
import '../widgets/wb_controls.dart';
import '../widgets/wb_tiles.dart';

class InviteScreen extends StatelessWidget {
  const InviteScreen({
    super.key,
    required this.me,
    required this.invite,
    required this.clock,
    required this.onSkipToMatch,
    required this.onCancel,
  });

  final UserDto? me;

  /// The challenge we sent; null once it is answered or expires.
  final PendingInvite? invite;
  final ValueListenable<Duration> clock;
  final VoidCallback onSkipToMatch;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final invite = this.invite;
    if (invite == null) return const SizedBox.shrink();

    return WaitingLayout(
      tone: WBTone.blue,
      picture: InvitePair(
        me: me?.initial ?? '?',
        them: invite.user.initial,
        theirTone: WBTone.rose,
        between: WBTile(
          tone: WBTone.yellow,
          size: 48,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              'VS',
              style: WBText.grotesk(size: 19, weight: FontWeight.w700, height: 1, color: WBTone.yellow.ink),
            ),
          ),
        ),
      ),
      title: 'Chaqiruv yuborildi',
      body: '${invite.user.label} javobini kutmoqdamiz. Qabul qilishi bilan jang boshlanadi.',
      clock: clock,
      actions: [
        WBButton.quiet(
          label: 'Kutmayman · tasodifiy raqib',
          tone: WBTone.blue,
          onTap: onSkipToMatch,
          height: 58,
        ),
        WBTextLink(label: 'Bekor qilish', onTap: onCancel, tone: WBTone.silver, size: 16),
      ],
    );
  }
}
