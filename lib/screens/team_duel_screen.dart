import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/duel_models.dart';
import '../api/models.dart';
import '../audio/sound_effects.dart';
import '../theme.dart';
import '../utils/transliteration.dart';
import '../widgets/app_canvas.dart';
import '../widgets/chain_bubble.dart';
import '../widgets/duel_chat_shell.dart';
import '../widgets/duel_parts.dart';
import '../widgets/floating_reaction_bubble.dart';
import 'duel_screen.dart';

/// The live 2v2 duel board — [DuelScreen]'s team sibling: the same chain,
/// timer ring and word field, with a four-participant header instead of one
/// opponent and a chain that has to say *which* of the four spoke each word.
/// Chat and reactions work as they do in a 1v1 duel, except that every line
/// and every emoji is tagged with whichever of the other three sent it.
class TeamDuelScreen extends StatefulWidget {
  const TeamDuelScreen({
    super.key,
    required this.duel,
    required this.clock,
    required this.me,
    required this.error,
    required this.scrollController,
    required this.onSubmit,
    required this.chatLog,
    this.chatRefusal,
    required this.onSendChat,
    required this.onSendReaction,
    required this.reaction,
    required this.onLeave,
    required this.onPlayerActions,
  });

  final TeamDuelView? duel;

  /// What is left of the turn. This moves between the server's frames and
  /// [duel] does not: the time in that one is as old as the last rebuild, so
  /// nothing here may show it.
  final ValueListenable<Duration> clock;
  final UserDto? me;

  /// Set by a `team_duel.rejected` frame: shown without losing the turn.
  final String error;
  final ScrollController scrollController;
  final ValueChanged<String> onSubmit;

  /// This duel's chat, oldest first — never persisted, exactly as
  /// [DuelScreen.chatLog] is not.
  final List<TeamChatMessage> chatLog;
  final ValueChanged<String> onSendChat;

  /// The player's last message, if it was turned down: a new one puts its text
  /// back into the field.
  final ChatRefusal? chatRefusal;
  final ValueChanged<String> onSendReaction;

  /// The latest reaction any of the other three sent, or null once none is
  /// showing — see [DuelScreen.reaction] for how [TeamReaction.id] replays the
  /// animation for the same emoji twice.
  final TeamReaction? reaction;

  /// The exit button in [DuelSocialBar] — [DuelScreen.onLeave]'s twin, and just
  /// as much a forfeit: the pair loses the duel, not only the player leaving.
  final VoidCallback onLeave;

  /// Opens the report-and-block sheet: for all three other players from the
  /// flag in [DuelSocialBar], with a null chat line, or for one of them from a
  /// long press on their chat message, with its text.
  final void Function(List<UserDto> players, String? chatLine) onPlayerActions;

  @override
  State<TeamDuelScreen> createState() => _TeamDuelScreenState();
}

class _TeamDuelScreenState extends State<TeamDuelScreen> {
  // Held for the whole duel, same as `DuelScreen._focus` — see its own note
  // for why disabling the field on a turn that is not this player's would
  // take the keyboard down with it.
  final _focus = FocusNode();
  final _controller = TextEditingController();

  bool _chatOpen = false;
  final _chatFocus = FocusNode();
  final _chatController = TextEditingController();
  final _chatScroll = ScrollController();

