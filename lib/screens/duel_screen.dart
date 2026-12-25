import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/duel_models.dart';
import '../api/models.dart';
import '../audio/sound_effects.dart';
import '../theme.dart';
import '../utils/transliteration.dart';
import '../utils/word_combo_evaluator.dart';
import '../widgets/chain_bubble.dart';
import '../widgets/duel_chat_shell.dart';
import '../widgets/duel_parts.dart';
import '../widgets/floating_reaction_bubble.dart';
import '../widgets/primary_button.dart';
import '../widgets/provisional_badge.dart';
import '../widgets/wb_tiles.dart';
import '../widgets/word_combo_badge.dart';

/// The emoji a player can react with — fixed, same set the server accepts.
const List<String> kDuelReactions = ['🔥', '😂', '👏', '😮', '🤝', '😢'];

/// The live duel. Every value here comes from the server's duel state — the
/// timer, whose turn it is, the chain and the required letter. The screen only
/// sends the typed word back, plus whatever chat or reaction the player sends.
class DuelScreen extends StatefulWidget {
  const DuelScreen({
    super.key,
    required this.duel,
    required this.clock,
    required this.me,
    required this.error,
    required this.scrollController,
    required this.onSubmit,
    required this.chatLog,
    required this.onSendChat,
    required this.onSendReaction,
    required this.reaction,
    required this.powerUps,
    required this.onPowerUp,
    required this.onLeave,
    required this.onOpponentActions,
  });

  final DuelView? duel;

  /// What is left of the turn. This moves between the server's frames and
  /// [duel] does not: the time in that one is as old as the last rebuild, so
  /// nothing here may show it.
  final ValueListenable<Duration> clock;
  final UserDto? me;

  /// Set by a `duel.rejected` frame: shown without losing the turn.
  final String error;
  final ScrollController scrollController;
  final ValueChanged<String> onSubmit;

  /// This duel's chat, oldest first. Never persisted — it exists only as
  /// long as the duel and this screen do.
  final List<DuelChatMessage> chatLog;
  final ValueChanged<String> onSendChat;
  final ValueChanged<String> onSendReaction;

  /// The opponent's latest reaction, or null once none is showing. A new
  /// value (even the same emoji again) replays the float-and-fade animation —
  /// see [DuelReaction.id].
  final DuelReaction? reaction;

  /// What is left of the four power-ups, and the words the hint last offered.
  /// Only ever anything but empty in a duel against the bot, which is the only
  /// duel that draws the row at all.
  final DuelPowerUps powerUps;
  final ValueChanged<DuelPowerUp> onPowerUp;

  /// The exit button in [DuelSocialBar]. Walking out of a duel is a forfeit, so
  /// this only asks to leave — `AppRoot` puts the question and acts on the
  /// answer, the same way it does for the Android back gesture.
  final VoidCallback onLeave;

  /// Opens the report-and-block sheet for the opponent: from the flag in
  /// [DuelSocialBar] with null, or from a long press on one of their chat
  /// messages with its text. Offered only against a person — the bot has no
  /// account to report or block.
  final ValueChanged<String?> onOpponentActions;

  @override
  State<DuelScreen> createState() => _DuelScreenState();
}

class _DuelScreenState extends State<DuelScreen> {
  // Typing is the whole game loop, so the field holds focus for the entire
  // duel — including the seconds the opponent is answering in.
  //
  // It used to carry `enabled: duel.yourTurn`, which read well and cost the
  // player a second of every fifteen. A field that may no longer request focus
  // is unfocused by the framework the moment it is disabled, and Android takes
  // the keyboard down with the focus: every word sent closed the keyboard, and
  // the next one could not be typed until the field had been tapped again.
  // Swapping in `readOnly` does not help — that closes the input connection
  // too, so the keyboard flaps shut and open on every turn instead.
  //
  // So the field is simply never disabled while a duel is live. Whose turn it
  // is is said in words and colour — the header, the hint, the field's border and
  // the flat send button — and [_submit] is what enforces it.
  final _focus = FocusNode();
  final _controller = TextEditingController();

