import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';
import 'primary_button.dart';

/// A row of mutually exclusive choices sunk into one track — the leaderboard's
/// two boards, the appearance picker.
class WBSegmentedBar extends StatelessWidget {
  const WBSegmentedBar({super.key, required this.children});

  /// [WBSegment]s, each taking an equal share of the width.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: WBColors.bgDeep,
          border: Border.all(color: WBColors.border, width: 2),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(children: [for (final child in children) Expanded(child: child)]),
      );
}

class WBSegment extends StatelessWidget {
  const WBSegment({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
    this.count,
    this.dot,
    this.tone,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  /// How many things the choice would show, after its label.
  final int? count;

  /// A dot before the label, for a choice with news of its own.
  final Color? dot;

  /// Blue unless what the choice shows has a colour of its own.
  final WBTone? tone;

  @override
  Widget build(BuildContext context) {
    final tone = this.tone ?? WBTone.blue;
    final style = WBText.grotesk(
      size: 14.5,
      weight: FontWeight.w700,
      color: active ? tone.text : WBColors.textA(.6),
    );
    return Semantics(
      selected: active,
      child: Pressable(
        onTap: active ? null : onTap,
        pressScale: .97,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          // Grows with the label, which has its tails cut off otherwise.
          constraints: const BoxConstraints(minHeight: 42),
          decoration: BoxDecoration(
            color: active ? tone.tint : Colors.transparent,
            border: Border.all(color: active ? tone.edge : Colors.transparent, width: 2),
            borderRadius: BorderRadius.circular(12),
          ),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dot != null) ...[
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                ),
                const SizedBox(width: 7),
              ],
              Flexible(
                child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
              ),
              if (count != null) ...[
                const SizedBox(width: 6),
                Text('$count', style: style.copyWith(color: tone.text)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// One of a wrap of options: a topic, a length, a nickname to take instead.
class WBChoiceChip extends StatelessWidget {
  const WBChoiceChip({
    super.key,
    required this.label,
    required this.onTap,
    this.selected = false,
    required this.tone,
    this.dot,
    this.semanticLabel,
  });

  final String label;
  final VoidCallback? onTap;
  final bool selected;
  final WBTone tone;

  /// A sample of what is being chosen, when that is a colour.
  final Color? dot;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final name = Text(
      label,
      style: WBText.grotesk(
        size: 14,
        weight: FontWeight.w700,
        color: selected ? tone.text : WBColors.textA(.72),
      ),
    );
    return Semantics(
      selected: selected,
      child: Pressable.builder(
        onTap: onTap,
        semanticLabel: semanticLabel,
        builder: (context, pressed, hovered) => ChunkyFace(
          face: selected ? tone.tint : WBColors.bgSurface,
          border: selected ? tone.edge : WBColors.border,
          lip: selected ? tone.edge : WBColors.border,
          pressed: pressed,
          radius: 14,
          depth: 2,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
            child: dot == null
                ? name
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 13,
                        height: 13,
                        decoration: BoxDecoration(color: dot, borderRadius: BorderRadius.circular(4)),
                      ),
                      const SizedBox(width: 8),
                      Flexible(child: name),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// The line a one-line field is typed on, for [TextStyle.height]: the letters
/// with their tails and a little over.
const fieldLine = 1.25;

/// How high a field for type of [size] is, and the padding over and under its
/// line, border included: [height], or more once a line no longer fits.
///
/// A text wider than its field is cut to the line the field leaves it, so there
/// has to be a whole one. A fixed height less a fixed padding left less than
/// that: a long word lost the lower half of its letters at 1.3× type, and at 2×
/// all but the dots on them.
({double height, double padding}) fitField(
  BuildContext context, {
  required double size,
  required double height,
}) {
  final line = MediaQuery.textScalerOf(context).scale(size) * fieldLine;
  final room = math.max(height, line + 5);
  return (height: room, padding: (room - line) / 2);
}

/// The frame around a text field: what goes in it on a small line of its own,
/// and a border that turns blue while the cursor is inside.
class WBFieldBox extends StatefulWidget {
  const WBFieldBox({super.key, required this.label, required this.child, this.trailing, this.tone});

  final String label;
  final Widget child;

  /// Across from the label: a counter, usually.
  final Widget? trailing;

  /// The colour of the verdict on what was typed; null while there is none.
  final WBTone? tone;

  @override
  State<WBFieldBox> createState() => _WBFieldBoxState();
}

class _WBFieldBoxState extends State<WBFieldBox> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tone = widget.tone ?? (_focused ? WBTone.blue : null);
    return Focus(
      // Only listens for the field inside it; never takes the focus itself.
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.fromLTRB(15, 9, 15, 9),
        decoration: BoxDecoration(
          color: WBColors.bgElevated,
          border: Border.all(color: tone?.fill ?? WBColors.border, width: 2),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: WBText.caps(size: 11.5, color: tone?.text ?? WBColors.textA(.7)),
                  ),
                ),
                if (widget.trailing != null) ...[const SizedBox(width: 8), widget.trailing!],
              ],
            ),
            const SizedBox(height: 4),
            widget.child,
          ],
        ),
      ),
    );
  }
}

/// Filters a list that is already on the phone. [controller]'s owner rebuilds on
/// every [onChanged], which is also how the clear button comes and goes.
class WBSearchField extends StatelessWidget {
  const WBSearchField({super.key, required this.controller, required this.hint, required this.onChanged});

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final field = fitField(context, size: 15.5, height: 48);
    return Container(
      height: field.height,
      padding: const EdgeInsets.fromLTRB(14, 0, 9, 0),
      decoration: BoxDecoration(
        color: WBColors.bgElevated,
        border: Border.all(color: WBColors.border, width: 2),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 22, color: WBColors.textA(.62)),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              style: WBText.grotesk(size: 15.5, weight: FontWeight.w600, height: fieldLine),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(vertical: field.padding - 2),
                hintText: hint,
                hintMaxLines: 1,
                hintStyle: WBText.grotesk(
                  size: 15.5,
                  weight: FontWeight.w500,
                  color: WBColors.textA(.55),
                  height: fieldLine,
                ),
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            Pressable(
              onTap: () {
                controller.clear();
                onChanged('');
              },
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
        ],
      ),
    );
  }
}

