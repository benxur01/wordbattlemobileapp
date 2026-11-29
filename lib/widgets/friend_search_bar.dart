import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio/sound_effects.dart';
import '../theme.dart';
import '../utils/friend_search_helper.dart';
import 'primary_button.dart';
import 'spinner_ring.dart';
import 'synced_text_field.dart';

/// Expanding frosted-glass search bar for the Friends screen with an animated
/// active focus state and instant query feedback.
class FriendSearchBar extends StatefulWidget {
  const FriendSearchBar({
    super.key,
    required this.value,
    required this.onChanged,
    this.onClear,
    this.focusNode,
    this.hintText = "taxallus bo'yicha qidirish",
    this.loading = false,
  });

  final String value;
  final ValueChanged<String> onChanged;
  final VoidCallback? onClear;
  final FocusNode? focusNode;
  final String hintText;
  final bool loading;

  @override
  State<FriendSearchBar> createState() => _FriendSearchBarState();
}

class _FriendSearchBarState extends State<FriendSearchBar> {
  FocusNode? _ownedFocusNode;
  bool _hasFocus = false;

  FocusNode get _focusNode => widget.focusNode ?? (_ownedFocusNode ??= FocusNode());

  bool get _hasText => FriendSearchHelper.hasClearableText(widget.value);

  bool get _isActive => _hasFocus || _hasText;

  @override
  void initState() {
    super.initState();
    _hasFocus = _focusNode.hasFocus;
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(covariant FriendSearchBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      final previous = oldWidget.focusNode ?? _ownedFocusNode;
      previous?.removeListener(_onFocusChanged);
      if (widget.focusNode != null && _ownedFocusNode != null) {
        _ownedFocusNode!.dispose();
        _ownedFocusNode = null;
      }
      _hasFocus = _focusNode.hasFocus;
      _focusNode.addListener(_onFocusChanged);
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _ownedFocusNode?.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    final focused = _focusNode.hasFocus;
    if (focused == _hasFocus) return;
    setState(() => _hasFocus = focused);
  }

  void _handleClear() {
    HapticFeedback.selectionClick();
    SoundEffects.instance.playTap();
    if (widget.onClear != null) {
      widget.onClear!();
    } else {
      widget.onChanged('');
    }
    _focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final isLight = WBTheme.isLight;
    final active = _isActive;
    final radius = active ? 18.0 : 16.0;
    final fillColor = isLight
        ? (_hasFocus
            ? WBColors.bgSurface
            : active
                ? Colors.white.withValues(alpha: .94)
                : Colors.white.withValues(alpha: .82))
        : (_hasFocus
            ? WBColors.whiteA(.09)
            : active
                ? WBColors.whiteA(.068)
                : WBColors.whiteA(.05));
    final borderColor = isLight
        ? (_hasFocus
            ? WBColors.accent.withValues(alpha: .72)
            : active
                ? WBColors.accent.withValues(alpha: .38)
                : WBColors.hairlineStrong)
        : (_hasFocus
            ? WBColors.accentA(.58)
            : active
                ? WBColors.accentA(.32)
                : WBColors.whiteA(.11));
    final iconColor = _hasFocus
        ? WBColors.accent
        : active
            ? WBColors.textA(.72)
            : WBColors.textA(.42);
    final clearFillColor = isLight ? WBColors.bgElevated : WBColors.whiteA(.09);
    final clearBorderColor = isLight ? WBColors.hairlineStrong : WBColors.whiteA(.14);
    final specularColor = Colors.white.withValues(
      alpha: isLight ? (_hasFocus ? .9 : .7) : (_hasFocus ? .22 : .12),
    );

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      onTap: () => _focusNode.requestFocus(),
      child: AnimatedContainer(
        key: const ValueKey('friend_search_container'),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        height: active ? 52 : 48,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: [
            if (_hasFocus)
              BoxShadow(
                color: WBColors.accentA(isLight ? .14 : .18),
                blurRadius: 16,
                offset: const Offset(0, 4),
              )
            else if (isLight)
              BoxShadow(
                color: WBColors.shadow.withValues(alpha: .5),
                blurRadius: 10,
                offset: const Offset(0, 2),
              ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Stack(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  padding: EdgeInsets.symmetric(horizontal: active ? 16 : 15),
                  decoration: BoxDecoration(
                    color: fillColor,
                    border: Border.all(color: borderColor, width: _hasFocus ? 1.4 : 1.0),
                    borderRadius: BorderRadius.circular(radius),
                  ),
                  child: Row(
                    children: [
                      AnimatedScale(
                        scale: _hasFocus ? 1.08 : 1.0,
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutBack,
                        child: Semantics(
                          label: widget.loading && _hasText ? 'Qidirilmoqda' : null,
                          liveRegion: widget.loading && _hasText,
                          excludeSemantics: true,
                          child: SizedBox(
                            width: 20,
                            height: 20,
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 160),
                              child: widget.loading && _hasText
                                  ? SpinnerRing(
                                      key: const ValueKey('search_spinner'),
                                      size: 16,
                                      trackColor: WBColors.whiteA(.14),
                                      activeColor: WBColors.accent,
                                      strokeWidth: 2.1,
                                    )
                                  : Icon(
                                      key: const ValueKey('search_icon'),
                                      Icons.search_rounded,
                                      size: 19,
                                      color: iconColor,
                                    ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: SyncedTextField(
                          value: widget.value,
                          focusNode: _focusNode,
                          onChanged: widget.onChanged,
                          textCapitalization: TextCapitalization.none,
                          autocorrect: false,
                          enableSuggestions: false,
                          textInputAction: TextInputAction.search,
                          style: WBText.grotesk(size: 14.5, weight: FontWeight.w500),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            hintText: widget.hintText,
                            hintStyle: WBText.grotesk(
                              size: 14.5,
                              weight: FontWeight.w500,
                              color: WBColors.textA(.42),
                            ),
                          ),
                        ),
                      ),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOutCubic,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 180),
                          switchInCurve: Curves.easeOutBack,
                          switchOutCurve: Curves.easeInCubic,
                          transitionBuilder: (child, animation) => FadeTransition(
                            opacity: animation,
                            child: ScaleTransition(scale: animation, child: child),
                          ),
                          child: _hasText
                              ? Padding(
                                  key: const ValueKey('friend_search_clear_slot'),
                                  padding: const EdgeInsets.only(left: 8),
                                  child: Pressable(
                                    key: const ValueKey('friend_search_clear_button'),
                                    onTap: _handleClear,
                                    pressScale: .88,
                                    hoverColor: WBColors.whiteA(.12),
                                    borderRadius: BorderRadius.circular(10),
                                    semanticLabel: 'Qidiruvni tozalash',
                                    child: Container(
                                      width: 28,
                                      height: 28,
                                      decoration: BoxDecoration(
                                        color: clearFillColor,
                                        border: Border.all(color: clearBorderColor),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      alignment: Alignment.center,
                                      child: Icon(
                                        Icons.close_rounded,
                                        size: 15,
                                        color: WBColors.textA(.74),
                                      ),
                                    ),
                                  ),
                                )
                              : const SizedBox.shrink(
                                  key: ValueKey('friend_search_clear_empty'),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  top: 0,
                  left: radius,
                  right: radius,
                  height: 1,
                  child: IgnorePointer(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      color: specularColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
