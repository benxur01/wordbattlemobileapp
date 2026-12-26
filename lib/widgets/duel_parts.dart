import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';
import 'app_canvas.dart';
import 'duel_chat_shell.dart';
import 'flame_badge.dart';
import 'player_actions.dart';
import 'primary_button.dart';
import 'progress_ring.dart';
import 'reaction_picker_dock.dart';
import 'wb_card.dart';
import 'wb_controls.dart';
import 'wb_header.dart';
import 'wb_tiles.dart';

// The pieces the four duel boards are put together from: 1v1 and 2v2, played
// and watched. Kept in one place so a board reads the same whoever is on it.

/// Whether the keyboard is up. It is for most of a duel, and it leaves the
/// board little more than half the screen, so the header draws itself smaller
/// then and hands the height to the chain.
bool _cramped(BuildContext context) => MediaQuery.viewInsetsOf(context).bottom > 0;

/// How long the header takes to do so. None at all on a short canvas: with the
/// chat open too, its room is needed the moment the keyboard is up.
Duration _resize(BuildContext context) =>
    reducedMotion(context) || shortCanvas(context) ? Duration.zero : const Duration(milliseconds: 200);

/// The top of a board: the clock between the two sides, in a frame the colour of
/// whoever has the turn, with their turn spelled out along its bottom edge.
///
/// Whose turn it is is the one thing a player has to know without reading, so
/// the whole frame changes hands with it — blue for the player, [tone] of the
/// other side for theirs, red for the last seconds of anybody's.
class DuelHeader extends StatefulWidget {
  const DuelHeader({
    super.key,
    required this.tone,
    required this.clock,
    required this.turnSeconds,
    required this.turnLabel,
    required this.left,
    required this.right,
    this.topic,
  });

  /// The colour of the side whose turn it is. The last seconds override it.
  final WBTone tone;

  /// What is left of the turn, which started out [turnSeconds] long.
  final ValueListenable<Duration> clock;
  final int turnSeconds;

  /// Who has the turn, in words.
  final String turnLabel;
  final Widget left;
  final Widget right;

  /// The topic a themed duel is played inside, named where the player can see
  /// it for the whole duel: without it someone whose perfectly good word is
  /// refused has nothing on screen to tell them why.
  final String? topic;

  @override
  State<DuelHeader> createState() => _DuelHeaderState();
}

class _DuelHeaderState extends State<DuelHeader> {
  static const _ring = 92.0;

  /// Whether these are the last seconds. It is all that the frame shows of the
  /// time, so the frame is rebuilt when this changes and not each time the
  /// clock moves; the clock redraws on its own, in [_clock].
  late bool _low = _isLow;

  bool get _isLow => widget.clock.value <= const Duration(seconds: 5);

  @override
  void initState() {
    super.initState();
    widget.clock.addListener(_onClock);
  }

