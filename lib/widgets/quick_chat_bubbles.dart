import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio/sound_effects.dart';
import '../theme.dart';
import '../utils/quick_chat_catalog.dart';

/// Horizontal one-tap canned chat bubbles strip for live duels, featuring
/// tactile click haptics, tap audio feedback, and client-side send throttling.
class QuickChatBubbles extends StatefulWidget {
  const QuickChatBubbles({
    super.key,
    required this.onSend,
    this.phrases,
    this.isTeam = false,
    this.cooldown = QuickChatCatalog.defaultCooldown,
    this.enableHaptics = true,
    this.enableAudio = true,
    this.onHapticFeedback,
    this.onAudioFeedback,
    this.clock,
  });

  final ValueChanged<String> onSend;
  final List<QuickChatPhrase>? phrases;
  final bool isTeam;
  final Duration cooldown;
  final bool enableHaptics;
  final bool enableAudio;
  final VoidCallback? onHapticFeedback;
  final VoidCallback? onAudioFeedback;
  final DateTime Function()? clock;

  @override
  State<QuickChatBubbles> createState() => _QuickChatBubblesState();
}

class _QuickChatBubblesState extends State<QuickChatBubbles> {
  late QuickChatCooldown _throttle = QuickChatCooldown(duration: widget.cooldown);
  Timer? _cooldownTimer;
  String? _activeSentId;
  bool _coolingDown = false;

  DateTime _now() => widget.clock?.call() ?? DateTime.now();

  List<QuickChatPhrase> get _items =>
      widget.phrases ?? QuickChatCatalog.forDuel(isTeam: widget.isTeam);

  @override
  void didUpdateWidget(covariant QuickChatBubbles oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cooldown != widget.cooldown) {
      _throttle = QuickChatCooldown(duration: widget.cooldown);
      _cooldownTimer?.cancel();
      _activeSentId = null;
      _coolingDown = false;
    }
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    super.dispose();
  }

  void _handleTap(QuickChatPhrase phrase) {
    final normalized = QuickChatCatalog.normalizeMessage(phrase.message);
    if (normalized == null) return;
    if (!_throttle.tryAcquire(_now())) return;

    if (widget.enableHaptics) {
      if (widget.onHapticFeedback != null) {
        widget.onHapticFeedback!();
      } else {
        HapticFeedback.selectionClick();
      }
    }
    if (widget.enableAudio) {
      if (widget.onAudioFeedback != null) {
        widget.onAudioFeedback!();
      } else {
        SoundEffects.instance.playTap();
      }
    }

    _cooldownTimer?.cancel();
    setState(() {
      _activeSentId = phrase.id;
      _coolingDown = true;
    });
    _cooldownTimer = Timer(widget.cooldown, () {
      if (!mounted) return;
      setState(() {
        _activeSentId = null;
        _coolingDown = false;
      });
    });

    widget.onSend(normalized);
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    if (items.isEmpty) return const SizedBox.shrink();

    return Semantics(
      container: true,
      label: 'Tezkor xabarlar',
      child: SizedBox(
        key: const ValueKey('quick_chat_bubbles_bar'),
        height: 34,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(width: 7),
          itemBuilder: (context, index) {
            final phrase = items[index];
            return _QuickChatPill(
              key: ValueKey('quick_chat_${phrase.id}'),
              phrase: phrase,
              sent: _activeSentId == phrase.id,
              dimmed: _coolingDown && _activeSentId != phrase.id,
              onTap: () => _handleTap(phrase),
            );
          },
        ),
      ),
    );
  }
}

class _QuickChatPill extends StatefulWidget {
  const _QuickChatPill({
    super.key,
    required this.phrase,
    required this.sent,
    required this.dimmed,
    required this.onTap,
  });

  final QuickChatPhrase phrase;
  final bool sent;
  final bool dimmed;
  final VoidCallback onTap;

  @override
  State<_QuickChatPill> createState() => _QuickChatPillState();
}

class _QuickChatPillState extends State<_QuickChatPill> {
  bool _pressed = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final isLight = WBTheme.isLight;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final bgColor = isLight
        ? (widget.sent
            ? WBColors.accent.withValues(alpha: .14)
            : _hovered
                ? WBColors.bgElevated
                : WBColors.bgSurface)
        : (widget.sent
            ? WBColors.accentA(.22)
            : _hovered
                ? WBColors.whiteA(.10)
                : WBColors.whiteA(.06));
    final borderColor = isLight
        ? (widget.sent ? WBColors.accent.withValues(alpha: .65) : WBColors.hairlineStrong)
        : (widget.sent ? WBColors.accentA(.62) : WBColors.whiteA(.12));
    final textColor = widget.sent
        ? WBColors.accent
        : (isLight ? WBColors.text : WBColors.textA(.86));

    return Semantics(
      button: true,
      enabled: !widget.dimmed,
      label: 'Tezkor xabar yuborish: ${widget.phrase.message}',
      child: ExcludeSemantics(
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            onTap: widget.onTap,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            child: AnimatedScale(
              scale: reduceMotion ? 1.0 : (_pressed ? 0.93 : (widget.sent ? 1.03 : 1.0)),
              duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 140),
              curve: Curves.easeOutBack,
              child: AnimatedOpacity(
                opacity: widget.dimmed ? 0.58 : 1.0,
                duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 140),
                child: AnimatedContainer(
                  duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 160),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                  decoration: BoxDecoration(
                    color: bgColor,
                    border: Border.all(color: borderColor),
                    borderRadius: BorderRadius.circular(99),
                    boxShadow: [
                      if (widget.sent)
                        BoxShadow(
                          color: WBColors.accentA(isLight ? .20 : .24),
                          blurRadius: 10,
                          offset: const Offset(0, 2),
                        )
                      else if (isLight)
                        BoxShadow(
                          color: WBColors.shadow.withValues(alpha: .35),
                          blurRadius: 4,
                          offset: const Offset(0, 1),
                        ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(widget.phrase.emoji, style: const TextStyle(fontSize: 13)),
                      const SizedBox(width: 5),
                      Text(
                        widget.phrase.message,
                        style: WBText.grotesk(
                          size: 12,
                          weight: FontWeight.w600,
                          color: textColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
