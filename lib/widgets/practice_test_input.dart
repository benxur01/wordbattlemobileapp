import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/models.dart';
import '../audio/sound_effects.dart';
import '../theme.dart';
import '../utils/practice_word_validator.dart';
import '../utils/transliteration.dart';
import 'duel_parts.dart';
import 'primary_button.dart';
import 'wb_controls.dart';

export '../utils/practice_word_validator.dart';

/// The practice field: its outline says on every keystroke whether the word is
/// one the rules would take, and it shakes when it is not.
class PracticeTestInput extends StatefulWidget {
  const PracticeTestInput({
    super.key,
    required this.needLetter,
    required this.triedWords,
    required this.onAcceptedWord,
    this.onCheckWord,
    this.enabled = true,
  });

  /// Lowercase or uppercase required starting letter (null while word loads).
  final String? needLetter;

  /// Words the player already passed in this practice session.
  final Set<String> triedWords;

  /// Called once a word passes both local rules and optional server dictionary check.
  final ValueChanged<String> onAcceptedWord;

  /// Optional remote dictionary check. When null, local chain rules decide validity.
  final Future<PracticeCheckDto> Function(String word)? onCheckWord;

  final bool enabled;

  @override
  State<PracticeTestInput> createState() => PracticeTestInputState();
}

class PracticeTestInputState extends State<PracticeTestInput> with SingleTickerProviderStateMixin {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();

  late final AnimationController _shakeController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  PracticeInputPhase _phase = PracticeInputPhase.idle;
  String? _statusMessage;
  bool _hasFocus = false;
  bool _translitHintVisible = false;
  Timer? _statusResetTimer;
  Timer? _translitTimer;

