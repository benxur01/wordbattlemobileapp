import 'package:flutter/widgets.dart';

import 'svg_path.dart';

/// The app's own mark, the one on its icon: a green "W" and a blue "B" with a
/// bolt between them.
///
/// Drawn from the numbers of `tool/icon/icon.svg`, as [GoogleLogo] is from
/// Google's, so it is sharp at any size and adds nothing to the app. It is
/// cropped to what is drawn, without the margin an icon needs.
///
/// The colours are the icon's in either palette, the dark line around the bolt
/// among them. On the dark one that line is the background showing between the
/// tiles, as it is on the icon. On white it has to stay: a white gap would run
/// into the white letters on both sides of it.
class WBMark extends StatelessWidget {
  const WBMark({super.key, required this.width});

  final double width;

  /// The part of the icon's 512×512 that has something in it.
  static const bounds = Rect.fromLTRB(54, 54, 462, 448);

  static double heightFor(double width) => width * bounds.height / bounds.width;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size(width, heightFor(width)), painter: const _MarkPainter());
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter();

  static const _w = 'M103 132 L133.5 228 L164 168.48 L194.5 228 L225 132';
  static const _b = 'M318 250 V360 M318 250 h40 a26 26 0 0 1 0 52 h-40 M358 302 h7 a29 29 0 0 1 0 58 h-47';
  static const _bolt = [
    Offset(268.7, 156),
    Offset(190.3, 276.8),
    Offset(247.5, 276.8),
    Offset(234.8, 368),
    Offset(321.7, 238.7),
    Offset(264.5, 238.7),
    Offset(292, 156),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    const bounds = WBMark.bounds;
    canvas.save();
    canvas.scale(size.width / bounds.width, size.height / bounds.height);
    canvas.translate(-bounds.left, -bounds.top - 10);

    _tile(canvas,
        at: const Offset(62, 72), pivot: const Offset(178, 188), turn: -_turn,
        fill: const Color(0xFF58CC02), lip: const Color(0xFF46A302), letter: _w, stroke: 31);
    _tile(canvas,
        at: const Offset(222, 190), pivot: const Offset(338, 306), turn: _turn,
        fill: const Color(0xFF1CB0F6), lip: const Color(0xFF1488C6), letter: _b, stroke: 33);

    final bolt = Path()..addPolygon(_bolt, true);
    _outlined(canvas, bolt, 50, Paint()..color = const Color(0xFF131F24));
    _outlined(canvas, bolt, 16.96, Paint()..color = const Color(0xFFFFC800));
    canvas.restore();
  }

  /// Nine degrees.
  static const _turn = 9 * 3.141592653589793 / 180;

  static void _tile(
    Canvas canvas, {
    required Offset at,
    required Offset pivot,
    required double turn,
    required Color fill,
    required Color lip,
    required String letter,
    required double stroke,
  }) {
    canvas.save();
    canvas.translate(pivot.dx, pivot.dy);
    canvas.rotate(turn);
    canvas.translate(-pivot.dx, -pivot.dy);
    final face = RRect.fromRectAndRadius(at & const Size.square(232), const Radius.circular(62.64));
    canvas.drawRRect(face.shift(const Offset(0, 28)), Paint()..color = lip);
    canvas.drawRRect(face, Paint()..color = fill);
    canvas.drawPath(
      parseSvgPath(letter),
      Paint()
        ..color = const Color(0xFFFFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();
  }

  /// [shape] and a line around it, half of [stroke] wide and round at the corners.
  static void _outlined(Canvas canvas, Path shape, double stroke, Paint paint) {
    canvas.drawPath(shape, paint);
    canvas.drawPath(
      shape,
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _MarkPainter old) => false;
}
