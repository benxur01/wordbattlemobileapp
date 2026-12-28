import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../api/api_config.dart';
import '../api/models.dart';
import '../api/tournament_models.dart';
import '../theme.dart';
import '../utils/match_format.dart';
import '../widgets/tournament_parts.dart';
import '../widgets/wb_card.dart';
import '../widgets/wb_empty_state.dart';
import '../widgets/wb_header.dart';
import '../widgets/wb_tiles.dart';
import '../widgets/whole_words.dart';

/// The live bracket: every round, every match, decided/live/pending/champion —
/// drawn as two mirrored halves that each play down to a finalist, meeting in
/// a Final/Champion column at the horizontal centre. Read-only for everyone,
/// participant or spectator alike: nothing on this screen assumes the viewer
/// is playing in it, because nothing here is interactive beyond scrolling and
/// going back.
///
/// The split is a pure rendering choice, not a server one: {@code
/// TournamentService.start} already lays a round's matches out so that the
/// first half of its slots (by slot number) feeds the left side of the next
/// round and the second half feeds the right — the ordinary shape of a
/// recursively-reseeded single-elimination tree — so this screen only ever
/// needs to bisect each round's match list down the middle.
class TournamentBracketScreen extends StatefulWidget {
  const TournamentBracketScreen({
    super.key,
    required this.detail,
    required this.onBack,
    required this.meId,
    required this.onCancel,
    this.hidden = false,
    this.cancelled = false,
  });

  /// Null while the detail is still loading, and for good if it is [hidden] or
  /// was [cancelled] before it had loaded.
  final TournamentDetail? detail;

  /// The server has no such tournament for this player: a private one they are
  /// not invited to, or one that was never there. It does not say which.
  final bool hidden;

  /// It has been called off since [detail] was read, which may not say so yet.
  final bool cancelled;
  final VoidCallback onBack;

  /// The signed-in player's own id — compared against `detail.organizer.id`
  /// to decide whether the cancel button below belongs to this viewer.
  final int? meId;

  /// Calls the tournament off for good. Null for a spectator or a
  /// participant who isn't its organizer — the cancel button never shows
  /// without it.
  final VoidCallback? onCancel;

  @override
  State<TournamentBracketScreen> createState() => _TournamentBracketScreenState();
}

class _TournamentBracketScreenState extends State<TournamentBracketScreen> {
  /// How much larger than drawn the player has set their type. The draw is laid
  /// out in fixed boxes, so they grow with what is written in them — across by
  /// no more than half, or a single match would fill the screen.
  double get _type => MediaQuery.textScalerOf(context).scale(10) / 10;
  double get _across => math.min(_type, 1.5);

  double get _matchWidth => 158 * _across;
  // Tall enough for two player rows (avatar + name, each 24dp with its own
  // padding) inside the card's border and padding: short of that a real
  // two-line card is clipped by a few pixels, invisible until real match
  // content is rendered. A 2v2 bracket stacks a second name under each side,
  // so both its card and the gap below it grow by that extra line.
  double get _matchHeight => (_isTeam ? 100 : 76) * _type;
  double get _rowPitch => (_isTeam ? 118 : 94) * _type;
  static const _connectorWidth = 30.0;
  double get _colLabelHeight => 38 * _type;
  double get _centerWidth => 176 * _across;
  double get _championHeight => 134 * _type;
  static const _championGap = 22.0;

  final ScrollController _hScroll = ScrollController();
  bool _centeredOnFinal = false;

  @override
  void initState() {
    super.initState();
    _maybeCenterOnFinal();
  }

  @override
  void didUpdateWidget(covariant TournamentBracketScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _maybeCenterOnFinal();
  }

  @override
  void dispose() {
    _hScroll.dispose();
    super.dispose();
  }