  @override
  void didUpdateWidget(covariant DuelHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clock == widget.clock) return;
    oldWidget.clock.removeListener(_onClock);
    widget.clock.addListener(_onClock);
    _low = _isLow;
  }

  @override
  void dispose() {
    widget.clock.removeListener(_onClock);
    super.dispose();
  }

  void _onClock() {
    if (_low != _isLow) setState(() => _low = _isLow);
  }

  @override
  Widget build(BuildContext context) {
    final tone = _low ? WBTone.red : widget.tone;
    final topic = widget.topic;
    final cramped = _cramped(context);
    final short = shortCanvas(context);
    final recolour = reducedMotion(context) ? Duration.zero : const Duration(milliseconds: 260);

    return AnimatedContainer(
      duration: recolour,
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      padding: const EdgeInsets.fromLTRB(3, 3, 3, 0),
      decoration: BoxDecoration(
        color: tone.fill,
        border: Border(bottom: BorderSide(color: tone.lip, width: 4)),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: recolour,
            decoration: BoxDecoration(color: tone.tint, borderRadius: BorderRadius.circular(19)),
            child: AnimatedPadding(
              duration: _resize(context),
              padding: EdgeInsets.symmetric(horizontal: 6, vertical: short ? 2 : (cramped ? 4 : 8)),
              child: Row(
                children: [
                  Expanded(child: widget.left),
                  const SizedBox(width: 5),
                  Column(
                    children: [
                      _clock(tone),
                      if (topic != null && !short) ...[
                        const SizedBox(height: 4),
                        WBPill(
                          label: topic,
                          tone: WBTone.yellow,
                          solid: true,
                          size: 11.5,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(width: 5),
                  Expanded(child: widget.right),
                ],
              ),
            ),
          ),
          SizedBox(
            height: cramped ? 23 : 27,
            child: Center(
              // Shrinks on a phone set to large type: the edge is as high as it
              // is.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  topic != null && short ? '${widget.turnLabel} · $topic' : widget.turnLabel,
                  maxLines: 1,
                  style: WBText.grotesk(
                    size: 13,
                    weight: FontWeight.w700,
                    color: tone.ink,
                    letterSpacing: .04,
                    height: 1.2,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The ring and the seconds inside it: the one part of the board that is
  /// redrawn as the time runs.
  Widget _clock(WBTone tone) => ValueListenableBuilder<Duration>(
        valueListenable: widget.clock,
        builder: (context, left, _) {
          final secondsLeft = left.inMilliseconds / 1000;
          final ring = shortCanvas(context) ? 48.0 : (_cramped(context) ? 70.0 : _ring);
          return AnimatedScale(
            // A beat a second while time is running out.
            scale: _low && !reducedMotion(context) && secondsLeft % 1 > .5 ? 1.05 : 1,
            duration: const Duration(milliseconds: 160),
            child: AnimatedContainer(
              duration: _resize(context),
              width: ring,
              height: ring,
              child: FittedBox(
                child: SizedBox.square(
                  dimension: _ring,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      ProgressRing(
                        progress: (left.inMilliseconds / (widget.turnSeconds * 1000)).clamp(0.0, 1.0),
                        color: tone.fill,
                        trackColor: tone.edge.withValues(alpha: .5),
                        strokeWidth: 11,
                      ),
                      Container(
                        width: 70,
                        height: 70,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(color: WBColors.bgSurface, shape: BoxShape.circle),
                        alignment: Alignment.center,
                        // Large type would break the number in two, and leave
                        // "12" reading as "1".
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            secondsLeft.ceil().toString().padLeft(2, '0'),
                            style: WBText.mono(size: 31, weight: FontWeight.w700, color: tone.text, height: 1),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );
}

/// One side of a 1v1 board: avatar, name, and a number under it.
class DuelPlayer extends StatelessWidget {
  const DuelPlayer({
    super.key,
    required this.initial,
    required this.tone,
    required this.name,
    required this.onTurn,
    required this.detail,
  });

  final String initial;
  final WBTone tone;
  final String name;

  /// Rings the avatar, so whoever is about to answer is named twice: once along
  /// the bottom of the header, once here.
  final bool onTurn;

  /// The rating, or the words spoken so far.
  final Widget detail;

  @override
  Widget build(BuildContext context) {
    final cramped = _cramped(context);
    final avatar = AnimatedContainer(
      duration: _resize(context),
      width: cramped ? 38 : 48,
      height: cramped ? 38 : 48,
      child: FittedBox(
        clipBehavior: Clip.none,
        child: WBAvatar(initial: initial, tone: tone, size: 48, ring: onTurn ? tone.fill : null),
      ),
    );
    final label = Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: WBText.grotesk(size: 15, weight: FontWeight.w700, height: 1.2),
    );

    if (shortCanvas(context)) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [avatar, const SizedBox(width: 10), Flexible(child: label)],
      );
    }
    return Column(
      children: [
        // Room for the ring, which is drawn outside the avatar's own box.
        const SizedBox(height: 5),
        avatar,
        SizedBox(height: cramped ? 7 : 10),
        label,
        const SizedBox(height: 1),
        detail,
      ],
    );
  }
}

/// One of the four on a 2v2 board, at the size four of them fit in: a small
/// avatar with the name and the word count beside it.
class DuelTeammate extends StatelessWidget {
  const DuelTeammate({
    super.key,
    required this.initial,
    required this.tone,
    required this.name,
    required this.words,
    required this.onTurn,
    this.alignEnd = false,
  });

  final String initial;
  final WBTone tone;
  final String name;
  final int words;

  /// See [DuelPlayer.onTurn].
  final bool onTurn;

  /// The right-hand side of the board, mirrored.
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    final short = shortCanvas(context);
    final size = short ? 22.0 : (_cramped(context) ? 32.0 : 36.0);
    final avatar = Padding(
      // Room for the ring, which is drawn outside the avatar's own box.
      padding: EdgeInsets.all(short ? 3 : 5),
      child: AnimatedContainer(
        duration: _resize(context),
        width: size,
        height: size,
        child: FittedBox(
          clipBehavior: Clip.none,
          child: WBAvatar(initial: initial, tone: tone, size: 36, ring: onTurn ? tone.fill : null),
        ),
      ),
    );
    final label = Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: WBText.grotesk(size: 13, weight: FontWeight.w700, height: 1.2),
    );
    final info = Flexible(
      child: short
          // No higher than the avatar, however large the type.
          ? SizedBox(height: size, child: FittedBox(fit: BoxFit.scaleDown, child: label))
          : Column(
              crossAxisAlignment: alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                label,
                Text(
                  "$words so'z",
                  maxLines: 1,
                  style: WBText.grotesk(size: 11.5, weight: FontWeight.w500, color: WBColors.textA(.72)),
                ),
              ],
            ),
    );

    return Row(
      mainAxisAlignment: alignEnd ? MainAxisAlignment.end : MainAxisAlignment.start,
      children: alignEnd
          ? [info, const SizedBox(width: 3), avatar]
          : [avatar, const SizedBox(width: 3), info],
    );
  }
}

/// The top of a watched board: the way back, and a badge that says nobody is
/// waiting for this player to type anything.
class SpectatorBar extends StatelessWidget {
  const SpectatorBar({super.key, required this.label, required this.onBack});

  final String label;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
      child: Row(
        children: [
          WBSquareButton(
            icon: Icons.arrow_back_ios_new,
            iconSize: 16,
            onTap: onBack,
            semanticLabel: 'Orqaga',
          ),
          Expanded(
            child: Center(
              child: WBPill(
                label: label,
                tone: WBTone.indigo,
                icon: Icons.visibility_rounded,
                size: 13,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              ),
            ),
          ),
          // As wide as the button, so the badge stays in the middle.
          const SizedBox(width: 44),
        ],
      ),
    );
  }
}

/// What a spectator sees where a player would have the word field: the letter
/// the next word has to begin with, and why it is not the expected one.
class SpectatorFooter extends StatelessWidget {
  const SpectatorFooter({super.key, required this.needLetter, required this.substitutedFrom, required this.tone});

  final String needLetter;

  /// The rare letter the chain skipped past, when it did.
  final String? substitutedFrom;
  final WBTone tone;

  @override
  Widget build(BuildContext context) {
    return DuelInputArea(
      children: [
        Center(child: NeedLetterLine(letter: needLetter, tone: tone)),
        if (substitutedFrom != null) ...[
          const SizedBox(height: 7),
          Text(
            '(«$substitutedFrom» o\'rniga)',
            textAlign: TextAlign.center,
            style: WBText.grotesk(size: 13, color: WBColors.textA(.68)),
          ),
        ],
      ],
    );
  }
}

/// The way out of the duel, the quick-reaction row, the report flag and the
/// chat toggle, in one slim strip so none of them crowds the board above or the
/// word field below.
class DuelSocialBar extends StatelessWidget {
  const DuelSocialBar({
    super.key,
    required this.chatOpen,
    required this.onToggleChat,
    required this.onReact,
    required this.onLeave,
    required this.onReport,
    this.powerUps,
  });

  final bool chatOpen;
  final VoidCallback onToggleChat;
  final ValueChanged<String> onReact;

  /// The power-ups of a bot practice, where the board is too short to give them
  /// a line of their own. They stand in for the reactions, which the bot has no
  /// eyes for.
  final Widget? powerUps;

  /// The board's own way out. Android's back gesture does the same thing, but
  /// iOS has no gesture to intercept and a board is not a page route, so
  /// without this button a player there is stuck on it until the duel ends.
  /// Red because the tap forfeits, which is asked about before it happens.
  final VoidCallback onLeave;

  /// Null against the bot, which takes the flag away.
  final VoidCallback? onReport;

  static const _size = 38.0;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: _cramped(context) ? 5 : 8),
      child: Row(
        children: [
          WBSquareButton(
            icon: Icons.close_rounded,
            onTap: onLeave,
            semanticLabel: 'Jangdan chiqish',
            tone: WBTone.red,
            size: _size,
            iconSize: 21,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: powerUps ??
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  clipBehavior: Clip.none,
                  child: ReactionPickerDock(onReact: onReact),
                ),
          ),
          const SizedBox(width: 8),
          if (onReport != null) ...[
            PlayerReportButton(onTap: onReport!),
            const SizedBox(width: 7),
          ],
          WBSquareButton(
            icon: chatOpen ? Icons.chat_bubble_rounded : Icons.chat_bubble_outline_rounded,
            onTap: onToggleChat,
            semanticLabel: 'Xabar',
            tone: WBTone.blue,
            active: chatOpen,
            size: _size,
          ),
        ],
      ),
    );
  }
}

/// Everything under the bar: the chain, with the chat drawer over it while it is
/// open, and the strip with the word field.
///
/// The drawer has a height of its own, but gives it up rather than push the
/// word field off the screen when the keyboard, the bot's power-ups and a
/// refused word all want room at once. Where that is still not enough, the
/// [DuelNotes] over the field are what scrolls.
class DuelBoardSpace extends StatelessWidget {
  const DuelBoardSpace({super.key, required this.chat, required this.chain, required this.input});

  /// Null while the chat is closed.
  final Widget? chat;
  final Widget chain;
  final Widget input;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, board) => Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, room) => Column(
                children: [
                  if (chat != null)
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: room.maxHeight),
                      child: chat,
                    ),
                  Expanded(child: chain),
                ],
              ),
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: math.max(0, board.maxHeight - (chat == null ? 0 : DuelChatShell.minHeight(context))),
            ),
            child: input,
          ),
        ],
      ),
    );
  }
}

