import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../api/api_config.dart';
import '../api/models.dart';
import '../api/tournament_models.dart';
import '../theme.dart';
import '../widgets/primary_button.dart';
import '../widgets/tournament_parts.dart';
import '../widgets/wb_card.dart';
import '../widgets/wb_controls.dart';
import '../widgets/wb_empty_state.dart';
import '../widgets/wb_header.dart';
import '../widgets/wb_tiles.dart';

/// The organizer's own view of a tournament they just created: who has
/// answered so far, how to take a seat back and offer it to somebody else, the
/// button that seeds the bracket once everyone has accepted, and the way out of one that got stuck — the friends-screen equivalent of the
/// admin panel's tournament detail screen, without an admin role or an audit
/// log behind it.
class OrganizeTournamentManageScreen extends StatefulWidget {
  const OrganizeTournamentManageScreen({
    super.key,
    required this.tournament,
    required this.participants,
    required this.busy,
    required this.onBack,
    required this.onRefresh,
    required this.onStart,
    required this.onCancel,
    this.friends = const [],
    this.onRemove,
    this.onInvite,
  });

  final TournamentSummary? tournament;

  /// Null while still loading.
  final List<TournamentParticipantView>? participants;
  final bool busy;
  final VoidCallback onBack;
  final VoidCallback onRefresh;
  final VoidCallback onStart;

  /// Calls the tournament off for good — confirmed in place before it fires,
  /// the same way the profile screen's "Akkauntni o'chirish" is.
  final VoidCallback onCancel;

  /// Whom a free seat can be offered to.
  final List<FriendDto> friends;

  /// Takes a seat back. Asks first.
  final ValueChanged<TournamentParticipantView>? onRemove;

  /// Offers a free seat to one friend, or to two in a 2v2 tournament.
  final ValueChanged<List<UserDto>>? onInvite;

  @override
  State<OrganizeTournamentManageScreen> createState() => _OrganizeTournamentManageScreenState();
}

class _OrganizeTournamentManageScreenState extends State<OrganizeTournamentManageScreen> {
  /// Whether a friend is being picked for a free seat. In place rather than in
  /// a sheet, which would stay on top of an invite or a duel that comes.
  bool _picking = false;

  /// The first half of the pair being picked for a 2v2 tournament.
  UserDto? _first;

  bool get busy => widget.busy;

  @override
  Widget build(BuildContext context) {
    final t = widget.tournament;
    final rows = widget.participants;
    if (_picking && t != null && rows != null) return _picker(t, rows);
    final accepted = rows?.where((p) => p.seatAccepted).length ?? 0;
    final ready = t != null && rows != null && accepted == t.size;
    final cancellable = t != null && (t.status == 'open' || t.status == 'in_progress');

    return Column(
      children: [
        _header(t),
        Expanded(
          child: t == null || rows == null
              ? TournamentLoading()
              : ListView(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
                  children: [
                    _answered(t, accepted),
                    const SizedBox(height: 16),
                    for (final row in rows) ...[_row(t, row), const SizedBox(height: 9)],
                    if (_freeSeats(t, rows) > 0) _freeSeat(_freeSeats(t, rows)),
                  ],
                ),
        ),
        TournamentActionBar(
          children: [
            t?.visibility == 'public' ? _autoStartNotice(t!, accepted) : _startButton(ready),
            if (cancellable)
              TournamentCancelSection(label: 'Turnirni bekor qilish', busy: busy, onCancel: widget.onCancel),
          ],
        ),
      ],
    );
  }

