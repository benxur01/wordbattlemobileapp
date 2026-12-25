import 'package:flutter/material.dart';

import '../theme.dart';
import 'spinner_ring.dart';

/// Draws a control that shows its own pressed state — see [Pressable.builder].
typedef PressableBuilder = Widget Function(BuildContext context, bool pressed, bool hovered);

/// Everything tappable in the app goes through here: the gesture, the semantics
/// and the press feedback. The plain constructor shrinks its child a little
/// while it is held; [Pressable.builder] hands the pressed state over instead.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required Widget this.child,
    this.onTap,
    this.pressScale = 0.98,
    this.hoverColor,
    this.borderRadius,
    this.semanticLabel,
  }) : builder = null;

  /// For the controls that answer a press by moving rather than shrinking —
  /// [WBButton] and a tappable [WBCard], whose face sinks onto its lip.
  const Pressable.builder({
    super.key,
    required PressableBuilder this.builder,
    this.onTap,
    this.semanticLabel,
  })  : child = null,
        pressScale = 1,
        hoverColor = null,
        borderRadius = null;

  final Widget? child;
  final PressableBuilder? builder;
  final VoidCallback? onTap;
  final double pressScale;
  final Color? hoverColor;
  final BorderRadius? borderRadius;

  /// What a screen reader calls the control when [child] has no words of its
  /// own — an icon, a glyph, a lone "×". When given it replaces whatever
  /// [child] would have announced, so the two are never read out together.
  final String? semanticLabel;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          onTapDown: enabled ? (_) => setState(() => _down = true) : null,
          onTapUp: enabled ? (_) => setState(() => _down = false) : null,
          onTapCancel: enabled ? () => setState(() => _down = false) : null,
          child: _content(context),
        ),
      ),
    );
  }

  Widget _content(BuildContext context) {
    final builder = widget.builder;
    // A button that was disabled under the finger never hears the finger lift.
    final pressed = _down && widget.onTap != null;
    if (builder != null) {
      return ExcludeSemantics(
        excluding: widget.semanticLabel != null,
        child: builder(context, pressed, _hover && widget.onTap != null),
      );
    }

    // With animations turned off the control still answers the finger, it just
    // does not travel there.
    final still = reducedMotion(context);
    return AnimatedScale(
      scale: pressed ? widget.pressScale : 1.0,
      duration: still ? Duration.zero : const Duration(milliseconds: 90),
      child: AnimatedContainer(
        duration: still ? Duration.zero : const Duration(milliseconds: 120),
        decoration: BoxDecoration(
          color: _hover ? widget.hoverColor : Colors.transparent,
          borderRadius: widget.borderRadius,
        ),
        child: ExcludeSemantics(excluding: widget.semanticLabel != null, child: widget.child!),
      ),
    );
  }
}

/// Whether the phone asks for animations to be left out.
bool reducedMotion(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// A solid face resting on a darker lip of the same shape. While [pressed] the
/// face slides down until the lip is covered.
///
/// The lip is part of the layout rather than a shadow, so the whole control is
/// `face + depth` tall whichever state it is in and never reaches over what is
/// laid out beneath it.
class ChunkyFace extends StatelessWidget {
  const ChunkyFace({
    super.key,
    required this.face,
    required this.lip,
    required this.child,
    this.border,
    this.pressed = false,
    this.radius = 16,
    this.depth = 4,
  });

  final Color face;

  /// Null for a disabled control: the face then fills the lip's space too and
  /// lies flat.
  final Color? lip;

  /// A 2px line around the face, for the ones the same colour as what is behind
  /// them.
  final Color? border;
  final bool pressed;
  final double radius;
  final double depth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final corners = BorderRadius.circular(radius);
    final surface = DecoratedBox(
      decoration: BoxDecoration(
        color: face,
        borderRadius: corners,
        border: border == null ? null : Border.all(color: border!, width: 2),
      ),
      child: child,
    );
    final lip = this.lip;
    if (lip == null) return surface;

    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          top: depth,
          child: DecoratedBox(
            decoration: BoxDecoration(color: lip, borderRadius: corners),
          ),
        ),
        AnimatedPadding(
          duration: reducedMotion(context) ? Duration.zero : const Duration(milliseconds: 70),
          curve: Curves.easeOut,
          padding: pressed ? EdgeInsets.only(top: depth) : EdgeInsets.only(bottom: depth),
          child: surface,
        ),
      ],
    );
  }
}