/// Keeps the chain at its newest word when the room it has changes: the keyboard
/// comes up over it, the header closes up or opens out, a refused word or the
/// chat takes some of its lines.
///
/// A keyboard sliding up takes about 380 design-pixels — six chain bubbles —
/// out of the chain, because the canvas is laid out over the window minus its
/// insets. Nothing re-anchors a `ListView` when its viewport shrinks: the offset
/// stays exactly where it was and the newest words slide out of sight below the
/// fold. That is how the opponent's answer went missing and had to be scrolled
/// back to by hand — the auto-scroll in `AppRoot` had put it at the bottom
/// correctly, and then the bottom moved.
///
/// It is held inside the layout rather than jumped to after it. The keyboard
/// and the header move frame by frame, so a jump lands on a bottom that has
/// moved by the time it arrives.
///
/// Only a player already at the newest word is followed down; one who has
/// scrolled up to read the chain is left where they put themselves.
class DuelChainPhysics extends ScrollPhysics {
  const DuelChainPhysics({super.parent});

  @override
  DuelChainPhysics applyTo(ScrollPhysics? ancestor) => DuelChainPhysics(parent: buildParent(ancestor));

  @override
  double adjustPositionForNewDimensions({
    required ScrollMetrics oldPosition,
    required ScrollMetrics newPosition,
    required bool isScrolling,
    required double velocity,
  }) {
    final resized = oldPosition.viewportDimension != newPosition.viewportDimension;
    if (resized && oldPosition.extentAfter <= 1) return newPosition.maxScrollExtent;
    return super.adjustPositionForNewDimensions(
      oldPosition: oldPosition,
      newPosition: newPosition,
      isScrolling: isScrolling,
      velocity: velocity,
    );
  }
}