  bool _chatOpen = false;
  final _chatFocus = FocusNode();
  final _chatController = TextEditingController();
  final _chatScroll = ScrollController();

  /// The reaction currently on screen. It is cleared once its animation completes.
  DuelReaction? _shownReaction;
  Timer? _reactionGoneTimer;
  Timer? _translitHintTimer;
  bool _showTransliterationHint = false;

  /// The active combo achievement badge on screen.
  WordComboResult? _activeCombo;
  Timer? _comboGoneTimer;

  void _onCyrillicInputDetected(String _) {
    HapticFeedback.selectionClick();
    _translitHintTimer?.cancel();
    if (!_showTransliterationHint) {
      setState(() => _showTransliterationHint = true);
    }
    _translitHintTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _showTransliterationHint = false);
    });
  }

  @override
  void didUpdateWidget(DuelScreen oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.error.isNotEmpty && widget.error != oldWidget.error) {
      HapticFeedback.vibrate();
    }
    final reaction = widget.reaction;
    if (reaction != null && reaction.id != oldWidget.reaction?.id) {
      _reactionGoneTimer?.cancel();
      setState(() => _shownReaction = reaction);
      _reactionGoneTimer = Timer(const Duration(milliseconds: 2000), () {
        if (mounted) setState(() => _shownReaction = null);
      });
    }

    final oldChainLen = oldWidget.duel?.chain.length ?? 0;
    final newChainLen = widget.duel?.chain.length ?? 0;
    if (newChainLen > oldChainLen && widget.duel != null) {
      final latest = widget.duel!.chain.last;
      if (latest.mine) {
        final combo = WordComboEvaluator.evaluateWord(
          latest.word,
          spentMs: latest.spentMs,
        );
        if (combo != null) {
          _comboGoneTimer?.cancel();
          setState(() => _activeCombo = combo);
          _comboGoneTimer = Timer(const Duration(milliseconds: 2300), () {
            if (mounted) setState(() => _activeCombo = null);
          });
        }
      }
    }

    if (_chatOpen && widget.chatLog.length != oldWidget.chatLog.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_chatScroll.hasClients) return;
        _chatScroll.jumpTo(_chatScroll.position.maxScrollExtent);
      });
    }
  }

  /// How much of the screen the keyboard covered at the last layout, so one
  /// coming back up can be told from one going away. See [didChangeDependencies].
  double _keyboardInset = 0;

  /// Keeps the newest word in view when the keyboard eats the chain.
  ///
  /// A keyboard sliding up takes about 380 design-pixels — six chain bubbles —
  /// out of the chain, because the canvas is laid out over the window minus its
  /// insets. Nothing re-anchors a `ListView` when its viewport shrinks: the
  /// offset stays exactly where it was and the newest words slide out of sight
  /// below the fold. That is how the opponent's answer went missing and had to
  /// be scrolled back to by hand — the auto-scroll in `AppRoot` had put it at
  /// the bottom correctly, and then the bottom moved.
  ///
  /// Only a player already at the newest word is followed down; one who has
  /// scrolled up to read the chain is left where they put themselves.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final rising = inset > _keyboardInset;
    _keyboardInset = inset;
    if (!rising) return;

    // This runs before the frame that applies the new size, so the position
    // still describes the viewport the player was looking at.
    final chain = widget.scrollController;
    if (!chain.hasClients || chain.position.extentAfter > 1) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !chain.hasClients) return;
      // Jumped rather than animated: the keyboard resizes the viewport frame by
      // frame, and an animation aimed at one of those frames lands on a bottom
      // that has moved by the time it arrives.
      chain.jumpTo(chain.position.maxScrollExtent);
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    _controller.dispose();
    _chatFocus.dispose();
    _chatController.dispose();
    _chatScroll.dispose();
    _reactionGoneTimer?.cancel();
    _translitHintTimer?.cancel();
    _comboGoneTimer?.cancel();
    super.dispose();
  }

  void _sendChat() {
    final text = _chatController.text;
    // A blank message never leaves the phone — the server would refuse it
    // too, but there is no reason to make a round trip for that.
    if (text.trim().isEmpty) return;
    SoundEffects.instance.playTap();
    widget.onSendChat(text);
    _chatController.clear();
    _chatFocus.requestFocus();
  }

  void _submit() {
    // Refusing the turn here, instead of by disabling the field, is what keeps
    // the keyboard up (see the note on [_focus]). The server refuses
    // out-of-turn words too; this stops the app from asking in the first place.
    if (widget.duel?.yourTurn != true) return;
    final raw = _controller.text.trim();
    final word = transliterateCyrillicToLatin(raw).toLowerCase();
    if (word.isEmpty) return;
    HapticFeedback.lightImpact();
    SoundEffects.instance.playTap();
    widget.onSubmit(word);
    _controller.clear();
    // Insurance for the one way focus can still be lost: the player dismissed
    // the keyboard themselves and then reached for the send button.
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final duel = widget.duel;
    if (duel == null) {
      // Between leaving a duel and the next screen there is nothing to draw.
      return const SizedBox.shrink();
    }

    // `rated` is the server's own `!botOpponent`.
    final bot = !duel.rated;
    final foe = bot ? WBTone.purple : WBTone.rose;
    final turn = duel.yourTurn ? WBTone.blue : foe;

    return Column(
      children: [
        DuelHeader(
          tone: turn,
          clock: widget.clock,
          turnSeconds: duel.turnSeconds,
          turnLabel: duel.yourTurn ? 'SENING NAVBATING' : 'RAQIB YOZMOQDA',
          topic: duel.theme,
          left: DuelPlayer(
            initial: widget.me?.initial ?? '?',
            tone: WBTone.blue,
            name: 'Sen',
            onTurn: duel.yourTurn,
            detail: _Rating(user: widget.me),
          ),
          right: DuelPlayer(
            initial: duel.opponent.initial,
            tone: foe,
            name: duel.opponent.label,
            onTurn: !duel.yourTurn,
            detail: _Rating(user: duel.opponent),
          ),
        ),
        DuelSocialBar(
          chatOpen: _chatOpen,
          onToggleChat: () {
            SoundEffects.instance.playTap();
            setState(() => _chatOpen = !_chatOpen);
          },
          onReact: (emoji) {
            SoundEffects.instance.playTap();
            widget.onSendReaction(emoji);
          },
          onLeave: widget.onLeave,
          onReport: bot ? null : () => widget.onOpponentActions(null),
        ),
        Expanded(
          child: DuelBoardSpace(
            chat: _chatOpen
                ? _ChatPanel(
                    messages: widget.chatLog,
                    scrollController: _chatScroll,
                    textController: _chatController,
                    focusNode: _chatFocus,
                    onSend: _sendChat,
                    onQuickSend: widget.onSendChat,
                    onReportLine: bot ? null : widget.onOpponentActions,
                  )
                : null,
            chain: Stack(
              children: [
                ListView(
                  controller: widget.scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  children: [
                    for (final word in duel.chain) ...[
                      ChainBubble(word: word.word, isMe: word.mine, ms: word.spentLabel, foeTone: foe),
                      const SizedBox(height: 9),
                    ],
                    if (duel.opponentThinking)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: _ThinkingBubble(isBot: bot, tone: foe),
                      ),
                  ],
                ),
                // The opponent's side of the board — see [ChainBubble], which
                // aligns their words the same way.
                if (_shownReaction != null)
                  Positioned(
                    top: 10,
                    left: 14,
                    child: IgnorePointer(
                      child: FloatingReactionBubble(
                        key: ValueKey(_shownReaction!.id),
                        emoji: _shownReaction!.emoji,
                        enableSound: true,
                      ),
                    ),
                  ),
                if (_activeCombo != null)
                  Positioned(
                    bottom: 14,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: IgnorePointer(
                        child: WordComboBadge(
                          key: ValueKey(
                            'combo_${_activeCombo!.type}_${_activeCombo!.wordLength}_${_activeCombo!.bonusPoints}',
                          ),
                          type: _activeCombo!.type,
                          title: _activeCombo!.title,
                          subtitle: _activeCombo!.subtitle,
                          bonusPoints: _activeCombo!.bonusPoints,
                          onComplete: () {
                            if (mounted) setState(() => _activeCombo = null);
                          },
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        DuelInputArea(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(child: NeedLetterLine(letter: duel.needLetter, tone: turn)),
                const SizedBox(width: 10),
                WordCount(words: duel.yourWords),
              ],
            ),
            if (duel.substitutedFrom != null) ...[
              const SizedBox(height: 6),
              SubstitutionNote(
                skipped: duel.substitutedFrom!,
                needLetter: duel.needLetter,
                byPowerUp: duel.substitutionReason == 'power_up',
              ),
            ],
            // Bot practice only: the server refuses every one of these frames
            // in a duel with a person on the other side of it.
            if (bot) ...[
              const SizedBox(height: 9),
              _PowerUpBar(
                powerUps: widget.powerUps,
                yourTurn: duel.yourTurn,
                onUse: (pu) {
                  SoundEffects.instance.playTap();
                  widget.onPowerUp(pu);
                },
              ),
            ],
            if (widget.error.isNotEmpty) ...[
              const SizedBox(height: 9),
              DuelErrorStrip(message: widget.error),
            ],
            const SizedBox(height: 9),
            DuelWordField(
              controller: _controller,
              focusNode: _focus,
              yourTurn: duel.yourTurn,
              hint: duel.yourTurn
                  ? "so'zni yoz…"
                  : (bot ? "🤖 Bot o'ylayapti…" : "raqib o'ylayapti…"),
              formatters: [
                CyrillicToLatinFormatter(onCyrillicDetected: _onCyrillicInputDetected),
              ],
              onSubmit: _submit,
            ),
            if (_showTransliterationHint) ...[
              const SizedBox(height: 8),
              TransliterationNote(),
            ],
          ],
        ),
      ],
    );
  }
}

/// A player's rating under their name, marked while it is still unsettled.
class _Rating extends StatelessWidget {
  const _Rating({required this.user});

  final UserDto? user;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '${user?.rating ?? 0}',
          style: WBText.mono(size: 13, weight: FontWeight.w600, color: WBColors.textA(.72), height: 1.2),
        ),
        if (user?.provisional ?? false) ...[
          const SizedBox(width: 5),
          ProvisionalBadge(size: 9),
        ],
      ],
    );
  }
}