  /// The reaction currently on screen. It is cleared once its animation completes.
  TeamReaction? _shownReaction;
  Timer? _reactionGoneTimer;
  Timer? _translitHintTimer;
  bool _showTransliterationHint = false;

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
  void didUpdateWidget(TeamDuelScreen oldWidget) {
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

    final refusal = widget.chatRefusal;
    if (refusal != null && refusal.id != oldWidget.chatRefusal?.id) {
      // Whatever has been written since is kept as well.
      final draft = _chatController.text.trim();
      final text = draft.isEmpty ? refusal.text : '${refusal.text} $draft';
      _chatController.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      _chatOpen = true;
    }

    if (_chatOpen && (widget.chatLog.length != oldWidget.chatLog.length || refusal != oldWidget.chatRefusal)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_chatScroll.hasClients) return;
        _chatScroll.jumpTo(_chatScroll.position.maxScrollExtent);
      });
    }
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
    super.dispose();
  }

  void _sendChat() {
    final text = _chatController.text;
    if (text.trim().isEmpty) return;
    SoundEffects.instance.playTap();
    widget.onSendChat(text);
    _chatController.clear();
    _chatFocus.requestFocus();
  }

  void _submit() {
    if (widget.duel?.yourTurn != true) return;
    final raw = _controller.text.trim();
    final word = transliterateCyrillicToLatin(raw).toLowerCase();
    if (word.isEmpty) return;
    HapticFeedback.lightImpact();
    SoundEffects.instance.playTap();
    widget.onSubmit(word);
    _controller.clear();
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final duel = widget.duel;
    if (duel == null) {
      // Between leaving a team duel and the next screen there is nothing to
      // draw — see `DuelScreen.build` for the same gap.
      return const SizedBox.shrink();
    }

    // Four people, four colours, and each keeps theirs from the header down
    // through the chain.
    final turn = duel.yourTurn
        ? WBTone.blue
        : duel.partnerTurn
            ? WBTone.teal
            : duel.opponentTwoTurn
                ? WBTone.orange
                : WBTone.rose;
    final turnLabel = duel.yourTurn
        ? 'SENING NAVBATING'
        : duel.partnerTurn
            ? 'SHERIGING NAVBATI'
            : 'RAQIB YOZMOQDA';
    final short = shortCanvas(context);

    return Column(
      children: [
        DuelHeader(
          tone: turn,
          clock: widget.clock,
          turnSeconds: duel.turnSeconds,
          turnLabel: turnLabel,
          left: Column(
            children: [
              DuelTeammate(
                initial: widget.me?.initial ?? '?',
                tone: WBTone.blue,
                name: 'Sen',
                words: duel.yourWords,
                onTurn: duel.yourTurn,
              ),
              const SizedBox(height: 4),
              DuelTeammate(
                initial: duel.partner.initial,
                tone: WBTone.teal,
                name: duel.partner.label,
                words: duel.partnerWords,
                onTurn: duel.partnerTurn,
              ),
            ],
          ),
          right: Column(
            children: [
              DuelTeammate(
                initial: duel.opponentOne.initial,
                tone: WBTone.rose,
                name: duel.opponentOne.label,
                words: duel.opponentOneWords,
                onTurn: duel.opponentOneTurn,
                alignEnd: true,
              ),
              const SizedBox(height: 4),
              DuelTeammate(
                initial: duel.opponentTwo.initial,
                tone: WBTone.orange,
                name: duel.opponentTwo.label,
                words: duel.opponentTwoWords,
                onTurn: duel.opponentTwoTurn,
                alignEnd: true,
              ),
            ],
          ),
        ),
        DuelSocialBar(
          chatOpen: _chatOpen,
          onToggleChat: () {
            SoundEffects.instance.playTap();
            setState(() => _chatOpen = !_chatOpen);
          },
          onReact: widget.onSendReaction,
          onLeave: widget.onLeave,
          onReport: () => widget.onPlayerActions([duel.opponentOne, duel.opponentTwo, duel.partner], null),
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
                    refusal: widget.chatRefusal?.reason,
                    onReportLine: (message) {
                      final senderId = message.senderId;
                      final sender = senderId == null ? null : duel.playerOf(senderId);
                      if (sender != null) widget.onPlayerActions([sender], message.text);
                    },
                  )
                : null,
            chain: Stack(
              children: [
                ListView(
                  controller: widget.scrollController,
                  physics: const DuelChainPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  children: [
                    if (!duel.rated)
                      UnratedNote('Reytingsiz jang: bugun bu jamoa bilan reytingli janglar tugadi'),
                    if (duel.seedWord.isNotEmpty) ...[
                      SeedWordChip(word: duel.seedWord),
                      const SizedBox(height: 9),
                    ],
                    for (final word in duel.chain) ...[
                      TeamChainBubble(
                        word: word.word,
                        side: word.mine
                            ? TeamBubbleSide.mine
                            : word.ally
                                ? TeamBubbleSide.ally
                                : TeamBubbleSide.foe,
                        tone: word.isFoe && word.playerId != duel.opponentOne.id ? WBTone.orange : null,
                        ms: word.spentLabel,
                        speakerLabel: word.mine
                            ? null
                            : word.ally
                                ? duel.partner.label
                                : (word.playerId == duel.opponentOne.id
                                    ? duel.opponentOne.label
                                    : duel.opponentTwo.label),
                      ),
                      const SizedBox(height: 9),
                    ],
                  ],
                ),
                if (_shownReaction != null)
                  Positioned(
                    top: 10,
                    left: 14,
                    child: IgnorePointer(
                      child: FloatingReactionBubble(
                        key: ValueKey(_shownReaction!.id),
                        emoji: _shownReaction!.emoji,
                        sender: _shownReaction!.sender,
                        enableSound: true,
                      ),
                    ),
                  ),
              ],
            ),
            input: DuelInputArea(
              children: [
                Center(child: NeedLetterLine(letter: duel.needLetter, tone: turn)),
                DuelNotes(
                  children: [
                    if (duel.substitutedFrom != null) ...[
                      const SizedBox(height: 6),
                      SubstitutionNote(skipped: duel.substitutedFrom!, needLetter: duel.needLetter),
                    ],
                    if (widget.error.isNotEmpty) ...[
                      const SizedBox(height: 9),
                      DuelErrorStrip(message: widget.error),
                    ],
                    if (_showTransliterationHint && short) ...[
                      const SizedBox(height: 8),
                      TransliterationNote(),
                    ],
                  ],
                ),
                const SizedBox(height: 9),
                DuelWordField(
                  controller: _controller,
                  focusNode: _focus,
                  yourTurn: duel.yourTurn,
                  hint: duel.yourTurn ? "so'zni yoz…" : "navbat kutilmoqda…",
                  formatters: [
                    CyrillicToLatinFormatter(onCyrillicDetected: _onCyrillicInputDetected),
                  ],
                  onSubmit: _submit,
                ),
                if (_showTransliterationHint && !short) ...[
                  const SizedBox(height: 8),
                  TransliterationNote(),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The duel's chat log and the field that adds to it — `DuelScreen._ChatPanel`
/// with a name over every bubble that is not this player's own, since three
/// different people can be talking at once.
class _ChatPanel extends StatelessWidget {
  const _ChatPanel({
    required this.messages,
    required this.scrollController,
    required this.textController,
    required this.focusNode,
    required this.onSend,
    required this.onQuickSend,
    required this.refusal,
    required this.onReportLine,
  });

  final List<TeamChatMessage> messages;
  final ScrollController scrollController;
  final TextEditingController textController;
  final FocusNode focusNode;
  final VoidCallback onSend;
  final ValueChanged<String> onQuickSend;
  final String? refusal;

  /// A long press on a line somebody else wrote.
  final ValueChanged<TeamChatMessage> onReportLine;

  @override
  Widget build(BuildContext context) {
    return DuelChatShell(
      isEmpty: messages.isEmpty,
      isTeam: true,
      scrollController: scrollController,
      textController: textController,
      focusNode: focusNode,
      onSend: onSend,
      onQuickSend: onQuickSend,
      refusal: refusal,
      messageWidgets: [
        for (final message in messages) ...[
          DuelChatLine(
            text: message.text,
            mine: message.mine,
            sender: message.sender,
            onLongPress: message.mine ? null : () => onReportLine(message),
          ),
          const SizedBox(height: 5),
        ],
      ],
    );
  }
}
