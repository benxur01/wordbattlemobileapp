import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio/sound_effects.dart';
import '../theme.dart';
import '../utils/friend_search_helper.dart';
import 'primary_button.dart';
import 'spinner_ring.dart';
import 'synced_text_field.dart';
import 'wb_controls.dart';

/// The search field at the top of the Friends screen. It grows a little and
/// turns blue while it is being used, and shows a spinner in place of its icon
/// while the query is out.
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
    final active = _isActive;
    final iconColor = _hasFocus ? WBColors.accent : WBColors.textA(.62);
    final field = fitField(context, size: 15.5, height: active ? 52 : 48);

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      onTap: () => _focusNode.requestFocus(),
      child: AnimatedContainer(
        key: const ValueKey('friend_search_container'),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        height: field.height,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: _hasFocus ? WBTone.blue.tint : WBColors.bgElevated,
          border: Border.all(color: active ? WBTone.blue.edge : WBColors.border, width: 2),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Semantics(
              label: widget.loading && _hasText ? 'Qidirilmoqda' : null,
              liveRegion: widget.loading && _hasText,
              excludeSemantics: true,
              child: SizedBox(
                width: 22,
                height: 22,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child: widget.loading && _hasText
                      ? SpinnerRing(
                          key: const ValueKey('search_spinner'),
                          size: 18,
                          trackColor: WBColors.border,
                          activeColor: WBTone.blue.fill,
                          strokeWidth: 2.5,
                        )
                      : Icon(
                          key: const ValueKey('search_icon'),
                          Icons.search_rounded,
                          size: 22,
                          color: iconColor,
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
                style: WBText.grotesk(size: 15.5, weight: FontWeight.w600, height: fieldLine),
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(vertical: field.padding - 2),
                  hintText: widget.hintText,
                  hintStyle: WBText.grotesk(
                    size: 15.5,
                    weight: FontWeight.w500,
                    color: WBColors.textA(.55),
                    height: fieldLine,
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
                          borderRadius: BorderRadius.circular(99),
                          semanticLabel: 'Qidiruvni tozalash',
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(color: WBColors.bgPressed, shape: BoxShape.circle),
                            alignment: Alignment.center,
                            child: Icon(Icons.close_rounded, size: 18, color: WBColors.text),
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
    );
  }
}
