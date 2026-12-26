import 'package:flutter/material.dart';

import '../theme.dart';
import 'whole_words.dart';

/// The panel that slides up over a screen: rounded top corners, a 2px line
/// around them, and the handle that says it can be pulled back down.
class WBSheet extends StatelessWidget {
  const WBSheet({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(20, 10, 20, 20),
  });

  final Widget child;
  final EdgeInsets padding;

  static const corners = BorderRadius.vertical(top: Radius.circular(28));

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(color: WBColors.border, borderRadius: corners),
      child: Container(
        // The line runs along the top and fades out down the sides with the
        // corners. Drawn as a gap rather than a border: Flutter cannot round a
        // border that is missing one of its sides.
        margin: const EdgeInsets.only(top: 2),
        padding: padding,
        decoration: BoxDecoration(color: WBColors.bgPanel, borderRadius: corners),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 5,
                decoration: BoxDecoration(
                  color: WBColors.borderStrong,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Flexible(child: child),
          ],
        ),
      ),
    );
  }
}

/// A question that has to be answered before anything else. [actions] are
/// full-width buttons, stacked with the one that does it on top.
class WBDialog extends StatelessWidget {
  const WBDialog({super.key, required this.title, required this.child, required this.actions});

  final String title;
  final Widget child;
  final List<Widget> actions;

  /// The usual body of one: a couple of sentences.
  static Widget message(String text) => Text(
        text,
        style: WBText.grotesk(size: 14.5, height: 1.45, color: WBColors.textA(.76)),
      );

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: WBColors.bgPanel,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      // The keyboard leaves a dialog with a field in it no room to spare.
      insetPadding: EdgeInsets.symmetric(
        horizontal: 22,
        vertical: MediaQuery.viewInsetsOf(context).bottom > 0 ? 8 : 24,
      ),
      // Keeps step with the keyboard: the field scrolls into view as the
      // keyboard comes up, and a dialog still shrinking after that hides it
      // again.
      insetAnimationDuration: Duration.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: WBColors.border, width: 2),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              WholeWords(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: WBText.grotesk(size: 20, weight: FontWeight.w700, height: 1.25),
                ),
              ),
              const SizedBox(height: 9),
              Flexible(child: SingleChildScrollView(child: child)),
              const SizedBox(height: 20),
              for (final (i, action) in actions.indexed) ...[
                if (i > 0) const SizedBox(height: 10),
                action,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
