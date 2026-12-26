import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A text that breaks between its words and never inside one. Where its longest
/// word is wider than the room there is, the way large type makes it in a
/// heading, the whole text is drawn just small enough for that word.
///
/// A render object of its own rather than a LayoutBuilder: the nickname screen
/// measures its column before laying it out, and a LayoutBuilder cannot be
/// measured.
class WholeWords extends SingleChildRenderObjectWidget {
  const WholeWords({super.key, required Text super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderWholeWords();
}

class _RenderWholeWords extends RenderProxyBox {
  Matrix4 _transform = Matrix4.identity();

  double _scaleFor(double width) {
    // Up to a whole pixel, so that no rounding leaves the word a hair too wide.
    final longest = child!.getMinIntrinsicWidth(double.infinity).ceilToDouble();
    return width > 0 && longest > width ? width / longest : 1;
  }

  @override
  double computeMinIntrinsicHeight(double width) => computeMaxIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) {
    final scale = _scaleFor(width);
    return child!.getMaxIntrinsicHeight(width / scale) * scale;
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final scale = _scaleFor(constraints.maxWidth);
    return constraints.constrain(child!.getDryLayout(constraints / scale) * scale);
  }

  @override
  void performLayout() {
    final scale = _scaleFor(constraints.maxWidth);
    child!.layout(constraints / scale, parentUsesSize: true);
    size = constraints.constrain(child!.size * scale);
    _transform = Matrix4.diagonal3Values(scale, scale, 1);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    layer = context.pushTransform(
      needsCompositing,
      offset,
      _transform,
      super.paint,
      oldLayer: layer as TransformLayer?,
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) => transform.multiply(_transform);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => result.addWithPaintTransform(
        transform: _transform,
        position: position,
        hitTest: (result, position) => super.hitTestChildren(result, position: position),
      );
}
