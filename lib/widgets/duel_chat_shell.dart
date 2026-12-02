import 'package:flutter/material.dart';

import '../theme.dart';
import 'primary_button.dart';
import 'quick_chat_bubbles.dart';
import 'stroke_glyph.dart';

/// Shared collapsible chat drawer for 1v1 and 2v2 duels combining the live
/// message log, one-tap canned chat bubbles, and free-text composer.
class DuelChatShell extends StatelessWidget {
  const DuelChatShell({
    super.key,
    required this.isEmpty,
    required this.messageWidgets,
    required this.scrollController,
    required this.textController,
    required this.focusNode,
    required this.onSend,
    required this.onQuickSend,
    this.isTeam = false,
  });

  final bool isEmpty;
  final List<Widget> messageWidgets;
  final ScrollController scrollController;
  final TextEditingController textController;
  final FocusNode focusNode;
  final VoidCallback onSend;
  final ValueChanged<String> onQuickSend;
  final bool isTeam;

  @override
  Widget build(BuildContext context) {
    final isLight = WBTheme.isLight;
    final shellBg = isLight ? WBColors.bgElevated.withValues(alpha: .72) : WBColors.whiteA(.02);
    final fieldFill = isLight ? WBColors.bgSurface : WBColors.whiteA(.05);
    final fieldBorder = isLight ? WBColors.hairlineStrong : WBColors.whiteA(.13);

    return Container(
      constraints: const BoxConstraints(maxHeight: 184),
      decoration: BoxDecoration(
        color: shellBg,
        border: Border(bottom: BorderSide(color: WBColors.whiteA(.07))),
      ),
      child: Column(
        children: [
          Expanded(
            child: isEmpty
                ? Center(
                    child: Text(
                      "Hali xabar yo'q",
                      style: WBText.grotesk(size: 12.5, color: WBColors.textA(.35)),
                    ),
                  )
                : ListView(
                    controller: scrollController,
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                    children: messageWidgets,
                  ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 6),
            child: QuickChatBubbles(
              isTeam: isTeam,
              onSend: onQuickSend,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 40,
                    child: TextField(
                      controller: textController,
                      focusNode: focusNode,
                      onSubmitted: (_) => onSend(),
                      textInputAction: TextInputAction.send,
                      maxLength: 200,
                      buildCounter: (
                        BuildContext context, {
                        required int currentLength,
                        required bool isFocused,
                        required int? maxLength,
                      }) =>
                          null,
                      style: WBText.grotesk(size: 13.5),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: fieldFill,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                        hintText: 'Xabar yoz…',
                        hintStyle: WBText.grotesk(size: 13.5, color: WBColors.textA(.3)),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: fieldBorder),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: fieldBorder),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: WBColors.accentA(.6)),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Pressable(
                  onTap: onSend,
                  pressScale: .95,
                  borderRadius: BorderRadius.circular(14),
                  semanticLabel: 'Xabarni yuborish',
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      gradient: wbAccentGradient,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    alignment: Alignment.center,
                    child: StrokeGlyph.chevronRight(
                      size: 12,
                      thickness: 2.5,
                      color: WBColors.accentInk,
                      offset: const Offset(-3, 0),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
