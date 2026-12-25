import 'package:flutter/material.dart';

import '../api/models.dart';
import '../theme.dart';
import '../utils/friend_search_helper.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/friend_search_bar.dart';
import '../widgets/friend_search_empty_state.dart';
import '../widgets/friends_skeleton.dart';
import '../widgets/primary_button.dart';
import '../widgets/provisional_badge.dart';
import '../widgets/wb_card.dart';
import '../widgets/wb_empty_state.dart';
import '../widgets/wb_tiles.dart';

/// Friends, requests and search — all live. Avatar colours are derived from the
/// user id so the same person keeps the same tint across every screen.
class FriendsScreen extends StatelessWidget {
  const FriendsScreen({
    super.key,
    required this.search,
    required this.searchResults,
    this.searchLoading = false,
    this.searchError,
    this.friendsLoading = false,
    required this.isRequestSent,
    required this.requests,
    required this.friends,
    required this.onSearchChanged,
    this.onClearSearch,
    this.searchFocusNode,
    required this.onSendRequest,
    required this.onAccept,
    required this.onDecline,
    required this.onChallenge,
    required this.onSpectate,
    required this.onTeamInvite,
    required this.onPlayerActions,
    this.onHeadToHead,
    required this.onHome,
    required this.onBoard,
    required this.onProfile,
    required this.onOrganizeTournament,
    this.previousTab,
  });

  final String search;
  final List<UserDto> searchResults;
  final bool searchLoading;
  final String? searchError;
  final bool friendsLoading;

  /// Whether a request to this user was already sent in this session.
  final bool Function(int userId) isRequestSent;

  final List<FriendRequestDto> requests;
  final List<FriendDto> friends;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback? onClearSearch;
  final FocusNode? searchFocusNode;
  final ValueChanged<UserDto> onSendRequest;
  final ValueChanged<FriendRequestDto> onAccept;
  final ValueChanged<FriendRequestDto> onDecline;
  final ValueChanged<FriendDto> onChallenge;

  /// Watches whichever live duel an `inBattle` friend is currently in — the
  /// slot the (disabled) challenge action occupies for everyone else.
  final ValueChanged<FriendDto> onSpectate;

  /// Invites a friend to form a 2v2 team — offered alongside the ordinary
  /// challenge for anyone online and not already busy.
  final ValueChanged<FriendDto> onTeamInvite;

  /// The report-and-block sheet for the player on a row, opened by tapping
  /// their avatar or name — every row that shows somebody else offers it,
  /// since any of them can be the person a player needs to stop hearing from.
  final ValueChanged<UserDto> onPlayerActions;

  /// Opens the head-to-head stats and duel history sheet for a friend.
  final ValueChanged<FriendDto>? onHeadToHead;
  final VoidCallback onHome;
  final VoidCallback onBoard;
  final VoidCallback onProfile;

  /// The friends-screen entry point into organizing a tournament of your own.
  final VoidCallback onOrganizeTournament;

  /// Which tab the previous screen highlighted, so the bar can animate.
  final WBTab? previousTab;

  VoidCallback get _clearSearch => onClearSearch ?? () => onSearchChanged('');