  /// How many of the seats are taken for certain.
  Widget _answered(TournamentSummary t, int accepted) {
    final tone = accepted == t.size ? WBTone.green : WBTone.yellow;
    return WBCard(
      tone: tone,
      padding: const EdgeInsets.fromLTRB(14, 14, 16, 15),
      child: Row(
        children: [
          WBIconTile(icon: Icons.emoji_events_rounded, tone: tone, size: 54),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t.isTeam ? '$accepted/${t.size} jamoa qabul qildi' : '$accepted/${t.size} qabul qildi',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WBText.grotesk(size: 18, weight: FontWeight.w700),
                ),
                const SizedBox(height: 7),
                WBProgressBar(
                  value: t.size == 0 ? 0 : accepted / t.size,
                  tone: tone,
                  track: tone.edge.withValues(alpha: .5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The manual "Turnirni boshlash" — unchanged from before `visibility`
  /// existed, and still the only way an invite-only, `private` tournament
  /// ever seeds its bracket.
  Widget _startButton(bool ready) {
    return WBButton(
      label: busy ? 'Boshlanmoqda…' : 'Turnirni boshlash',
      loading: ready && busy,
      onTap: !ready || busy ? null : widget.onStart,
      tone: WBTone.green,
      height: 58,
      fontSize: 18,
    );
  }

  /// A `public` tournament seeds itself the instant it fills — see
  /// `TournamentService#join` — so there is no button to press here, only a
  /// live readout of how close it is.
  Widget _autoStartNotice(TournamentSummary t, int accepted) {
    final tone = WBTone.blue;
    return WBCard(
      tone: tone,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      child: Text(
        "$accepted/${t.size} qo'shildi · to'lgach avtomatik boshlanadi",
        textAlign: TextAlign.center,
        style: WBText.grotesk(size: 15, weight: FontWeight.w700, height: 1.35, color: tone.text),
      ),
    );
  }

  Widget _header(TournamentSummary? t) {
    return WBScreenHeader(
      onBack: widget.onBack,
      title: t?.name ?? 'Turnir',
      subtitle: [
        if (t != null)
          TournamentMeta(
            t.isTeam ? "${t.size} jamoa · 2v2 · yagona eliminatsiya" : "${t.size} o'yinchi · yagona eliminatsiya",
          ),
      ],
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          WBSquareButton(
            icon: Icons.ios_share,
            iconSize: 20,
            onTap: t == null ? null : () => _share(t),
            semanticLabel: 'Ulashish',
          ),
          const SizedBox(width: 8),
          WBSquareButton(
            icon: Icons.refresh_rounded,
            iconSize: 22,
            onTap: widget.onRefresh,
            semanticLabel: 'Yangilash',
          ),
        ],
      ),
    );
  }

  /// The link's host comes from `WB_LINK_HOST` — see [ApiConfig.linkHost].
  void _share(TournamentSummary t) {
    SharePlus.instance.share(
      ShareParams(text: ApiConfig.tournamentInvitation(t.id, t.name, openToAll: t.openToAll)),
    );
  }

  /// One seat: a lone player, or — in a 2v2 tournament — both people holding
  /// it, each with the answer they gave for themselves, since the seat is only
  /// ready once both have accepted.
  Widget _row(TournamentSummary t, TournamentParticipantView p) {
    final partnerUserId = p.partnerUserId;
    final onRemove = widget.onRemove;
    return WBCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 11, 10),
      child: Row(
        children: [
          Expanded(
            child: partnerUserId == null
                ? _member(p.userId, p.user, p.status, p.statusLabel)
                : Column(
                    children: [
                      _member(p.userId, p.user, p.status, p.statusLabel, avatarSize: 38),
                      Container(margin: const EdgeInsets.symmetric(vertical: 9), height: 2, color: WBColors.border),
                      _member(partnerUserId, p.partner, p.partnerStatus ?? 'invited', p.partnerStatusLabel,
                          avatarSize: 38),
                    ],
                  ),
          ),
          if (t.status == 'open' && onRemove != null) ...[
            const SizedBox(width: 10),
            // A button of its own to a screen reader too, not a part of the row.
            Semantics(
              container: true,
              child: WBSquareButton(
                icon: Icons.close_rounded,
                iconSize: 20,
                size: 40,
                onTap: busy ? null : () => onRemove(p),
                semanticLabel: partnerUserId == null ? "O'yinchini chiqarish" : 'Jamoani chiqarish',
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// The seats there is nobody for. A public tournament fills up by itself.
  int _freeSeats(TournamentSummary t, List<TournamentParticipantView> rows) =>
      t.status != 'open' || t.visibility == 'public' || widget.onInvite == null
          ? 0
          : t.size - rows.where((row) => !row.seatDeclined).length;

  Widget _freeSeat(int count) {
    final tone = WBTone.yellow;
    return WBCard(
      tone: tone,
      onTap: busy ? null : () => setState(() => _picking = true),
      padding: const EdgeInsets.fromLTRB(12, 10, 13, 10),
      child: Row(
        children: [
          WBIconTile(icon: Icons.person_add_alt_1_rounded, tone: tone, size: 44),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Taklif qilish', style: WBText.grotesk(size: 16.5, weight: FontWeight.w700)),
                Text(
                  "$count ta bo'sh o'rin bor",
                  style: WBText.grotesk(size: 13, weight: FontWeight.w600, color: tone.text),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, size: 24, color: tone.text),
        ],
      ),
    );
  }

  /// The friends who have no seat here yet: one tap invites, or two in a 2v2
  /// tournament.
  Widget _picker(TournamentSummary t, List<TournamentParticipantView> rows) {
    final seated = {for (final row in rows) ...[row.userId, ?row.partnerUserId]};
    final free = [for (final friend in widget.friends) if (!seated.contains(friend.user.id)) friend];
    final first = _first;
    return Column(
      children: [
        WBScreenHeader(
          onBack: _closePicker,
          title: 'Kimni taklif qilasiz?',
          subtitle: [
            if (t.isTeam)
              TournamentMeta(first == null
                  ? "Ikki do'stingizni ketma-ket tanlang"
                  : "${first.label} kim bilan o'ynaydi?"),
          ],
        ),
        Expanded(
          child: free.length < (t.isTeam ? 2 : 1)
              ? Center(
                  child: SingleChildScrollView(
                    child: WBEmptyState(
                      icon: Icons.group_off_rounded,
                      tone: WBTone.orange,
                      title: "Taklif qiladigan do'st qolmadi",
                      body: "Do'stlar bo'limida yangi do'st qo'shing.",
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
                  children: [
                    for (final friend in free) ...[
                      FriendPickRow(
                        friend: friend,
                        tone: friend.user.id == first?.id ? WBTone.indigo : null,
                        onTap: () => _pick(t, friend.user),
                        trailing: WBCheckBox(checked: friend.user.id == first?.id),
                      ),
                      const SizedBox(height: 9),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  void _closePicker() => setState(() {
        _picking = false;
        _first = null;
      });

  void _pick(TournamentSummary t, UserDto user) {
    final first = _first;
    if (t.isTeam && (first == null || first.id == user.id)) {
      setState(() => _first = first == null ? user : null);
      return;
    }
    _closePicker();
    widget.onInvite?.call([?first, user]);
  }

  Widget _member(int userId, UserDto? user, String status, String statusLabel, {double avatarSize = 44}) {
    final tone = switch (status) {
      'accepted' => WBTone.green,
      'declined' => WBTone.red,
      _ => null,
    };
    return Row(
      children: [
        WBAvatar(initial: user?.initial ?? '?', tone: avatarTone(userId), size: avatarSize),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                user?.label ?? '#$userId',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: WBText.grotesk(size: 16.5, weight: FontWeight.w700, height: 1.25),
              ),
              Text(
                statusLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: WBText.grotesk(size: 13, weight: FontWeight.w600, color: tone?.text ?? WBColors.textA(.7)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