/// The chat log for the duel now live, plus the field that adds to it. Opens
/// under [DuelSocialBar] and disappears with the duel — nothing here is ever
/// saved.
class _ChatPanel extends StatelessWidget {
  const _ChatPanel({
    required this.messages,
    required this.scrollController,
    required this.textController,
    required this.focusNode,
    required this.onSend,
    required this.onQuickSend,
    required this.onReportLine,
  });

  final List<DuelChatMessage> messages;
  final ScrollController scrollController;
  final TextEditingController textController;
  final FocusNode focusNode;
  final VoidCallback onSend;
  final ValueChanged<String> onQuickSend;

  /// A long press on one of the opponent's lines, handed its text. Null
  /// against the bot, which never writes any.
  final ValueChanged<String>? onReportLine;

  @override
  Widget build(BuildContext context) {
    return DuelChatShell(
      isEmpty: messages.isEmpty,
      scrollController: scrollController,
      textController: textController,
      focusNode: focusNode,
      onSend: onSend,
      onQuickSend: onQuickSend,
      messageWidgets: [
        for (final message in messages) ...[
          DuelChatLine(
            text: message.text,
            mine: message.mine,
            onLongPress: message.mine || onReportLine == null ? null : () => onReportLine!(message.text),
          ),
          const SizedBox(height: 5),
        ],
      ],
    );
  }
}