/// A line of a duel's chat. [sender] names it on the 2v2 board, where three
/// different people can be talking at once.
class DuelChatLine extends StatelessWidget {
  const DuelChatLine({super.key, required this.text, required this.mine, this.sender, this.onLongPress});

  final String text;
  final bool mine;
  final String? sender;

  /// Reports the line. Null where there is nobody to report.
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final tone = WBTone.blue;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: onLongPress,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 260),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: mine ? tone.tint : WBColors.bgSurface,
            border: Border.all(color: mine ? tone.edge : WBColors.border, width: 2),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (sender != null)
                Text(
                  sender!,
                  style: WBText.grotesk(size: 11, weight: FontWeight.w700, color: WBColors.textA(.62)),
                ),
              Text(text, style: WBText.grotesk(size: 14, weight: FontWeight.w500)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The chain's opening word, said by nobody — drawn centred and grey rather
/// than given to either side, unlike every bubble after it.
class SeedWordChip extends StatelessWidget {
  const SeedWordChip({super.key, required this.word});

  final String word;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: WBColors.bgElevated,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          word,
          style: WBText.grotesk(size: 17, weight: FontWeight.w700, color: WBColors.textA(.68)),
        ),
      ),
    );
  }
}

/// What the next word has to begin with. The letter lies on a tile in the
/// colour of the turn, being the one thing on the board to look for.
class NeedLetterLine extends StatelessWidget {
  const NeedLetterLine({super.key, required this.letter, required this.tone});