  /// Centres the horizontal scroll on the Final/Champion column the first
  /// moment there is a bracket to show, rather than leaving a wide 32-player
  /// draw sitting at its far-left edge.
  ///
  /// Every column this screen draws is mirrored around that column, so the
  /// midpoint of the whole scrollable width is always exactly its midpoint
  /// too — centring the content is centring on it, with no column widths to
  /// add up by hand.
  void _maybeCenterOnFinal() {
    if (_centeredOnFinal) return;
    final rounds = widget.detail?.rounds;
    if (rounds == null || rounds.isEmpty || rounds.first.matches.isEmpty) return;
    _centeredOnFinal = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_hScroll.hasClients) return;
      _hScroll.jumpTo(_hScroll.position.maxScrollExtent / 2);
    });
  }

  bool get _isTeam => widget.detail?.isTeam ?? false;

  bool get _calledOff => widget.cancelled || (widget.detail?.isCancelled ?? false);

  /// Only the tournament's own organizer, and only while it is still live —
  /// a spectator or an ordinary participant never sees this, whatever
  /// [widget.onCancel] is wired to.
  bool get _cancellable {
    final d = widget.detail;
    return d != null &&
        widget.onCancel != null &&
        widget.meId != null &&
        d.organizer?.id == widget.meId &&
        d.status == 'in_progress' &&
        !_calledOff;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _header(),
        if (!widget.hidden && !_calledOff) _hint(),
        Expanded(
          child: widget.hidden
              ? _notForThem()
              : _calledOff
                  ? _over()
                  : _bracket(),
        ),
        if (_cancellable)
          TournamentActionBar(
            children: [TournamentCancelSection(label: 'Bekor qilish', onCancel: widget.onCancel)],
          ),
      ],
    );
  }

  Widget _header() {
    final d = widget.detail;
    return WBScreenHeader(
      onBack: widget.onBack,
      title: d?.name ?? 'Turnir',
      subtitle: [
        if (d != null) TournamentMeta(_subtitle(d)),
        if (d?.organizer != null)
          TournamentMeta("${d!.organizer!.label} tashkil qilgan", color: WBColors.textA(.7)),
      ],
      trailing: WBSquareButton(
        icon: Icons.ios_share,
        iconSize: 20,
        onTap: d == null || _calledOff ? null : () => _share(d),
        semanticLabel: 'Ulashish',
      ),
    );
  }

  /// The link's host comes from `WB_LINK_HOST` — see [ApiConfig.linkHost].
  void _share(TournamentDetail d) {
    SharePlus.instance.share(
      ShareParams(text: ApiConfig.tournamentInvitation(d.id, d.name, openToAll: d.openToAll)),
    );
  }

  String _subtitle(TournamentDetail d) {
    final entrants = d.isTeam ? '${d.size} JAMOA' : "${d.size} O'YINCHI";
    if (_calledOff) return '$entrants · BEKOR QILINDI';
    if (d.isCompleted) return '$entrants · YAKUNLANDI';
    final label = tournamentRoundLabel(d.currentRound.round, d.totalRounds);
    return '$entrants · $label BOSQICHI';
  }

  Widget _hint() => Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 6),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (widget.detail?.status == 'in_progress') ...[const _LivePill(), const SizedBox(width: 10)],
            Flexible(
              child: Text(
                "↔ Bracketni ko'rish uchun suring",
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: WBText.grotesk(size: 13.5, weight: FontWeight.w500, color: WBColors.textA(.7)),
              ),
            ),
          ],
        ),
      );

  /// Where a shared link leads somebody it was not meant for.
  Widget _notForThem() => Center(
        child: SingleChildScrollView(
          child: WBEmptyState(
            icon: Icons.lock_rounded,
            tone: WBTone.yellow,
            title: "Bu turnir sizga ko'rinmaydi",
            body: "U yopiq bo'lishi yoki endi mavjud bo'lmasligi mumkin. Yopiq turnirni faqat taklif qilinganlar "
                "ko'radi — tashkilotchidan sizni taklif qilishini so'rang.",
          ),
        ),
      );

  /// What is left of a tournament that was called off. Its bracket is not shown:
  /// the matches in it still wait for players and a deadline, and nobody will be
  /// asked to play them.
  Widget _over() => Center(
        child: SingleChildScrollView(
          child: WBEmptyState(
            icon: Icons.event_busy_rounded,
            tone: WBTone.red,
            title: 'Turnir bekor qilindi',
            body: "U to'xtatilgan va endi davom etmaydi. Boshqa turnirlarni bosh sahifadan topasiz.",
          ),
        ),
      );

  Widget _bracket() {
    final d = widget.detail;
    if (d == null) return TournamentLoading();
    if (d.rounds.isEmpty || d.rounds.first.matches.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          child: WBEmptyState(
            icon: Icons.account_tree_rounded,
            tone: WBTone.yellow,
            title: "Bracket hali tayyor emas",
          ),
        ),
      );
    }

    // Every round before the final splits cleanly in half by slot — the first
    // half of a round's matches (in slot order) always feeds the left side of
    // the next round, the second half the right, all the way down to the two
    // single matches that produce the two finalists. See the class note.
    final sideRounds = d.totalRounds - 1;
    final leftRounds = <TournamentRound>[];
    final rightRounds = <TournamentRound>[];
    for (var r = 0; r < sideRounds; r++) {
      final round = d.rounds[r];
      final half = round.matches.length ~/ 2;
      leftRounds.add(TournamentRound(round: round.round, matches: round.matches.sublist(0, half)));
      rightRounds.add(TournamentRound(round: round.round, matches: round.matches.sublist(half)));
    }
    final finalRound = d.rounds[sideRounds];

    // A shape function of match counts alone, so the same centres apply to
    // either side — the tree is symmetric.
    final sideCenters = _centersByRound(leftRounds);
    final bodyHeight = (leftRounds.first.matches.length - 1) * _rowPitch + _matchHeight;
    final finalCenter = bodyHeight / 2;
    final championBottom = finalCenter + _matchHeight / 2 + _championGap + _championHeight;
    final centerBodyHeight = math.max(bodyHeight, championBottom);

    return Stack(
      children: [
        LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 22),
                  child: SingleChildScrollView(
                    controller: _hScroll,
                    scrollDirection: Axis.horizontal,
                    // Inside the scroll, so the draw runs off the screen's own
                    // edge instead of being cut short of it.
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var r = 0; r < sideRounds; r++) ...[
                            _column(leftRounds[r], sideCenters[r], bodyHeight, d.totalRounds),
                            _connector(
                              childCenters: sideCenters[r],
                              parentCenters: r + 1 < sideCenters.length ? sideCenters[r + 1] : [finalCenter],
                              decided: leftRounds[r].matches.map((m) => m.isDone).toList(),
                              bodyHeight: bodyHeight,
                            ),
                          ],
                          _finalColumn(d, finalRound, finalCenter, centerBodyHeight),
                          for (var r = sideRounds - 1; r >= 0; r--) ...[
                            Transform.flip(
                              flipX: true,
                              child: _connector(
                                childCenters: sideCenters[r],
                                parentCenters: r + 1 < sideCenters.length ? sideCenters[r + 1] : [finalCenter],
                                decided: rightRounds[r].matches.map((m) => m.isDone).toList(),
                                bodyHeight: bodyHeight,
                              ),
                            ),
                            _column(rightRounds[r], sideCenters[r], bodyHeight, d.totalRounds),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          bottom: 22,
          width: 26,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerRight,
                  end: Alignment.centerLeft,
                  colors: [WBColors.bg.withValues(alpha: 0), WBColors.bg],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: 0,
          right: 0,
          bottom: 22,
          width: 26,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [WBColors.bg.withValues(alpha: 0), WBColors.bg],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Round-1 match centres (within one side) are evenly spaced; every later
  /// round's centre is the midpoint of the pair of matches that feed it — the
  /// same maths whichever side it is run on, since it depends only on how
  /// many matches each round has.
  List<List<double>> _centersByRound(List<TournamentRound> sideRounds) {
    final round1Count = sideRounds.first.matches.length;
    var previous = List.generate(round1Count, (i) => i * _rowPitch + _matchHeight / 2);
    final result = [previous];
    for (var r = 1; r < sideRounds.length; r++) {
      final next = <double>[];
      for (var i = 0; i * 2 + 1 < previous.length; i++) {
        next.add((previous[i * 2] + previous[i * 2 + 1]) / 2);
      }
      result.add(next);
      previous = next;
    }
    return result;
  }

  Widget _column(TournamentRound round, List<double> centers, double bodyHeight, int totalRounds) {
    return SizedBox(
      width: _matchWidth,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            height: _colLabelHeight,
            child: Center(
              child: Text(
                tournamentRoundLabel(round.round, totalRounds),
                style: WBText.caps(size: 12.5, color: WBColors.textA(.72)),
              ),
            ),
          ),
          SizedBox(
            width: _matchWidth,
            height: bodyHeight,
            child: Stack(
              // The first match's "JONLI" reaches a little over the top.
              clipBehavior: Clip.none,
              children: [
                for (var i = 0; i < round.matches.length; i++)
                  Positioned(
                    top: centers[i] - _matchHeight / 2,
                    left: 0,
                    width: _matchWidth,
                    height: _matchHeight,
                    child: _matchCard(round.matches[i]),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _matchCard(TournamentMatchView match) {
    final live = WBTone.green;
    final card = Container(
      decoration: BoxDecoration(
        color: WBColors.bgSurface,
        border: Border.all(color: match.isLive ? live.fill : WBColors.border, width: 2),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Expanded(child: _playerRow(match, match.playerOne, match.playerOnePartner)),
          Container(height: 2, color: WBColors.border),
          Expanded(child: _playerRow(match, match.playerTwo, match.playerTwoPartner)),
        ],
      ),
    );
    final deadline = match.deadline;
    final note = match.isLive
        ? const _LivePill(size: 10.5)
        : match.isDone && match.walkover
            ? _MatchNote("o'yinsiz", tone: WBTone.orange)
            : match.status == 'ready' && deadline != null
                ? _MatchNote(MatchFormat.deadline(deadline), tone: WBTone.yellow)
                : null;
    if (note == null) return card;

    // Over the card's own top edge, where it takes no room from the match
    // above or below.
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(child: card),
        Positioned(
          top: -10 * _type,
          left: 12,
          right: 12,
          child: Align(
            alignment: Alignment.centerRight,
            child: FittedBox(fit: BoxFit.scaleDown, child: note),
          ),
        ),
      ],
    );
  }

  /// One side of a match — a lone player, or, in a 2v2 bracket, the pair that
  /// plays as one seat, stacked under a single avatar.
  Widget _playerRow(TournamentMatchView match, UserDto? player, UserDto? partner) {
    if (player == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9),
        child: Row(
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: WBColors.border, width: 2),
              ),
              alignment: Alignment.center,
              // In place of a letter of an avatar, which does not grow either.
              child: Text(
                '?',
                textScaler: TextScaler.noScaling,
                style: WBText.grotesk(size: 12.5, weight: FontWeight.w700, height: 1, color: WBColors.textA(.6)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Kutilmoqda',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: WBText.grotesk(size: 12.5, weight: FontWeight.w500, color: WBColors.textA(.62)),
              ),
            ),
          ],
        ),
      );
    }

    final won = match.isDone && match.wonBy(player);
    final lost = match.isDone && !won;
    final name = WBText.grotesk(
      size: partner == null ? 13.5 : 12.5,
      weight: lost ? FontWeight.w500 : FontWeight.w700,
      height: 1.25,
      color: lost ? WBColors.textA(.62) : WBColors.text,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9),
      child: Row(
        children: [
          Opacity(opacity: lost ? .55 : 1, child: WBAvatar.of(player, size: 24)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(player.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: name),
                if (partner != null)
                  Text('+ ${partner.label}', maxLines: 1, overflow: TextOverflow.ellipsis, style: name),
              ],
            ),
          ),
          if (won) ...[
            const SizedBox(width: 4),
            Icon(Icons.check_circle_rounded, size: 18, color: WBTone.green.text),
          ],
        ],
      ),
    );
  }

  Widget _connector({
    required List<double> childCenters,
    required List<double> parentCenters,
    required List<bool> decided,
    required double bodyHeight,
  }) {
    return SizedBox(
      width: _connectorWidth,
      height: _colLabelHeight + bodyHeight,
      child: Padding(
        padding: EdgeInsets.only(top: _colLabelHeight),
        child: CustomPaint(
          size: Size(_connectorWidth, bodyHeight),
          painter: _BracketConnectorPainter(
            childCenters: childCenters,
            parentCenters: parentCenters,
            decided: decided,
            walked: WBTone.yellow.fill,
            pending: WBColors.border,
          ),
        ),
      ),
    );
  }

  /// The centre column: the Final match, at the same row every side's own
  /// final plays on, and the Champion slot below it.
  Widget _finalColumn(TournamentDetail d, TournamentRound finalRound, double center, double bodyHeight) {
    final finalMatch = finalRound.matches.isEmpty ? null : finalRound.matches[0];
    return SizedBox(
      width: _centerWidth,
      child: Column(
        children: [
          SizedBox(
            height: _colLabelHeight,
            child: Center(
              child: Text('FINAL', style: WBText.caps(size: 14, color: WBTone.yellow.text)),
            ),
          ),
          SizedBox(
            width: _centerWidth,
            height: bodyHeight,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                if (finalMatch != null)
                  Positioned(
                    top: center - _matchHeight / 2,
                    left: 0,
                    width: _centerWidth,
                    height: _matchHeight,
                    child: _matchCard(finalMatch),
                  ),
                Positioned(
                  top: center + _matchHeight / 2 + _championGap,
                  left: 0,
                  width: _centerWidth,
                  height: _championHeight,
                  child: _championBox(d.champion, d.championPartner, nobody: d.endedWithoutWinner),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// [nobody] tells a final that has been left without a winner from one still
  /// to be played.
  Widget _championBox(UserDto? champion, UserDto? championPartner, {required bool nobody}) {
    final label = champion == null
        ? (nobody ? "G'olib aniqlanmadi" : 'ANIQLANMAGAN')
        : championPartner == null
            ? champion.label.toUpperCase()
            : '${champion.label.toUpperCase()} + ${championPartner.label.toUpperCase()}';
    final tone = WBTone.yellow;
    // Only an outline of the place until there is somebody to stand on it.
    final known = champion != null;
    final ink = known ? tone.ink : tone.text;
    final name = Text(
      label,
      maxLines: championPartner == null && !nobody ? 1 : 2,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: WBText.grotesk(size: 14.5, weight: FontWeight.w700, height: 1.2, color: ink),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: known ? tone.fill : tone.tint,
        border: known
            ? Border(bottom: BorderSide(color: tone.lip, width: 5))
            : Border.all(color: tone.edge, width: 2),
        borderRadius: BorderRadius.circular(20),
      ),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.emoji_events_rounded, size: 46, color: ink),
          const SizedBox(height: 3),
          if (known) name else WholeWords(child: name),
          Text(
            champion == null
                ? (nobody ? 'turnir yakunlandi' : 'final tugagach')
                : championPartner == null
                    ? "turnir g'olibi"
                    : "g'olib jamoa",
            textAlign: TextAlign.center,
            style: WBText.grotesk(size: 12.5, weight: FontWeight.w600, height: 1.3, color: ink),
          ),
        ],
      ),
    );
  }
}

/// "JONLI", on whatever is being played right now. Both its colours are the same
/// in either palette, so it may be built `const`.
class _LivePill extends StatelessWidget {
  const _LivePill({this.size = 12});

  final double size;

  @override
  Widget build(BuildContext context) {
    final tone = WBTone.green;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: size * .75, vertical: size * .28),
      decoration: BoxDecoration(color: tone.fill, borderRadius: BorderRadius.circular(99)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: size * .6,
            height: size * .6,
            decoration: BoxDecoration(color: tone.ink, shape: BoxShape.circle),
          ),
          SizedBox(width: size * .42),
          Text('JONLI', style: WBText.caps(size: size, color: tone.ink)),
        ],
      ),
    );
  }
}