/// The square a choice is ticked in. Only the mark: what it stands beside is
/// what takes the tap.
class WBCheckBox extends StatelessWidget {
  const WBCheckBox({super.key, required this.checked});

  final bool checked;

  @override
  Widget build(BuildContext context) {
    final tone = WBTone.green;
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: checked ? tone.fill : Colors.transparent,
        border: Border.all(color: checked ? tone.lip : WBColors.borderStrong, width: 2),
        borderRadius: BorderRadius.circular(9),
      ),
      alignment: Alignment.center,
      child: checked ? Icon(Icons.check_rounded, size: 20, color: tone.ink) : null,
    );
  }
}

/// An action that is only its own words: "clear", "start again", "forgot it?".
class WBTextLink extends StatelessWidget {
  const WBTextLink({
    super.key,
    required this.label,
    required this.onTap,
    this.tone,
    this.size = 14.5,
    this.semanticLabel,
  });

  final String label;
  final VoidCallback? onTap;

  /// Blue unless the words belong to something with a colour of its own.
  final WBTone? tone;
  final double size;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      pressScale: .95,
      borderRadius: BorderRadius.circular(10),
      semanticLabel: semanticLabel,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: WBText.grotesk(
            size: size,
            weight: FontWeight.w700,
            color: onTap == null ? WBColors.textA(.5) : (tone ?? WBTone.blue).text,
          ),
        ),
      ),
    );
  }
}

/// A thick bar with a highlight along its top, filling up in [tone].
class WBProgressBar extends StatelessWidget {
  const WBProgressBar({super.key, required this.value, required this.tone, this.height = 14, this.track});

  /// 0 to 1; anything outside is clamped.
  final double value;
  final WBTone tone;
  final double height;

  /// What shows where the bar has not reached yet. Its own colour on a tinted
  /// card, the palette's track everywhere else.
  final Color? track;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: track ?? WBColors.border,
        borderRadius: BorderRadius.circular(99),
      ),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: value.clamp(0.0, 1.0)),
        duration: reducedMotion(context) ? Duration.zero : const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
        builder: (context, filled, _) => LayoutBuilder(
          builder: (context, constraints) => Align(
            alignment: Alignment.centerLeft,
            child: filled <= 0
                ? const SizedBox.shrink()
                : Container(
                    // Never narrower than it is tall, or the first step would
                    // be a sliver with no rounded end.
                    width: (constraints.maxWidth * filled).clamp(height, constraints.maxWidth),
                    height: height,
                    padding: EdgeInsets.fromLTRB(height * .55, height * .22, height * .55, 0),
                    decoration: BoxDecoration(color: tone.fill, borderRadius: BorderRadius.circular(99)),
                    alignment: Alignment.topCenter,
                    child: Container(
                      height: height * .24,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .38),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// How a [Slider] looks in the app: a track as thick as [WBProgressBar] and a
/// knob big enough for a thumb.
SliderThemeData wbSliderTheme(WBTone tone) => SliderThemeData(
      trackHeight: 14,
      trackShape: const RoundedRectSliderTrackShape(),
      activeTrackColor: tone.fill,
      inactiveTrackColor: WBColors.border,
      disabledActiveTrackColor: WBColors.borderStrong,
      disabledInactiveTrackColor: WBColors.border,
      // One dot for every step would be a dotted line.
      activeTickMarkColor: Colors.transparent,
      inactiveTickMarkColor: Colors.transparent,
      disabledActiveTickMarkColor: Colors.transparent,
      disabledInactiveTickMarkColor: Colors.transparent,
      overlayColor: tone.fill.withValues(alpha: .16),
      thumbShape: _Knob(tone),
    );

class _Knob extends SliderComponentShape {
  const _Knob(this.tone);

  final WBTone tone;

  static const _radius = 14.0;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size.fromRadius(_radius);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final on = enableAnimation.value;
    final face = Color.lerp(WBColors.borderStrong, tone.fill, on)!;
    final lip = Color.lerp(WBColors.border, tone.lip, on)!;
    context.canvas
      ..drawCircle(center.translate(0, 2.5), _radius, Paint()..color = lip)
      ..drawCircle(center, _radius, Paint()..color = face)
      ..drawCircle(center, _radius * .42, Paint()..color = Colors.white);
  }
}