  final String letter;
  final WBTone tone;

  /// The letter, and all of the line on a short canvas.
  static const height = 31.0;

  @override
  Widget build(BuildContext context) {
    final style = WBText.grotesk(size: 14.5, weight: FontWeight.w600, color: WBColors.textA(.76));
    // Shrinks on a phone set to large type rather than lose its last word, and
    // on a short board as well rather than grow past the letter.
    return SizedBox(
      height: shortCanvas(context) ? height : null,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text("So'z", style: style),
            const SizedBox(width: 8),
            LetterTile(letter: letter, tone: tone, size: height),
            const SizedBox(width: 8),
            Text('bilan boshlansin', style: style),
          ],
        ),
      ),
    );
  }
}

/// How many words somebody has put into the chain so far.
class WordCount extends StatelessWidget {
  const WordCount({super.key, required this.words, this.size = 16});

  final int words;
  final double size;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // The small count beside a name keeps a flame of this size: any smaller
          // and it is no longer a flame.
          const FlameIcon(width: 12, height: 16, showEmbers: false),
          SizedBox(width: size * .3),
          Text(
            '$words',
            style: WBText.mono(size: size, weight: FontWeight.w700, color: WBColors.flameText, height: 1.2),
          ),
        ],
      );
}

/// Why the required letter is not the last letter of the last word.
///
/// The rule fires perhaps once in a few duels, which is exactly why it needs
/// saying: a player who meets it unannounced reads it as the server getting the
/// letter wrong. It sits under the letter tile it explains, one muted line, and
/// leaves with the turn — anything larger would be a banner about a detail.
///
/// The same line covers a letter the player skipped themselves, in the words
/// that case wants: they know perfectly well why the letter changed, and being
/// told it was a rare one would be the screen contradicting them.
class SubstitutionNote extends StatelessWidget {
  const SubstitutionNote({
    super.key,
    required this.skipped,
    required this.needLetter,
    this.byPowerUp = false,
  });

  /// The rare letter the chain skipped, and the one handed over instead.
  final String skipped;
  final String needLetter;

  /// Whether the player skipped it with a power-up, rather than the chain
  /// stepping over a letter nobody can answer.
  final bool byPowerUp;

  @override
  Widget build(BuildContext context) {
    // Both letters are picked out like the tile above, so the eye connects the
    // sentence to the letter it is talking about.
    final letter = WBText.grotesk(size: 13, weight: FontWeight.w700, color: WBColors.accent);
    return Text.rich(
      TextSpan(
        style: WBText.grotesk(size: 13, color: WBColors.textA(.68)),
        children: [
          TextSpan(text: '«$skipped»', style: letter),
          TextSpan(text: byPowerUp ? " o'tkazib yuborildi — " : ' kam uchraydi — '),
          TextSpan(text: '«$needLetter»', style: letter),
          // "harfidan" rather than a case suffix hung off the quotes: it is
          // how the rejection message already talks about a letter.
          const TextSpan(text: ' harfidan davom et'),
        ],
      ),
    );
  }
}

/// Says at the top of the chain that this duel will not move the rating, and
/// why. The players meet it at the start, and it scrolls away with the words.
class UnratedNote extends StatelessWidget {
  const UnratedNote(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: WBText.grotesk(size: 13, color: WBColors.textA(.68), height: 1.3),
        ),
      );
}