  /// Exposes the current validation phase for diagnostics and widget tests.
  PracticeInputPhase get phase => _phase;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_handleFocusChange);
  }

  @override
  void didUpdateWidget(covariant PracticeTestInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.needLetter != widget.needLetter) {
      resetInput();
    }
  }

  @override
  void dispose() {
    _statusResetTimer?.cancel();
    _translitTimer?.cancel();
    _focus
      ..removeListener(_handleFocusChange)
      ..dispose();
    _controller.dispose();
    _shakeController.dispose();
    super.dispose();
  }

  void _handleFocusChange() {
    if (!mounted) return;
    setState(() => _hasFocus = _focus.hasFocus);
  }

  /// Programmatically prefills a candidate word (for example when a hint chip is tapped).
  void fillWord(String word) {
    final normalized = transliterateCyrillicToLatin(word).trim().toLowerCase();
    _controller.value = TextEditingValue(
      text: normalized,
      selection: TextSelection.collapsed(offset: normalized.length),
    );
    _onTextChanged(normalized);
    _focus.requestFocus();
  }

  /// Clears the field back to its neutral idle validation state.
  void resetInput() {
    _statusResetTimer?.cancel();
    _controller.clear();
    if (!mounted) return;
    setState(() {
      _phase = PracticeInputPhase.idle;
      _statusMessage = null;
    });
  }

  void _triggerShake() {
    HapticFeedback.vibrate();
    _shakeController.forward(from: 0);
  }

  void _onCyrillicDetected(String _) {
    HapticFeedback.selectionClick();
    _translitTimer?.cancel();
    if (!_translitHintVisible && mounted) {
      setState(() => _translitHintVisible = true);
    }
    _translitTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _translitHintVisible = false);
    });
  }

  void _onTextChanged(String value) {
    _statusResetTimer?.cancel();
    final previousPhase = _phase;
    final result = PracticeWordValidator.validateLive(
      value,
      needLetter: widget.needLetter,
      triedWords: widget.triedWords,
    );

    setState(() {
      _phase = result.phase;
      _statusMessage = result.message;
    });

    // Shake immediately when transitioning into invalid on a live keystroke
    // (such as typing the wrong first character), without jerking every extra key.
    if (result.phase == PracticeInputPhase.invalid && previousPhase != PracticeInputPhase.invalid) {
      _triggerShake();
    }
  }

  Future<void> submit() async {
    if (!widget.enabled || _phase == PracticeInputPhase.checking) return;

    _statusResetTimer?.cancel();
    final result = PracticeWordValidator.validateSubmit(
      _controller.text,
      needLetter: widget.needLetter,
      triedWords: widget.triedWords,
    );

    if (result.isInvalid) {
      SoundEffects.instance.playWordError();
      setState(() {
        _phase = PracticeInputPhase.invalid;
        _statusMessage = result.message;
      });
      _triggerShake();
      return;
    }

    final candidate = result.normalizedWord;
    if (widget.onCheckWord != null) {
      setState(() {
        _phase = PracticeInputPhase.checking;
        _statusMessage = "Lug'atdan tekshirilmoqda…";
      });

      final check = await widget.onCheckWord!(candidate);
      if (!mounted) return;

      // Ignore stale responses if the player kept typing while the check was in flight.
      if (_controller.text.trim().toLowerCase() != candidate) {
        _onTextChanged(_controller.text);
        return;
      }

      if (!check.valid) {
        SoundEffects.instance.playWordError();
        setState(() {
          _phase = PracticeInputPhase.invalid;
          _statusMessage = check.reason ?? "Bu so'z ingliz lug'atida yo'q";
        });
        _triggerShake();
        return;
      }
    }

    SoundEffects.instance.playWordSuccess();
    HapticFeedback.lightImpact();
    _controller.clear();
    widget.onAcceptedWord(candidate);

    setState(() {
      _phase = PracticeInputPhase.accepted;
      _statusMessage = "«$candidate» to'g'ri so'z! (+${candidate.length} harf)";
    });

    _statusResetTimer = Timer(const Duration(milliseconds: 2400), () {
      if (!mounted || _controller.text.isNotEmpty) return;
      setState(() {
        _phase = PracticeInputPhase.idle;
        _statusMessage = null;
      });
    });
  }

  /// The hue the field speaks in; null while it has nothing to say.
  WBTone? get _tone => switch (_phase) {
        PracticeInputPhase.valid || PracticeInputPhase.accepted => WBTone.green,
        PracticeInputPhase.invalid => WBTone.red,
        PracticeInputPhase.incomplete || PracticeInputPhase.checking => WBTone.blue,
        PracticeInputPhase.idle => null,
      };

  /// A flat ring around the outline once there is a verdict.
  List<BoxShadow> _ring() {
    final strength = WBTheme.isLight ? 0.85 : 1.0;
    final (color, alpha, width) = switch (_phase) {
      PracticeInputPhase.valid => (WBColors.green, .26, 3.0),
      PracticeInputPhase.accepted => (WBColors.green, .36, 4.0),
      PracticeInputPhase.invalid => (WBColors.red, .28, 3.0),
      PracticeInputPhase.incomplete ||
      PracticeInputPhase.checking ||
      PracticeInputPhase.idle =>
        (Colors.transparent, .0, .0),
    };
    if (width == 0) return const [];
    return [BoxShadow(color: color.withValues(alpha: alpha * strength), spreadRadius: width)];
  }

  static const _height = 58.0;

  @override
  Widget build(BuildContext context) {
    final upperLetter = widget.needLetter?.toUpperCase() ?? '·';
    final hintText = widget.needLetter == null ? "so'z yuklanmoqda…" : "«$upperLetter» dan so'z sinab ko'r…";
    final isChecking = _phase == PracticeInputPhase.checking;
    final tone = _tone;
    final said = tone?.text ?? WBColors.textA(.62);
    final length = _controller.text.trim().length;
    final field = fitField(context, size: 19, height: _height);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedBuilder(
          animation: _shakeController,
          builder: (context, child) {
            final t = _shakeController.value;
            final shakeX = (t == 0.0 || t == 1.0) ? 0.0 : math.sin(t * math.pi * 6) * (1.0 - t) * 10.0;
            return Transform.translate(
              key: const ValueKey('practice_shake_transform'),
              offset: Offset(shakeX, 0),
              child: child,
            );
          },
          child: Row(
            children: [
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  height: field.height,
                  decoration: BoxDecoration(
                    color: isChecking || tone == null || tone == WBTone.blue ? WBColors.bgElevated : tone.tint,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: tone?.fill ?? (_hasFocus ? WBTone.blue.fill : WBColors.border),
                      width: 2.5,
                    ),
                    boxShadow: _ring(),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          focusNode: _focus,
                          enabled: widget.enabled,
                          onChanged: _onTextChanged,
                          onSubmitted: (_) => submit(),
                          textCapitalization: TextCapitalization.none,
                          autocorrect: false,
                          enableSuggestions: false,
                          autofillHints: const [],
                          inputFormatters: [
                            CyrillicToLatinFormatter(onCyrillicDetected: _onCyrillicDetected),
                          ],
                          textInputAction: TextInputAction.send,
                          style: WBText.grotesk(size: 19, weight: FontWeight.w700, height: fieldLine),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: field.padding - 2.5),
                            hintText: hintText,
                            hintStyle: WBText.grotesk(
                              size: 17,
                              weight: FontWeight.w600,
                              color: WBColors.textA(.55),
                              height: fieldLine,
                            ),
                          ),
                        ),
                      ),
                      if (length > 0)
                        Padding(
                          padding: const EdgeInsets.only(right: 7),
                          child: Text(
                            '$length',
                            style: WBText.mono(size: 15, weight: FontWeight.w700, color: said),
                          ),
                        ),
                      if (_phase == PracticeInputPhase.valid || _phase == PracticeInputPhase.accepted)
                        Padding(
                          padding: const EdgeInsets.only(right: 7),
                          child: Icon(Icons.check_circle_rounded, size: 24, color: said),
                        )
                      else if (_phase == PracticeInputPhase.invalid)
                        Padding(
                          padding: const EdgeInsets.only(right: 7),
                          child: Icon(Icons.error_outline_rounded, size: 24, color: said),
                        ),
                      if (_controller.text.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(right: 11),
                          child: Pressable(
                            onTap: resetInput,
                            pressScale: .88,
                            borderRadius: BorderRadius.circular(99),
                            semanticLabel: 'Tozalash',
                            child: Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(color: WBColors.bgPressed, shape: BoxShape.circle),
                              alignment: Alignment.center,
                              child: Icon(Icons.close_rounded, size: 18, color: WBColors.text),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              WBButton(
                onTap: widget.enabled ? submit : null,
                loading: isChecking,
                tone: WBTone.green,
                width: _height,
                height: _height,
                radius: 18,
                padding: EdgeInsets.zero,
                semanticLabel: "So'zni tekshirish",
                child: const Icon(Icons.arrow_upward_rounded, size: 30),
              ),
            ],
          ),
        ),
        if (_statusMessage != null) ...[
          const SizedBox(height: 9),
          Semantics(
            liveRegion: true,
            label: _statusMessage,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: Text(
                _statusMessage!,
                key: ValueKey('${_phase.name}:$_statusMessage'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: WBText.grotesk(size: 14.5, weight: FontWeight.w700, color: said),
              ),
            ),
          ),
        ],
        if (_translitHintVisible) ...[
          const SizedBox(height: 8),
          TransliterationNote(),
        ],
      ],
    );
  }
}