/// What there is to know of a match besides who plays it: until when it waits,
/// or that nobody had to.
class _MatchNote extends StatelessWidget {
  const _MatchNote(this.label, {required this.tone});

  final String label;
  final WBTone tone;

  @override
  Widget build(BuildContext context) => WBPill(
        label: label,
        tone: tone,
        size: 10.5,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      );
}

/// Draws the elbow connectors between one round's match centres and the next
/// round's — a solid line in the tournament's colour once the feeding match is
/// decided, a dashed grey one while that stretch of the path has not been
/// walked yet. Used unmirrored for the left half, and wrapped in
/// `Transform.flip(flipX: true)` for the right half — a mirror image of the
/// same shape rather than a second painter.
class _BracketConnectorPainter extends CustomPainter {
  _BracketConnectorPainter({
    required this.childCenters,
    required this.parentCenters,
    required this.decided,
    required this.walked,
    required this.pending,
  });

  final List<double> childCenters;
  final List<double> parentCenters;
  final List<bool> decided;
  final Color walked;
  final Color pending;

  static const _elbowX = 15.0;

  @override
  void paint(Canvas canvas, Size size) {
    final solid = Paint()
      ..color = walked
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 3;
    final dashed = Paint()
      ..color = pending
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;

    for (var i = 0; i < parentCenters.length; i++) {
      final parentY = parentCenters[i];
      for (final childIndex in [i * 2, i * 2 + 1]) {
        if (childIndex >= childCenters.length) continue;
        final childY = childCenters[childIndex];
        final path = Path()..moveTo(0, childY);
        if ((childY - parentY).abs() < 0.5) {
          path.lineTo(size.width, parentY);
        } else {
          path
            ..lineTo(_elbowX, childY)
            ..lineTo(_elbowX, parentY)
            ..lineTo(size.width, parentY);
        }
        final isDecided = childIndex < decided.length && decided[childIndex];
        _drawPath(canvas, path, isDecided ? solid : dashed, dashed: !isDecided);
      }
    }
  }

  void _drawPath(Canvas canvas, Path path, Paint paint, {required bool dashed}) {
    if (!dashed) {
      canvas.drawPath(path, paint);
      return;
    }
    const dashLength = 5.0;
    const gapLength = 4.0;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = (distance + dashLength).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance = next + gapLength;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BracketConnectorPainter oldDelegate) =>
      oldDelegate.childCenters != childCenters ||
      oldDelegate.parentCenters != parentCenters ||
      oldDelegate.decided != decided ||
      oldDelegate.walked != walked ||
      oldDelegate.pending != pending;
}