/// Why the server sent a word back.
class DuelErrorStrip extends StatelessWidget {
  const DuelErrorStrip({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final tone = WBTone.red;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: tone.tint,
        border: Border.all(color: tone.edge, width: 2),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.error_rounded, size: 18, color: tone.text),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: WBText.grotesk(size: 13.5, weight: FontWeight.w600, color: tone.text),
            ),
          ),
        ],
      ),
    );
  }
}

/// The word field and the button that sends what is in it.
///
/// The field is never disabled and holds the focus for the whole duel — see
/// the note on `_DuelScreenState._focus` — so its blue line does not mean
/// "focused": it means the turn is the player's. Off turn it is the button that
/// goes flat, and the screen's own submit that refuses.
class DuelWordField extends StatelessWidget {
  const DuelWordField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.yourTurn,
    required this.hint,
    required this.formatters,
    required this.onSubmit,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool yourTurn;
  final String hint;
  final List<TextInputFormatter> formatters;
  final VoidCallback onSubmit;

  static const _height = 60.0;

  @override
  Widget build(BuildContext context) {
    final line = OutlineInputBorder(
      borderRadius: BorderRadius.circular(18),
      borderSide: BorderSide(
        color: yourTurn ? WBTone.blue.fill : WBColors.border,
        width: yourTurn ? 2.5 : 2,
      ),
    );
    final field = fitField(context, size: 20, height: _height);
    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: field.height,
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              autofocus: true,
              onSubmitted: (_) => onSubmit(),
              // The chain only accepts [a-z]; Android's auto-capitalisation
              // and autocorrect would otherwise turn nearly every word into
              // a rejected one.
              textCapitalization: TextCapitalization.none,
              autocorrect: false,
              enableSuggestions: false,
              autofillHints: const [],
              inputFormatters: formatters,
              textInputAction: TextInputAction.send,
              style: WBText.grotesk(size: 20, weight: FontWeight.w700, height: fieldLine),
              // Where the padding puts it, a little above the middle: the tails
              // under a word make a centred line look low.
              textAlignVertical: TextAlignVertical.top,
              decoration: InputDecoration(
                filled: true,
                fillColor: WBColors.bgElevated,
                // The border is drawn around the text plus this, not around the
                // box: without it the field came out 48 tall beside a 60 button.
                contentPadding: EdgeInsets.fromLTRB(18, field.padding - 1, 18, field.padding + 1),
                hintText: hint,
                hintStyle: WBText.grotesk(
                  size: 19,
                  weight: FontWeight.w600,
                  color: WBColors.textA(.55),
                  height: fieldLine,
                ),
                border: line,
                enabledBorder: line,
                focusedBorder: line,
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        WBButton(
          onTap: yourTurn ? onSubmit : null,
          tone: WBTone.green,
          width: _height,
          height: _height,
          radius: 18,
          padding: EdgeInsets.zero,
          semanticLabel: 'Yuborish',
          child: const Icon(Icons.arrow_upward_rounded, size: 30),
        ),
      ],
    );
  }
}

/// Said for a few seconds after a Cyrillic letter was typed and turned into
/// its Latin one.
class TransliterationNote extends StatelessWidget {
  const TransliterationNote({super.key});

  @override
  Widget build(BuildContext context) => Center(
        child: WBPill(
          label: "Kirill harflari avtomat lotinchaga o'tkazildi",
          tone: WBTone.blue,
          icon: Icons.translate_rounded,
        ),
      );
}

/// What a board has to say between the letter and the word field: why the letter
/// changed, why a word came back, what the bot's power-ups have done.
///
/// All of it shows where there is room. Where there is not it scrolls, from the
/// end, which is where the refusal is: the word field stays on the screen
/// whatever is said above it.
class DuelNotes extends StatelessWidget {
  const DuelNotes({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Flexible(
        child: SingleChildScrollView(
          reverse: true,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        ),
      );
}

/// The strip at the bottom of a board that the word field stands in.
class DuelInputArea extends StatelessWidget {
  const DuelInputArea({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      // The keyboard brings an edge of its own to stand on.
      padding: EdgeInsets.fromLTRB(16, 9, 16, _cramped(context) ? 8 : 16),
      decoration: BoxDecoration(
        color: WBColors.bg,
        border: Border(top: BorderSide(color: WBColors.border, width: 2)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}
