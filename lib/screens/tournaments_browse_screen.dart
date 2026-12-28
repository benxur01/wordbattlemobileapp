import 'package:flutter/material.dart';

import '../api/tournament_models.dart';
import '../theme.dart';
import '../widgets/primary_button.dart';
import '../widgets/tournament_parts.dart';
import '../widgets/wb_card.dart';
import '../widgets/wb_controls.dart';
import '../widgets/wb_empty_state.dart';
import '../widgets/wb_header.dart';
import '../widgets/wb_tiles.dart';
import '../widgets/whole_words.dart';

/// The lobby's "Barchasini ko'rish": every tournament worth discovering,
/// paginated — every `open` one a stranger may still self-join, and every
/// tournament already live or finished, open to spectate either way. Never
/// shows an `open` + private row; those are still waiting on their
/// organizer's own friends, which `TournamentService#browse` already leaves
/// out of what it sends down — along with every private one that this player
/// has no part in.
class TournamentsBrowseScreen extends StatelessWidget {
  const TournamentsBrowseScreen({
    super.key,
    required this.tournaments,
    required this.loading,
    required this.loadingMore,
    required this.busy,
    required this.meRating,
    required this.onBack,
    required this.onRefresh,
    required this.onLoadMore,
    required this.onSpectate,
    required this.onJoin,
  });

  final List<TournamentSummary> tournaments;

  /// True only while the very first page is loading — the rest of the list
  /// stays on screen while a later page loads instead of flashing a spinner.
  final bool loading;

  /// True while a further page is on its way.
  final bool loadingMore;

  /// True while a join is in flight — every row's "Qo'shilish" is disabled
  /// together, the same single flag every other screen in the app gates its
  /// own busy button on.
  final bool busy;

  /// This player's own rating, so a global tournament's floor can be shown
  /// ahead of the server's own refusal. Null only in the moment before the
  /// first profile load.
  final int? meRating;

  final VoidCallback onBack;
  final VoidCallback onRefresh;

  /// Null once there is no further page to ask for, or while one is already
  /// loading — the row that fires this hides itself behind that null rather
  /// than drawing disabled.
  final VoidCallback? onLoadMore;

  final void Function(int tournamentId) onSpectate;
  final void Function(int tournamentId) onJoin;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _header(),
        Expanded(child: _body()),
      ],
    );
  }

  Widget _header() {
    return WBScreenHeader(
      onBack: onBack,
      title: 'Turnirlar',
      trailing: WBSquareButton(
        icon: Icons.refresh_rounded,
        iconSize: 22,
        onTap: onRefresh,
        semanticLabel: 'Yangilash',
      ),
    );
  }

  Widget _body() {
    if (tournaments.isEmpty) {
      if (loading) return TournamentLoading();
      return Center(
        child: SingleChildScrollView(
          child: WBEmptyState(
            icon: Icons.emoji_events_rounded,
            tone: WBTone.yellow,
            title: "Hozircha ko'radigan turnir yo'q",
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      children: [
        for (final t in tournaments) ...[_row(t), const SizedBox(height: 11)],
        if (onLoadMore != null || loadingMore)
          WBButton.quiet(
            label: "Yana ko'rsatish",
            loading: loadingMore,
            onTap: onLoadMore,
            tone: WBTone.blue,
            height: 52,
          ),
      ],
    );
  }

  Widget _row(TournamentSummary t) {
    final (kind, tone) = _kind(t);
    final live = t.status == 'in_progress';
    return WBCard(
      padding: const EdgeInsets.fromLTRB(13, 13, 13, 14),
      child: Row(
        children: [
          WBIconTile(icon: Icons.emoji_events_rounded, tone: tone, size: 50),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                WholeWords(
                  child: Text(
                    t.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: WBText.grotesk(size: 17, weight: FontWeight.w700, height: 1.2),
                  ),
                ),
                const SizedBox(height: 5),
                Wrap(
                  spacing: 6,
                  runSpacing: 5,
                  children: [
                    WBPill(label: kind, tone: tone),
                    // A 2v2 bracket, marked so it is never mistaken for a 1v1
                    // row nobody can join — see [_action] for why it has no
                    // "Qo'shilish" of its own.
                    if (t.isTeam) WBPill(label: '2v2', tone: WBTone.indigo),
                  ],
                ),
                const SizedBox(height: 7),
                Row(
                  children: [
                    if (live) ...[
                      Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(color: WBTone.green.text, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        '${t.statusLabel} · ${t.acceptedCount}/${t.size}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WBText.grotesk(
                          size: 14,
                          weight: FontWeight.w600,
                          color: live ? WBTone.green.text : WBColors.textA(.72),
                        ),
                      ),
                    ),
                  ],
                ),
                if (t.status == 'open' && t.size > 0) ...[
                  const SizedBox(height: 7),
                  WBProgressBar(value: t.acceptedCount / t.size, tone: tone, height: 10),
                ],
              ],
            ),
          ),
          ..._action(t),
        ],
      ),
    );
  }

  (String, WBTone) _kind(TournamentSummary tournament) => tournament.kind == 'global'
      ? ('Global', WBTone.yellow)
      : tournament.isPublic
          ? ('Ommaviy', WBTone.green)
          : tournament.kind == 'admin'
              ? ('Admin', WBTone.purple)
              : ("Do'stlar", WBTone.blue);

  /// "Kirish" to spectate a live or finished bracket; "Qo'shilish" to
  /// self-join an open public/global one, greyed with the rating floor
  /// itself as its label when this player falls short of it — never a raw
  /// error after the tap for a case the row could already see coming. A team
  /// bracket offers neither while it is open: its seats take two people the
  /// organizer names themselves, so there is nothing here for a stranger to
  /// tap — see [TournamentSummary.isJoinable].
  List<Widget> _action(TournamentSummary t) {
    const gap = SizedBox(width: 11);
    if (t.status == 'in_progress' || t.status == 'completed') {
      return [
        gap,
        WBButton.quiet(
          label: 'Kirish',
          onTap: () => onSpectate(t.id),
          tone: WBTone.blue,
          width: null,
          height: 46,
          radius: 14,
          fontSize: 15,
          padding: const EdgeInsets.symmetric(horizontal: 15),
        ),
      ];
    }
    if (t.status != 'open' || !t.isJoinable) return const [];

    final floor = t.minRating;
    final ratingTooLow = t.isGlobal && floor != null && meRating != null && meRating! < floor;
    if (ratingTooLow) {
      return [
        gap,
        Semantics(
          button: true,
          enabled: false,
          child: Container(
            width: 104,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
            decoration: BoxDecoration(color: WBColors.bgPressed, borderRadius: BorderRadius.circular(14)),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                "Kamida ${_formatRating(floor)}\nreyting kerak",
                textAlign: TextAlign.center,
                style: WBText.grotesk(
                  size: 13,
                  weight: FontWeight.w600,
                  height: 1.25,
                  color: WBColors.textA(.72),
                ),
              ),
            ),
          ),
        ),
      ];
    }
    return [
      gap,
      WBButton(
        label: busy ? 'Yuborilmoqda…' : "Qo'shilish",
        onTap: busy ? null : () => onJoin(t.id),
        tone: WBTone.green,
        width: 104,
        height: 46,
        radius: 14,
        fontSize: 15,
        padding: const EdgeInsets.symmetric(horizontal: 9),
      ),
    ];
  }

  String _formatRating(double value) => value % 1 == 0 ? value.toInt().toString() : value.toStringAsFixed(1);
}
