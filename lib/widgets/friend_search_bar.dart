import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme.dart';
import '../utils/friend_search_helper.dart';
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

  @override
  Widget build(BuildContext context) {
    final active = _isActive;
    final radius = active ? 18.0 : 16.0;
    final fillColor = _hasFocus
        ? WBColors.whiteA(.085)
        : active
            ? WBColors.whiteA(.065)
            : WBColors.whiteA(.05);
    final borderColor = _hasFocus
        ? WBColors.accentA(.58)
        : active
            ? WBColors.accentA(.32)
            : WBColors.whiteA(.11);
    final iconColor = _hasFocus
        ? WBColors.accent
        : active
            ? WBColors.textA(.72)
            : WBColors.textA(.42);

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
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
                color: WBColors.accentA(.18),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: AnimatedContainer(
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
                    child: Icon(
                      Icons.search_rounded,
                      size: 19,
                      color: iconColor,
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
                          color: WBColors.textA(.4),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
