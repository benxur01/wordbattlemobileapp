import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';
import 'primary_button.dart';
import 'quick_chat_bubbles.dart';
import 'wb_controls.dart';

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
    this.refusal,
  });

  final bool isEmpty;
  final List<Widget> messageWidgets;
  final ScrollController scrollController;
  final TextEditingController textController;
  final FocusNode focusNode;
  final VoidCallback onSend;
  final ValueChanged<String> onQuickSend;
  final bool isTeam;

  /// Why the last message did not go through; its text is back in the field.
  /// Over a keyboard on a short phone there is no room to say it here, and
  /// `AppRoot` puts it in a banner as well.
  final String? refusal;

  /// The field to write in, without which there is no chat.
  static double minHeight(BuildContext context) => _fit(context).height + 10;

  /// The field with [lines] of a refusal above it.
  static double reasonHeight(BuildContext context, int lines) =>
      minHeight(context) + 13 + MediaQuery.textScalerOf(context).scale(13) * 1.3 * lines;

  static ({double height, double padding}) _fit(BuildContext context) =>
      fitField(context, size: 14.5, height: 40);

  @override
  Widget build(BuildContext context) {
    final field = _fit(context);
    // Above the field comes a line of the chat itself, and only then the quick
    // replies. What there is no room for is left out rather than cut through.
    final chatLine = MediaQuery.textScalerOf(context).scale(14) * 1.45;
    final refusal = this.refusal;
    OutlineInputBorder line(Color color) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: color, width: 2),
        );

    return Container(
      constraints: BoxConstraints(maxHeight: refusal == null ? 156 : math.max(156, reasonHeight(context, 3))),
      decoration: BoxDecoration(
        color: WBColors.bgElevated,
        border: Border(bottom: BorderSide(color: WBColors.border, width: 2)),
      ),
      child: LayoutBuilder(
        builder: (context, room) => Column(
          children: [
            Expanded(
              child: refusal != null
                  // From the bottom up: whatever else there is no room for,
                  // this is what has to be read.
                  ? SingleChildScrollView(
                      reverse: true,
                      padding: const EdgeInsets.fromLTRB(20, 6, 20, 5),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ...messageWidgets,
                          if (room.maxHeight >= reasonHeight(context, 2))
                            Text(
                              refusal,
                              style: WBText.grotesk(
                                size: 13,
                                weight: FontWeight.w600,
                                height: 1.3,
                                color: WBTone.red.text,
                              ),
                            ),
                        ],
                      ),
                    )
                  : isEmpty
                      ? Center(
                          child: room.maxHeight - field.height < chatLine + 8
                              ? null
                              : Text(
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
            if (room.maxHeight - field.height >= chatLine * (refusal == null ? 1 : 3) + 51)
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
                      height: field.height,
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
                        style: WBText.grotesk(size: 14.5, weight: FontWeight.w500, height: fieldLine),
                        // A little above the middle, like the word field's.
                        textAlignVertical: TextAlignVertical.top,
                        decoration: InputDecoration(
                          isDense: true,
                          filled: true,
                          fillColor: WBColors.bgSurface,
                          contentPadding: EdgeInsets.fromLTRB(14, field.padding - 1.5, 14, field.padding + 1.5),
                          hintText: 'Xabar yoz…',
                          hintStyle: WBText.grotesk(size: 14.5, color: WBColors.textA(.62), height: fieldLine),
                          border: line(WBColors.border),
                          enabledBorder: line(refusal == null ? WBColors.border : WBTone.red.fill),
                          focusedBorder: line(refusal == null ? WBTone.blue.fill : WBTone.red.fill),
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
      ),
    );
  }
}
