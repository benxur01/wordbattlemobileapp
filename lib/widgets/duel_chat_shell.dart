import 'package:flutter/material.dart';

import '../theme.dart';
import 'primary_button.dart';
import 'quick_chat_bubbles.dart';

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
    OutlineInputBorder line(Color color) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: color, width: 2),
        );

    return Container(
      constraints: const BoxConstraints(maxHeight: 156),
      decoration: BoxDecoration(
        color: WBColors.bgElevated,
        border: Border(bottom: BorderSide(color: WBColors.border, width: 2)),
      ),
      child: Column(
        children: [
          Expanded(
            child: isEmpty
                ? Center(
                    child: Text(
                      "Hali xabar yo'q",
                      style: WBText.grotesk(size: 14, weight: FontWeight.w500, color: WBColors.textA(.68)),
                    ),
                  )
                : ListView(
                    controller: scrollController,
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 2),
                    children: messageWidgets,
                  ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 5),
            child: QuickChatBubbles(
              isTeam: isTeam,
              onSend: onQuickSend,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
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
                      style: WBText.grotesk(size: 14.5, weight: FontWeight.w500),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: WBColors.bgSurface,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10.5),
                        hintText: 'Xabar yoz…',
                        hintStyle: WBText.grotesk(size: 14.5, color: WBColors.textA(.62)),
                        border: line(WBColors.border),
                        enabledBorder: line(WBColors.border),
                        focusedBorder: line(WBTone.blue.fill),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                WBButton(
                  onTap: onSend,
                  tone: WBTone.blue,
                  width: 44,
                  height: 40,
                  radius: 14,
                  padding: EdgeInsets.zero,
                  semanticLabel: 'Xabarni yuborish',
                  child: const Icon(Icons.arrow_upward_rounded, size: 22),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