/// The four power-ups of a bot practice, one charge each.
///
/// Above the word field rather than beside the reactions: they are part of
/// playing the turn, and the hand reaching for one is the hand about to type.
/// A spent charge stays on screen greyed out instead of disappearing — a row
/// that changes shape mid-duel is a row whose buttons move under the finger.
class _PowerUpBar extends StatelessWidget {
  const _PowerUpBar({required this.powerUps, required this.yourTurn, required this.onUse});

  static const _labels = {
    DuelPowerUp.addTime: '+10s',
    DuelPowerUp.skipLetter: "O'tkaz",
    DuelPowerUp.hint: 'Maslahat',
    DuelPowerUp.pressure: 'Shoshir',
  };

  static const _icons = {
    DuelPowerUp.addTime: Icons.more_time,
    DuelPowerUp.skipLetter: Icons.skip_next,
    DuelPowerUp.hint: Icons.lightbulb_outline,
    DuelPowerUp.pressure: Icons.bolt,
  };

  static WBTone _tone(DuelPowerUp powerUp) => switch (powerUp) {
        DuelPowerUp.addTime => WBTone.blue,
        DuelPowerUp.skipLetter => WBTone.green,
        DuelPowerUp.hint => WBTone.yellow,
        DuelPowerUp.pressure => WBTone.orange,
      };

