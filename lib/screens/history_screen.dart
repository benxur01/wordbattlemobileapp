import 'package:flutter/material.dart';

import '../api/models.dart';
import '../theme.dart';
import '../utils/match_format.dart';
import '../widgets/spinner_ring.dart';
import '../widgets/wb_card.dart';
import '../widgets/wb_empty_state.dart';
import '../widgets/wb_header.dart';
import '../widgets/wb_tiles.dart';
import '../widgets/whole_words.dart';

/// Finished duels, newest first. The server decides every value shown here —
/// who the opponent was, who won, what the rating did — so the screen only
/// turns the wire codes into Uzbek and lays them out.
///
/// Deliberately list-only: the server also serves each match's full chain
/// (`GET /api/matches/{id}`), but a replay view needs its own screen, its own
/// loading state and its own navigation, and none of that earns its place until
/// there is something to do with a replay.
class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key, required this.matches, required this.onBack});

  /// Null while the request is in flight.
  final List<MatchSummaryDto>? matches;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final data = matches;

    return Column(
      children: [
        WBScreenHeader(
          onBack: onBack,
          title: 'Janglar tarixi',
          subtitle: [Text('OXIRGI JANGLAR', style: WBText.caps(size: 11))],
          // Wins out of the battles actually listed — a record for this page,
          // not the lifetime one the profile already shows. A player with no
          // battles is told so by the empty state; a green "0/0" beside it
          // would only rub it in.
          trailing: data != null && data.isEmpty
              ? null
              : WBPill(
                  label: data == null ? '…' : '${data.where((m) => m.won).length}/${data.length}',
                  tone: WBTone.green,
                  size: 13.5,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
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
                      child: WBEmptyState(
                        icon: Icons.history_rounded,
                        tone: WBTone.blue,
                        title: 'Hali jang qilmagansiz',
                        body: "Birinchi jangdan keyin har bir zanjir, raqib va reyting o'zgarishi shu "
                            "yerda saqlanadi",
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
                      children: [
                        for (final match in data) ...[_row(match), const SizedBox(height: 10)],
                      ],
                    ),
        ),
      ],
    );
  }

  Widget _row(MatchSummaryDto match) {
    final tone = match.won ? WBTone.green : WBTone.red;

    return WBCard(
      padding: const EdgeInsets.fromLTRB(13, 12, 14, 12),
      child: Column(
        children: [
          Row(
            children: [
              // In the colour the opponent has on every other list.
              WBAvatar.of(match.opponent),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  match.opponent.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WBText.grotesk(size: 16, weight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 10),
              // Printing "+0" for a duel that does not move the rating would
              // read as a bug, so the slot says why it is empty — the same call
              // the win screen makes.
              if (match.rated)
                Text(
                  '${match.delta >= 0 ? '+' : ''}${match.delta}',
                  style: WBText.mono(size: 18, weight: FontWeight.w700, color: tone.text),
                )
              else
                ConstrainedBox(
                  // One line, or two on a phone set to large type: the name
                  // beside it needs room as well.
                  constraints: const BoxConstraints(maxWidth: 190),
                  child: Text(
                    match.botOpponent ? 'Mashq jangi · reytingsiz' : 'Reytingsiz jang',
                    textAlign: TextAlign.end,
                    style: WBText.grotesk(size: 11.5, weight: FontWeight.w500, color: WBColors.textA(.62)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 11),
          Row(
            children: [
              // Short on purpose: with the longest end reason and a battle old
              // enough to carry its year, "Mag'lubiyat" pushed the line past
              // the card and it ellipsised. Where even this is too much, the
              // reason takes a second line.
              WBPill(
                label: match.won ? 'Yutdi' : 'Yutqazdi',
                tone: tone,
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: WholeWords(
                  child: Text(
                    '${MatchFormat.endReason(match.endReason)} · ${match.chainLength} zanjir',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: WBText.grotesk(size: 12.5, weight: FontWeight.w500, color: WBColors.textA(.62)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                MatchFormat.dateLabel(match.finishedAt),
                style: WBText.grotesk(size: 12.5, weight: FontWeight.w500, color: WBColors.textA(.62)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
