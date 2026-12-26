import 'package:flutter/material.dart';

import '../api/models.dart';
import '../theme.dart';
import '../widgets/app_canvas.dart';
import '../widgets/primary_button.dart';
import '../widgets/tournament_parts.dart';
import '../widgets/wb_card.dart';
import '../widgets/wb_controls.dart';
import '../widgets/wb_empty_state.dart';
import '../widgets/wb_header.dart';
import '../widgets/wb_tiles.dart';
import '../widgets/whole_words.dart';

/// The friends screen's "Turnir tashkil qilish": choose whether strangers may
/// join themselves or only invited friends may, pick a bracket size, then —
/// for a friends-only tournament — pick exactly that many friends to invite.
/// A public tournament has no invitees at all; anyone self-joins later from
/// the browse screen. Everything past this screen — the invite itself, and
/// who may be invited — is enforced by the server; this only collects the
/// choices and hands them back.
///
/// A friends-only tournament also picks a format: the ordinary 1v1 bracket, or
/// a 2v2 one whose every seat is a pair of friends invited together. There is
/// no public 2v2 — a stranger arriving alone has nobody to play alongside, so
/// `TournamentService#join` refuses a team bracket and the format step is
/// skipped entirely on the public path.
class OrganizeTournamentScreen extends StatefulWidget {
  const OrganizeTournamentScreen({
    super.key,
    required this.friends,
    required this.busy,
    required this.onBack,
    required this.onSubmit,
    required this.onSubmitTeams,
  });

  final List<FriendDto> friends;
  final bool busy;
  final VoidCallback onBack;

  /// Fired once — with exactly [size] invitees, never more, never fewer, when
  /// [isPublic] is false; with no invitees at all when it's true, since a
  /// public tournament is joined by strangers, not invited by the organizer.
  final void Function(int size, List<UserDto> invitees, bool isPublic) onSubmit;

  /// The 2v2 equivalent: fired once with exactly [size] pairs, each one a team
  /// invited together. Always friends-only, so there is no visibility to hand
  /// back with it.
  final void Function(int size, List<(UserDto, UserDto)> teams) onSubmitTeams;

  @override
  State<OrganizeTournamentScreen> createState() => _OrganizeTournamentScreenState();
}

class _OrganizeTournamentScreenState extends State<OrganizeTournamentScreen> {
  static const _sizes = [4, 8, 16, 32];

  /// Null while the visibility step is showing.
  bool? _isPublic;

  /// Null while the format step is showing — never asked at all on the public
  /// path, which is 1v1 by definition.
  bool? _isTeam;

  /// Null while the size step is showing.
  int? _size;
  final Set<int> _selected = {};

  /// The 2v2 path's teams, in the order they were built.
  final List<(UserDto, UserDto)> _teams = [];