  final DuelPowerUps powerUps;

  /// All four act on the turn being played, so all four wait for it — as the
  /// server does, which refuses every one of them on the bot's turn.
  final bool yourTurn;
  final ValueChanged<DuelPowerUp> onUse;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (final powerUp in DuelPowerUp.values) ...[
              Expanded(child: _button(powerUp)),
              if (powerUp != DuelPowerUp.values.last) const SizedBox(width: 6),
            ],
          ],
        ),
        if (powerUps.hints.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            powerUps.hints.join(' · '),
            textAlign: TextAlign.center,
            style: WBText.grotesk(size: 15, weight: FontWeight.w700, color: WBTone.yellow.text),
          ),
        ],
      ],
    );
  }

  Widget _button(DuelPowerUp powerUp) {
    final available = yourTurn && !powerUps.isSpent(powerUp);
    return WBButton.quiet(
      onTap: available ? () => onUse(powerUp) : null,
      tone: _tone(powerUp),
      height: 40,
      radius: 13,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      // A quarter of the board is not always enough for "Maslahat": it gets
      // smaller there rather than losing its end.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(_icons[powerUp], size: 18),
            const SizedBox(width: 4),
            Text(
              _labels[powerUp]!,
              maxLines: 1,
              style: WBText.grotesk(
                size: 12.5,
                weight: FontWeight.w700,
                color: available ? WBColors.text : WBColors.textA(.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Stands where the opponent's next word will: the same bubble, with dots in it
/// instead of letters. The bot says that it is the bot.
class _ThinkingBubble extends StatefulWidget {
  const _ThinkingBubble({required this.isBot, required this.tone});

  final bool isBot;
  final WBTone tone;

  @override
  State<_ThinkingBubble> createState() => _ThinkingBubbleState();
}

class _ThinkingBubbleState extends State<_ThinkingBubble> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tone = widget.tone;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: widget.isBot ? 9 : 16, vertical: widget.isBot ? 7 : 13),
      decoration: BoxDecoration(
        color: tone.tint,
        border: Border.all(color: tone.edge, width: 2),
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(18),
          topRight: Radius.circular(18),
          bottomRight: Radius.circular(18),
          bottomLeft: Radius.circular(6),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.isBot) ...[
            WBIconTile(icon: Icons.smart_toy_rounded, tone: tone, size: 28),
            const SizedBox(width: 8),
            Text(
              'Bot o\'ylayapti',
              style: WBText.grotesk(size: 14.5, weight: FontWeight.w700, color: tone.text),
            ),
            const SizedBox(width: 9),
          ],
          for (var i = 0; i < 3; i++)
            Padding(
              padding: EdgeInsets.only(right: i == 2 ? 0 : 5),
              child: AnimatedBuilder(
                animation: _c,
                builder: (context, child) {
                  final wave = math.sin((_c.value + i * .2) % 1.0 * math.pi);
                  return Transform.translate(
                    offset: Offset(0, -3.0 * wave),
                    child: Opacity(opacity: .35 + .65 * wave, child: child),
                  );
                },
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: tone.text, shape: BoxShape.circle),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