enum _ButtonLook { solid, quiet, white }

/// The app's button.
///
/// [WBButton] is the loud one: a solid [tone] with its own ink on it.
/// [WBButton.quiet] is the one next to it, a bordered surface whose label may
/// still take a [tone]. [WBButton.white] is for standing on a card that is
/// itself painted in [tone]. [height] is the whole control, lip included.
class WBButton extends StatelessWidget {
  const WBButton({
    super.key,
    this.label,
    this.child,
    required this.onTap,
    required WBTone this.tone,
    this.icon,
    this.height = 56,
    this.width = double.infinity,
    this.fontSize = 16.5,
    this.radius = 16,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
    this.loading = false,
    this.semanticLabel,
  })  : _look = _ButtonLook.solid,
        assert(label != null || child != null);

  const WBButton.quiet({
    super.key,
    this.label,
    this.child,
    required this.onTap,
    this.tone,
    this.icon,
    this.height = 56,
    this.width = double.infinity,
    this.fontSize = 16.5,
    this.radius = 16,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
    this.loading = false,
    this.semanticLabel,
  })  : _look = _ButtonLook.quiet,
        assert(label != null || child != null);

  const WBButton.white({
    super.key,
    this.label,
    this.child,
    required this.onTap,
    required WBTone this.tone,
    this.icon,
    this.height = 56,
    this.width = double.infinity,
    this.fontSize = 16.5,
    this.radius = 16,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
    this.loading = false,
    this.semanticLabel,
  })  : _look = _ButtonLook.white,
        assert(label != null || child != null);

  final String? label;

  /// Drawn instead of [label], for the buttons that are an icon or hold more
  /// than a word. An icon inside it needs no colour of its own.
  final Widget? child;

  /// Null draws the button disabled.
  final VoidCallback? onTap;

  /// The hue of the face, or of the label alone on a quiet button. Null only on
  /// a quiet one, whose label is then plain text.
  final WBTone? tone;
  final IconData? icon;
  final double height;

  /// Null shrinks the button to its label.
  final double? width;
  final double fontSize;
  final double radius;
  final EdgeInsets padding;

  /// The request behind the button is on its way: it keeps its colour, shows a
  /// spinner and does not answer a second tap.
  final bool loading;
  final String? semanticLabel;
  final _ButtonLook _look;

  static const depth = 4.0;

  @override
  Widget build(BuildContext context) {
    final tone = this.tone;
    // Face, label, lip and border.
    final (face, foreground, lip, border) = onTap == null && !loading
        ? (WBColors.bgPressed, WBColors.textA(.5), null, null)
        : switch (_look) {
            _ButtonLook.solid => (tone!.fill, tone.ink, tone.lip, null),
            _ButtonLook.white => (Colors.white, tone!.onWhite, tone.onWhite, null),
            _ButtonLook.quiet => (
                WBColors.bgSurface,
                tone?.text ?? WBColors.text,
                WBColors.border,
                WBColors.border,
              ),
          };

    return SizedBox(
      width: width,
      height: height,
      child: Pressable.builder(
        onTap: loading ? null : onTap,
        semanticLabel: semanticLabel,
        builder: (context, pressed, hovered) => ChunkyFace(
          face: hovered ? Color.alphaBlend(WBColors.whiteA(.08), face) : face,
          lip: lip,
          border: border,
          pressed: pressed,
          radius: radius,
          depth: depth,
          child: Padding(
            padding: padding,
            child: Center(
              widthFactor: width == null ? 1 : null,
              child: IconTheme.merge(
                data: IconThemeData(color: foreground, size: fontSize + 4),
                child: _content(foreground),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(Color foreground) {
    final child = this.child;
    final leading = loading
        ? SpinnerRing(
            size: fontSize + 2,
            strokeWidth: 2.5,
            trackColor: foreground.withValues(alpha: .25),
            activeColor: foreground,
          )
        : (icon == null ? null : Icon(icon));
    if (child != null) return loading ? leading! : child;

    // Shrinks rather than truncates: a call to action that ends in "…" says
    // nothing.
    final text = Flexible(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label!,
          maxLines: 1,
          style: WBText.grotesk(size: fontSize, weight: FontWeight.w700, color: foreground),
        ),
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (leading != null) ...[leading, const SizedBox(width: 9)],
        text,
      ],
    );
  }
}