  /// The friend tapped first for the team being built right now, waiting for
  /// the tap that gives them a partner.
  UserDto? _pending;

  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isPublic = _isPublic;
    final isTeam = _isTeam;
    final size = _size;
    Widget step;
    if (isPublic == null) {
      step = _visibilityStep();
    } else if (!isPublic && isTeam == null) {
      step = _formatStep();
    } else if (size == null) {
      step = _sizeStep();
    } else if (isPublic) {
      step = _publicConfirmStep(size);
    } else if (isTeam == true) {
      step = _teamStep(size);
    } else {
      step = _friendStep(size);
    }
    return Column(
      children: [
        _header(),
        Expanded(child: step),
      ],
    );
  }

  /// How much of the tournament has been decided. A public one is ready once its
  /// size is known; among friends there is also the format to choose, and then
  /// every invitee counts, so the bar is full exactly when the invites can go.
  double get _progress {
    final isPublic = _isPublic;
    final size = _size;
    if (isPublic == null) return 0;
    if (isPublic) return size == null ? 1 / 2 : 1;
    if (_isTeam == null) return 1 / 4;
    if (size == null) return 2 / 4;
    return 3 / 4 + (_isTeam! ? _teams.length : _selected.length) / size / 4;
  }

  Widget _header() {
    final onStepBack = _size != null
        ? () => setState(() => _size = null)
        : _isTeam != null
            ? () => setState(() => _isTeam = null)
            : _isPublic != null
                ? () => setState(() => _isPublic = null)
                : widget.onBack;
    return WBScreenHeader(
      onBack: onStepBack,
      title: 'Turnir tashkil qilish',
      subtitle: [
        const SizedBox(height: 7),
        WBProgressBar(value: _progress, tone: _progress >= 1 ? WBTone.green : WBTone.yellow, height: 12),
      ],
    );
  }

  /// A question and the cards that answer it.
  Widget _question({required String title, required String body, required List<Widget> answers}) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 20),
      children: [
        Text(title, style: WBText.title(size: 28)),
        const SizedBox(height: 7),
        Text(body, style: WBText.grotesk(size: 15.5, color: WBColors.textA(.76), height: 1.4)),
        const SizedBox(height: 20),
        for (final (i, answer) in answers.indexed) ...[
          if (i > 0) const SizedBox(height: 11),
          answer,
        ],
      ],
    );
  }

  Widget _visibilityStep() {
    return _question(
      title: 'Turnir qanday bo\'lsin?',
      body: "Do'stlaringizni o'zingiz taklif qilasizmi, yoki istalgan o'yinchi o'zi qo'shilsinmi?",
      answers: [
        _choiceRow(
          onTap: () => setState(() => _isPublic = false),
          tile: WBIconTile(icon: Icons.group_rounded, tone: WBTone.blue, size: 54),
          title: "Do'stlar bilan",
          subtitle: "Faqat siz taklif qilgan do'stlaringiz qatnasha oladi",
        ),
        _choiceRow(
          onTap: () => setState(() => _isPublic = true),
          tile: WBIconTile(icon: Icons.public_rounded, tone: WBTone.green, size: 54),
          title: 'Ommaviy',
          subtitle: "Istalgan o'yinchi o'zi qo'shilishi mumkin",
        ),
      ],
    );
  }

  Widget _formatStep() {
    return _question(
      title: 'Qanday format?',
      body: "Har bir o'yinchi o'zi uchun kurashadimi, yoki juftlikda o'ynaydimi?",
      answers: [
        _choiceRow(
          onTap: () => setState(() => _isTeam = false),
          tile: WBIconTile(icon: Icons.person_rounded, tone: WBTone.orange, size: 54),
          title: 'Yakka · 1v1',
          subtitle: "Har bir o'yinchi yolg'iz o'ynaydi",
        ),
        _choiceRow(
          onTap: () => setState(() => _isTeam = true),
          tile: WBIconTile(icon: Icons.groups_rounded, tone: WBTone.indigo, size: 54),
          title: 'Jamoaviy · 2v2',
          subtitle: "Har bir o'rinni ikki do'stingiz birga egallaydi",
        ),
      ],
    );
  }

  Widget _choiceRow({
    required VoidCallback onTap,
    required Widget tile,
    required String title,
    String? subtitle,
    Color? subtitleColor,
  }) {
    return WBCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 13, 10, 13),
      child: Row(
        children: [
          tile,
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: WBText.grotesk(size: 18, weight: FontWeight.w700, color: WBColors.text)),
                if (subtitle != null)
                  Text(
                    subtitle,
                    style: WBText.grotesk(
                      size: 13.5,
                      height: 1.3,
                      color: subtitleColor ?? WBColors.textA(.72),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Icon(Icons.chevron_right_rounded, size: 26, color: WBColors.textA(.5)),
        ],
      ),
    );
  }

  Widget _sizeStep() {
    final isPublic = _isPublic ?? false;
    final isTeam = _isTeam ?? false;
    return _question(
      title: isTeam ? "Nechta jamoa bo'lsin?" : "Necha kishilik bo'lsin?",
      body: isPublic
          ? "O'lchamni tanlang — to'lgach turnir avtomatik boshlanadi."
          : isTeam
              ? "O'lchamni tanlang — keyingi qadamda shuncha juft do'stingizni taklif qilasiz."
              : "O'lchamni tanlang — keyingi qadamda shuncha do'stingizni taklif qilasiz.",
      answers: [for (final option in _sizes) _sizeRow(option, isPublic, isTeam)],
    );
  }

  Widget _sizeRow(int option, bool isPublic, bool isTeam) {
    final needed = isTeam ? option * 2 : option;
    final enoughFriends = isPublic || widget.friends.length >= needed;
    return _choiceRow(
      onTap: () => setState(() => _size = option),
      tile: WBTile(
        tone: WBTone.yellow,
        size: 54,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: WholeWords(
            child: Text(
              '1/$option',
              style: WBText.grotesk(size: 18, weight: FontWeight.w700, height: 1, color: WBTone.yellow.ink),
            ),
          ),
        ),
      ),
      title: isTeam ? '$option jamoa' : '$option kishi',
      subtitle:
          enoughFriends ? null : "Kamida $needed ta do'st kerak — hozir ${widget.friends.length} ta bor",
      subtitleColor: WBTone.orange.text,
    );
  }

  /// The public-tournament path's last step — no friends to pick, just a
  /// confirmation, since anyone self-joins later from the browse screen.
  Widget _publicConfirmStep(int size) {
    final tone = WBTone.yellow;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 22, 18, 20),
            children: [
              WBCard(
                tone: tone,
                solid: true,
                radius: 26,
                padding: const EdgeInsets.fromLTRB(20, 26, 20, 24),
                child: Column(
                  children: [
                    Transform.rotate(
                      angle: -.07,
                      child: WBIconTile(icon: Icons.emoji_events_rounded, tone: WBTone.orange, size: 96),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      'Ommaviy turnir',
                      textAlign: TextAlign.center,
                      style: WBText.title(size: 28, color: tone.ink),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      "$size kishilik turnir yaratiladi. Kimni taklif qilish shart emas — istalgan o'yinchi o'zi qo'shilishi mumkin bo'ladi.",
                      textAlign: TextAlign.center,
                      style: WBText.grotesk(
                        size: 15.5,
                        weight: FontWeight.w500,
                        height: 1.4,
                        color: tone.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        TournamentActionBar(
          children: [
            WBButton(
              label: widget.busy ? 'Yaratilmoqda…' : 'Turnir yaratish',
              loading: widget.busy,
              onTap: () => widget.onSubmit(size, const [], true),
              tone: WBTone.green,
              height: 58,
              fontSize: 18,
            ),
          ],
        ),
      ],
    );
  }

  /// Above both pickers: how many are chosen, out of how many, and the search.
  ///
  /// A short canvas has room for one line over the search and a friend or two
  /// under it. The line is whoever still needs a partner, or else the count —
  /// until there are enough, when the button takes its place ([_inviteBar]).
  Widget _pickerHead({required String count, required bool ready, String? prompt}) {
    final short = shortCanvas(context);
    final counted = !short || (!ready && _pending == null);
    final prompted = prompt != null && (!short || _pending != null);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (counted)
            Text(
              count,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: WBText.grotesk(
                size: 19,
                weight: FontWeight.w700,
                color: ready ? WBTone.green.text : WBTone.yellow.text,
              ),
            ),
          if (prompted)
            Text(
              prompt,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: WBText.grotesk(size: 13.5, height: 1.35, color: WBColors.textA(.76)),
            ),
          if (counted || prompted) const SizedBox(height: 11),
          WBSearchField(
            controller: _search,
            hint: "do'stlaringiz orasidan qidiring",
            onChanged: (value) => setState(() => _query = value),
          ),
        ],
      ),
    );
  }

  Widget _inviteBar({required bool ready, required VoidCallback onTap}) => shortCanvas(context) && !ready
      ? const SizedBox()
      : TournamentActionBar(
          children: [
            WBButton(
              label: widget.busy ? 'Yuborilmoqda…' : 'Taklif yuborish',
              loading: widget.busy,
              onTap: ready ? onTap : null,
              tone: WBTone.green,
              height: 58,
              fontSize: 18,
            ),
          ],
        );

  Widget _friendStep(int size) {
    final query = _query.trim().toLowerCase();
    final filtered =
        query.isEmpty ? widget.friends : widget.friends.where((f) => f.user.label.toLowerCase().contains(query)).toList();
    final enough = widget.friends.length >= size;
    final ready = _selected.length == size;

    return Column(
      children: [
        _pickerHead(count: '${_selected.length}/$size tanlandi', ready: ready),
        Expanded(
          child: !enough
              ? _notEnoughFriends("$size kishilik turnir uchun kamida $size ta do'st kerak")
              : filtered.isEmpty
                  ? _nobodyFound()
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                      children: [for (final friend in filtered) ...[_friendRow(friend, size), const SizedBox(height: 9)]],
                    ),
        ),
        _inviteBar(ready: ready, onTap: () => widget.onSubmit(size, _selectedUsers(), false)),
      ],
    );
  }

  /// The 2v2 picker. One tap names the first half of a team and leaves them
  /// waiting in the line above the list; the next tap gives them a partner and
  /// closes that team, which then shows as a numbered row of its own at the
  /// top — so every pair is spelled out before "Taklif yuborish" can be
  /// pressed, and a wrong pair is undone as a whole rather than one member at
  /// a time.
  Widget _teamStep(int size) {
    final query = _query.trim().toLowerCase();
    final filtered =
        query.isEmpty ? widget.friends : widget.friends.where((f) => f.user.label.toLowerCase().contains(query)).toList();
    final needed = size * 2;
    final enough = widget.friends.length >= needed;
    final ready = _teams.length == size;
    final pending = _pending;

    return Column(
      children: [
        _pickerHead(
          count: '${_teams.length}/$size jamoa tanlandi',
          ready: ready,
          prompt: pending == null
              ? "Har bir jamoa uchun ikki do'stingizni ketma-ket tanlang"
              : "${pending.label} kim bilan o'ynaydi?",
        ),
        Expanded(
          child: !enough
              ? _notEnoughFriends("$size jamoali turnir uchun kamida $needed ta do'st kerak")
              : ListView(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                  children: [
                    for (var i = 0; i < _teams.length; i++) ...[_teamRow(i + 1, _teams[i]), const SizedBox(height: 9)],
                    if (filtered.isEmpty)
                      _nobodyFound()
                    else
                      for (final friend in filtered) ...[_teamFriendRow(friend, size), const SizedBox(height: 9)],
                  ],
                ),
        ),
        _inviteBar(ready: ready, onTap: () => widget.onSubmitTeams(size, List.of(_teams))),
      ],
    );
  }

  /// Which team this friend is already on, numbered from 1 as the rows above
  /// the list are — null while they are still free to be picked.
  int? _teamIndexOf(int userId) {
    for (var i = 0; i < _teams.length; i++) {
      if (_teams[i].$1.id == userId || _teams[i].$2.id == userId) return i + 1;
    }
    return null;
  }

  Widget _teamRow(int index, (UserDto, UserDto) team) {
    final tone = WBTone.indigo;
    return WBCard(
      tone: tone,
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      child: Row(
        children: [
          LetterTile(letter: '$index', tone: tone, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${team.$1.label} + ${team.$2.label}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WBText.grotesk(size: 16, weight: FontWeight.w700),
                ),
                Text('jamoa', style: WBText.grotesk(size: 13, weight: FontWeight.w600, color: tone.text)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          WBSquareButton(
            icon: Icons.close_rounded,
            iconSize: 20,
            size: 40,
            onTap: () => setState(() => _teams.removeAt(index - 1)),
            semanticLabel: 'Jamoani olib tashlash',
          ),
        ],
      ),
    );
  }

  Widget _teamFriendRow(FriendDto friend, int size) {
    final teamIndex = _teamIndexOf(friend.user.id);
    final waiting = _pending;
    final isPending = waiting?.id == friend.user.id;
    final full = waiting == null && _teams.length >= size;
    return _pickerRow(
      friend: friend,
      selected: isPending,
      disabled: teamIndex != null || full,
      onTap: () => setState(() {
        if (isPending) {
          _pending = null;
        } else if (waiting == null) {
          _pending = friend.user;
        } else {
          _teams.add((waiting, friend.user));
          _pending = null;
        }
      }),
      trailing: teamIndex != null
          ? WBPill(label: '$teamIndex-jamoa', tone: WBTone.indigo)
          : isPending
              ? Text(
                  'juftini tanlang',
                  style: WBText.grotesk(size: 13.5, weight: FontWeight.w700, color: WBTone.indigo.text),
                )
              : _checkBox(false),
    );
  }

  List<UserDto> _selectedUsers() =>
      widget.friends.where((f) => _selected.contains(f.user.id)).map((f) => f.user).toList();

  Widget _nobodyFound() => Center(
        child: SingleChildScrollView(
          child: WBEmptyState(icon: Icons.search_off_rounded, tone: WBTone.blue, title: 'Hech kim topilmadi'),
        ),
      );

  Widget _notEnoughFriends(String requirement) => Center(
        child: SingleChildScrollView(
          child: WBEmptyState(
            icon: Icons.group_off_rounded,
            tone: WBTone.orange,
            title: "Yetarli do'stingiz yo'q",
            body: "$requirement, hozir ${widget.friends.length} ta bor.",
          ),
        ),
      );

  Widget _friendRow(FriendDto friend, int size) {
    final selected = _selected.contains(friend.user.id);
    return _pickerRow(
      friend: friend,
      selected: selected,
      disabled: !selected && _selected.length >= size,
      onTap: () => setState(() {
        if (selected) {
          _selected.remove(friend.user.id);
        } else {
          _selected.add(friend.user.id);
        }
      }),
      trailing: _checkBox(selected),
    );
  }

  /// One tappable friend, shared by both pickers — only what its trailing
  /// mark says about the tap differs between them.
  Widget _pickerRow({
    required FriendDto friend,
    required bool selected,
    required bool disabled,
    required VoidCallback onTap,
    required Widget trailing,
  }) {
    final row = WBCard(
      onTap: disabled ? null : onTap,
      tone: selected ? (_isTeam == true ? WBTone.indigo : WBTone.green) : null,
      padding: const EdgeInsets.fromLTRB(12, 10, 13, 10),
      child: Row(
        children: [
          WBAvatar.of(friend.user, size: 44),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  friend.user.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WBText.grotesk(size: 16.5, weight: FontWeight.w700),
                ),
                Text(
                  friend.status,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WBText.grotesk(
                    size: 13,
                    weight: FontWeight.w600,
                    color: friend.online ? WBTone.green.text : WBColors.textA(.7),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          trailing,
        ],
      ),
    );
    if (!disabled) return row;
    return Semantics(button: true, enabled: false, child: Opacity(opacity: .5, child: row));
  }

  Widget _checkBox(bool selected) {
    final tone = WBTone.green;
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: selected ? tone.fill : Colors.transparent,
        border: Border.all(color: selected ? tone.lip : WBColors.borderStrong, width: 2),
        borderRadius: BorderRadius.circular(9),
      ),
      alignment: Alignment.center,
      child: selected ? Icon(Icons.check_rounded, size: 20, color: tone.ink) : null,
    );
  }
}