  @override
  Widget build(BuildContext context) {
    final searchPhase = FriendSearchHelper.resolvePhase(
      query: search,
      loading: searchLoading,
      error: searchError,
      resultsCount: searchResults.length,
    );

    return Stack(
      children: [
        Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          "Do'stlar",
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: WBText.title(),
                        ),
                      ),
                      const SizedBox(width: 12),
                      WBIconTile(icon: Icons.people_alt_rounded, tone: WBTone.blue),
                    ],
                  ),
                  const SizedBox(height: 12),
                  FriendSearchBar(
                    value: search,
                    loading: searchLoading,
                    focusNode: searchFocusNode,
                    onChanged: onSearchChanged,
                    onClear: _clearSearch,
                  ),
                  const SizedBox(height: 10),
                  WBCard(
                    tone: WBTone.yellow,
                    onTap: onOrganizeTournament,
                    padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
                    child: Row(
                      children: [
                        WBIconTile(icon: Icons.emoji_events_rounded, tone: WBTone.yellow, size: 34),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Text(
                            'Turnir tashkil qilish',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: WBText.grotesk(size: 15.5, weight: FontWeight.w700),
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded, size: 24, color: WBTone.yellow.text),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 2, 18, BottomNav.height + 14),
                children: [
                  if (searchPhase != FriendSearchPhase.idle) ...[
                    _SectionLabel('QIDIRUV NATIJASI'),
                    switch (searchPhase) {
                      FriendSearchPhase.loading => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: FriendsSkeletonLoader.search(),
                        ),
                      FriendSearchPhase.error => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            searchError!,
                            style: WBText.grotesk(size: 14, weight: FontWeight.w500, color: WBColors.red),
                          ),
                        ),
                      FriendSearchPhase.empty => FriendSearchEmptyState(
                          query: search,
                          onClear: _clearSearch,
                        ),
                      FriendSearchPhase.results => Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final user in searchResults) ...[
                              _searchRow(user),
                              const SizedBox(height: 10),
                            ],
                          ],
                        ),
                      FriendSearchPhase.idle => const SizedBox.shrink(),
                    },
                    const SizedBox(height: 10),
                  ],
                  if (requests.isNotEmpty) ...[
                    _SectionLabel("DO'STLIK TAKLIFLARI · ${requests.length}", tone: WBTone.blue),
                    for (final request in requests) ...[_requestRow(request), const SizedBox(height: 10)],
                    const SizedBox(height: 10),
                  ],
                  _SectionLabel('ONLAYN · ${friends.where((f) => f.online).length}', tone: WBTone.green),
                  if (friendsLoading)
                    FriendsSkeletonLoader(itemCount: 4, shrinkWrap: true)
                  else if (friends.where((f) => f.online).isEmpty)
                    friends.isEmpty
                        // The very first time a player opens the tab, before
                        // they have ever added anyone — not the same thing as
                        // nobody being online right now.
                        ? WBEmptyState(
                            icon: Icons.person_add_alt_1_rounded,
                            tone: WBTone.blue,
                            title: "Hali do'stlaringiz yo'q",
                            body: "Yuqoridagi qidiruvdan raqiblaringizni toping va do'stlik so'rovi yuboring",
                          )
                        : Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              "Hozir hech kim onlayn emas",
                              style: WBText.grotesk(size: 14, color: WBColors.textA(.62)),
                            ),
                          )
                  else
                    for (final friend in friends.where((f) => f.online)) ...[
                      _friendRow(friend),
                      const SizedBox(height: 10),
                    ],
                  if (friends.any((f) => !f.online)) ...[
                    const SizedBox(height: 10),
                    _SectionLabel('OFLAYN'),
                    for (final friend in friends.where((f) => !f.online)) ...[
                      _friendRow(friend),
                      const SizedBox(height: 10),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: BottomNav(
            active: WBTab.friends,
            previous: previousTab,
            friendRequestCount: requests.length,
            onHome: onHome,
            onFriends: () {},
            onBoard: onBoard,
            onProfile: onProfile,
          ),
        ),
      ],
    );
  }

  /// [online] puts the green dot on the avatar; false fades it instead, and
  /// null — a stranger, whose presence nobody has said anything about — leaves
  /// it plain.
  Widget _avatar(UserDto user, {bool? online}) {
    final tile = WBAvatar.of(user, size: 44);
    if (online == null) return tile;
    if (!online) return Opacity(opacity: .5, child: tile);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        tile,
        Positioned(
          right: -4,
          bottom: -4,
          child: Container(
            width: 16,
            height: 16,
            decoration: BoxDecoration(
              color: WBTone.green.fill,
              shape: BoxShape.circle,
              // The card's own colour, so the dot is cut out of the avatar.
              border: Border.all(color: WBColors.bgSurface, width: 3),
            ),
          ),
        ),
      ],
    );
  }

  /// The line under a nickname that opens with a rating, in the two rows that
  /// carry one. [Flexible] rather than [Expanded] so a short line keeps the
  /// badge against the text instead of pushing it out to the button.
  Widget _metaLine(String text, bool provisional) {
    final label = Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: WBText.grotesk(size: 13, weight: FontWeight.w500, color: WBColors.textA(.62)),
    );
    if (!provisional) return label;
    return Row(
      children: [
        Flexible(child: label),
        const SizedBox(width: 6),
        ProvisionalBadge(size: 8),
      ],
    );
  }

  static const _rowPadding = EdgeInsets.fromLTRB(13, 11, 13, 11);

  /// A stranger found by search: can be sent a friend request once.
  Widget _searchRow(UserDto user) {
    final sent = isRequestSent(user.id);
    return WBCard(
      padding: _rowPadding,
      child: Row(
        children: [
          Expanded(
            child: _person(
              user,
              avatar: _avatar(user),
              subtitle: _metaLine(
                [user.rating.toString(), if (user.city != null) user.city!].join(' · '),
                user.provisional,
              ),
            ),
          ),
          const SizedBox(width: 10),
          if (sent)
            _StateTag(label: 'Yuborildi', icon: Icons.check_rounded)
          else
            _RowButton(onTap: () => onSendRequest(user), tone: WBTone.blue, label: "+ Do'stlik"),
        ],
      ),
    );
  }

  Widget _requestRow(FriendRequestDto request) {
    return WBCard(
      tone: WBTone.blue,
      padding: _rowPadding,
      child: Row(
        children: [
          Expanded(
            child: _person(
              request.user,
              avatar: _avatar(request.user),
              subtitle: _metaLine(request.meta, request.user.provisional),
            ),
          ),
          const SizedBox(width: 10),
          WBButton(
            onTap: () => onAccept(request),
            tone: WBTone.green,
            width: 44,
            height: 44,
            radius: 14,
            padding: EdgeInsets.zero,
            semanticLabel: 'Qabul qilish',
            child: const Icon(Icons.check_rounded, size: 24),
          ),
          const SizedBox(width: 8),
          WBButton.quiet(
            onTap: () => onDecline(request),
            width: 44,
            height: 44,
            radius: 14,
            padding: EdgeInsets.zero,
            semanticLabel: 'Rad etish',
            child: const Icon(Icons.close_rounded, size: 22),
          ),
        ],
      ),
    );
  }

  Widget _friendRow(FriendDto friend) {
    // Someone already in a duel cannot be challenged; the button says so
    // rather than firing a request the server would refuse.
    final challengeable = friend.online && !friend.inBattle;

    return WBCard(
      padding: _rowPadding,
      child: Row(
        children: [
          Expanded(
            child: _person(
              friend.user,
              avatar: _avatar(friend.user, online: friend.online),
              // Two buttons stand beside the longest of these, so it shrinks
              // to fit: "jangga tay…" would not say whether they are ready.
              subtitle: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  friend.status,
                  maxLines: 1,
                  style: WBText.grotesk(
                    size: 13,
                    weight: FontWeight.w500,
                    color: friend.online ? WBColors.green : WBColors.textA(.62),
                  ),
                ),
              ),
              onTap: onHeadToHead != null ? () => onHeadToHead!(friend) : null,
              actionIcon: onHeadToHead != null ? Icons.bar_chart_rounded : Icons.more_horiz,
              actionLabel: onHeadToHead != null
                  ? "O'zaro o'yinlar statistikasi"
                  : 'Shikoyat qilish yoki bloklash',
            ),
          ),
          const SizedBox(width: 10),
          if (challengeable) ...[
            _RowButton(onTap: () => onChallenge(friend), tone: WBTone.green, label: 'Jang'),
            const SizedBox(width: 8),
            WBButton.quiet(
              onTap: () => onTeamInvite(friend),
              tone: WBTone.indigo,
              width: 44,
              height: 44,
              radius: 14,
              padding: EdgeInsets.zero,
              semanticLabel: 'Jamoaga taklif qilish',
              child: const Icon(Icons.group_add_rounded, size: 21),
            ),
          ] else if (friend.inBattle)
            WBButton.quiet(
              onTap: () => onSpectate(friend),
              tone: WBTone.blue,
              label: 'Kuzatish',
              width: null,
              height: 44,
              radius: 14,
              fontSize: 14,
              padding: const EdgeInsets.symmetric(horizontal: 14),
            )
          else
            _StateTag(label: 'Oflayn'),
        ],
      ),
    );
  }

  /// A row's avatar, name and the line under it, which together open whatever
  /// [onTap] is — the report-and-block sheet unless something better is given.
  /// The icon after the name is what says so. The whole block is the target
  /// rather than a button of its own at the end of the row, where the challenge
  /// buttons leave no room: one more there pushed an online friend's status
  /// onto a second line.
  Widget _person(
    UserDto user, {
    required Widget avatar,
    required Widget subtitle,
    VoidCallback? onTap,
    IconData actionIcon = Icons.more_horiz,
    String actionLabel = 'Shikoyat qilish yoki bloklash',
  }) {
    return Pressable(
      onTap: onTap ?? () => onPlayerActions(user),
      child: Row(
        children: [
          avatar,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        user.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WBText.grotesk(size: 16, weight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Icon(
                      actionIcon,
                      size: 17,
                      color: WBColors.textA(.5),
                      semanticLabel: actionLabel,
                    ),
                  ],
                ),
                subtitle,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The one thing a row is there to do.
class _RowButton extends StatelessWidget {
  const _RowButton({required this.onTap, required this.tone, required this.label});

  final VoidCallback onTap;
  final WBTone tone;
  final String label;

  @override
  Widget build(BuildContext context) => WBButton(
        onTap: onTap,
        tone: tone,
        label: label,
        width: null,
        height: 44,
        radius: 14,
        fontSize: 14.5,
        padding: const EdgeInsets.symmetric(horizontal: 16),
      );
}

/// Where a button would be, had there been anything left to press.
class _StateTag extends StatelessWidget {
  const _StateTag({required this.label, this.icon});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => WBPill(
        label: label,
        icon: icon,
        size: 13,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
      );
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text, {this.tone});
  final String text;
  final WBTone? tone;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Text(text, style: WBText.caps(color: tone?.text)),
    );
  }
}
