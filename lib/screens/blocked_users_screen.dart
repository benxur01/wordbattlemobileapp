import 'package:flutter/material.dart';

import '../api/models.dart';
import '../theme.dart';
import '../widgets/primary_button.dart';
import '../widgets/spinner_ring.dart';
import '../widgets/wb_card.dart';
import '../widgets/wb_empty_state.dart';
import '../widgets/wb_header.dart';
import '../widgets/wb_tiles.dart';

/// Everyone this player has blocked, and the way to take a block back. Reached
/// from the profile, the only place a block can be undone: a blocked player is
/// hidden from search, so there is no other row to find them on.
class BlockedUsersScreen extends StatelessWidget {
  const BlockedUsersScreen({super.key, required this.users, required this.onUnblock, required this.onBack});

  /// Null while the request is in flight.
  final List<BlockedUserDto>? users;
  final ValueChanged<UserDto> onUnblock;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final data = users;

    return Column(
      children: [
        WBScreenHeader(
          onBack: onBack,
          title: "Bloklangan o'yinchilar",
          subtitle: [
            Text(data == null ? '…' : '${data.length} TA', style: WBText.caps(size: 11)),
          ],
        ),
        Expanded(
          child: data == null
              ? Center(
                  child: SpinnerRing(
                    size: 34,
                    trackColor: WBColors.border,
                    activeColor: WBTone.blue.fill,
                    strokeWidth: 4,
                  ),
                )
              : data.isEmpty
                  ? Center(
                      child: SingleChildScrollView(
                        child: WBEmptyState(
                          icon: Icons.verified_user_rounded,
                          tone: WBTone.green,
                          title: 'Hech kim bloklanmagan',
                          body: "O'yinchini do'stlar ro'yxatidagi yoki jangdagi menyudan bloklash mumkin. "
                              "Bloklanganlar shu yerda turadi va shu yerdan blokdan chiqariladi",
                        ),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
                      children: [
                        for (final blocked in data) ...[_row(blocked.user), const SizedBox(height: 10)],
                      ],
                    ),
        ),
      ],
    );
  }

  Widget _row(UserDto user) {
    return WBCard(
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
      child: Row(
        children: [
          // In the colour the player has on every other list.
          WBAvatar.of(user),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              user.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: WBText.grotesk(size: 15.5, weight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 10),
          ConstrainedBox(
            // Large type would otherwise leave nothing of the name.
            constraints: const BoxConstraints(maxWidth: 170),
            child: WBButton.quiet(
              onTap: () => onUnblock(user),
              tone: WBTone.blue,
              label: 'Blokdan chiqarish',
              width: null,
              height: 44,
              radius: 14,
              fontSize: 13,
              padding: const EdgeInsets.symmetric(horizontal: 11),
            ),
          ),
        ],
      ),
    );
  }
}
