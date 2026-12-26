import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';

import 'package:word_battle/widgets/svg_path.dart';

import 'src/opaque_png.dart';

/// Draws the app icon in every size every platform wants, out of
/// `tool/icon/icon.svg`. Run with:
///   flutter test --no-pub tool/app_icon.dart
///
/// It lives here rather than in `test/` because it writes files that are
/// committed. `build/screens/icon-check.png` then shows those files the way the
/// phones will.
const _android = 'android/app/src/main/res';
const _ios = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';

/// Android's densities, in pixels to a dp.
const _densities = {'mdpi': 1.0, 'hdpi': 1.5, 'xhdpi': 2.0, 'xxhdpi': 3.0, 'xxxhdpi': 4.0};

const _dark = Color(0xFF131F24);

/// The artwork under a round mask: its outer corners would touch the edge.
const _underMask = .92;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final icon = _Icon.parse(File('tool/icon/icon.svg').readAsStringSync());

  testWidgets('android', (tester) async {
    await tester.runAsync(() async {
      for (final MapEntry(key: density, value: scale) in _densities.entries) {
        final folder = '$_android/mipmap-$density';
        // What Android 7 shows as it is: nothing masks it there.
        await _write('$folder/ic_launcher.png', 48 * scale, (canvas, size) {
          final plate = Rect.fromCircle(center: size.center(Offset.zero), radius: size.width * 21 / 48);
          canvas.clipRRect(RRect.fromRectAndRadius(plate, Radius.circular(size.width * 9.5 / 48)));
          icon.background(canvas, size);
          icon.artwork(canvas, plate);
        });
        await _write('$folder/ic_launcher_round.png', 48 * scale, (canvas, size) {
          final plate = Rect.fromCircle(center: size.center(Offset.zero), radius: size.width * 22 / 48);
          canvas.clipPath(Path()..addOval(plate));
          icon.background(canvas, size);
          icon.artwork(canvas, plate, scale: _underMask);
        });
        // The layers of an adaptive icon are 108dp across, of which a mask
        // shows 72 and is sure to show the circle of 66 in the middle.
        for (final (name, single) in [('foreground', false), ('monochrome', true)]) {
          await _write('$folder/ic_launcher_$name.png', 108 * scale, (canvas, size) {
            icon.artwork(canvas, _shown(size), scale: _underMask, monochrome: single);
          }, within: 33 / 108);
        }
      }
    });
  });

  testWidgets('ios', (tester) async {
    await tester.runAsync(() async {
      final contents = jsonDecode(File('$_ios/Contents.json').readAsStringSync()) as Map<String, dynamic>;
      for (final image in (contents['images'] as List).cast<Map<String, dynamic>>()) {
        final points = double.parse((image['size'] as String).split('x').first);
        final scale = double.parse((image['scale'] as String).replaceAll('x', ''));
        await _write('$_ios/${image['filename']}', points * scale, icon.square, opaque: true);
      }
    });
  });

  testWidgets('web', (tester) async {
    await tester.runAsync(() async {
      for (final size in [192.0, 512.0]) {
        await _write('web/icons/Icon-${size.round()}.png', size, icon.square, opaque: true);
        // A maskable icon is only sure of the circle four fifths across.
        await _write('web/icons/Icon-maskable-${size.round()}.png', size, (canvas, size) {
          icon.background(canvas, size);
          icon.artwork(canvas, Offset.zero & size, scale: .8);
        }, opaque: true);
      }
      await _write('web/favicon.png', 48, (canvas, size) {
        canvas.clipRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(11)));
        icon.square(canvas, size);
      });
    });
  });

  testWidgets('google play', (tester) async {
    await tester.runAsync(() => _write('docs/play/icon-512.png', 512, icon.square));
  });

  testWidgets('check sheet', (tester) async {
    await tester.runAsync(_checkSheet);
  });
}

/// The 72dp of an adaptive icon's 108 that a mask leaves.
Rect _shown(Size size) => Rect.fromCircle(center: size.center(Offset.zero), radius: size.width * 36 / 108);

/// Draws a square picture [across] pixels wide into [path].
///
/// [within] is how far from the middle, as a part of the width, anything may be
/// drawn at all.
Future<void> _write(
  String path,
  double across,
  void Function(Canvas canvas, Size size) paint, {
  bool opaque = false,
  double? within,
}) async {
  final side = across.round();
  expect(side, across, reason: '$path is not a whole number of pixels');
  final recorder = ui.PictureRecorder();
  paint(Canvas(recorder), Size.square(across));
  final image = await recorder.endRecording().toImage(side, side);
  final pixels = (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.buffer.asUint8List();
  if (within != null) {
    for (var i = 3; i < pixels.length; i += 4) {
      if (pixels[i] < 8) continue;
      final x = i ~/ 4 % side + .5 - side / 2, y = i ~/ 4 ~/ side + .5 - side / 2;
      // Half a pixel's diagonal over, for a pixel the edge runs through.
      expect(math.sqrt(x * x + y * y), lessThan(within * side + .71), reason: '$path leaves the safe circle');
    }
  }
  final png = opaque
      ? opaquePng(pixels, side, side)
      : (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(png);
  image.dispose();
}

// ---- the drawing ----

/// One shape of the SVG. [kind] is its class: `edge` for the darker side of a
/// tile, `cut` for what is left out when there is only one colour.
typedef _Shape = ({Path path, Matrix4 transform, Color? fill, Color? stroke, double strokeWidth, String? kind});

class _Icon {
  _Icon._(this._shapes, this._background);

  static const _side = 512.0;

  final List<_Shape> _shapes;
  final Color _background;

  factory _Icon.parse(String svg) {
    final shapes = <_Shape>[];
    Color? background;
    final transforms = [Matrix4.identity()];
    final source = svg.replaceAll(RegExp('<!--.*?-->', dotAll: true), '');
    for (final tag in RegExp(r'<(/?)([a-z]+)\b([^>]*)>').allMatches(source)) {
      final name = tag[2]!;
      if (tag[1]!.isNotEmpty) {
        if (name == 'g') transforms.removeLast();
        continue;
      }
      if (name == 'svg') continue;
      final attributes = {
        for (final a in RegExp(r'([a-z-]+)="([^"]*)"').allMatches(tag[3]!)) a[1]!: a[2]!,
      };
      if (name == 'g') {
        transforms.add(transforms.last.multiplied(_transform(attributes['transform']!)));
        continue;
      }
      if (attributes['id'] == 'background') {
        background = _color(attributes['fill']);
        continue;
      }
      double number(String key) => double.parse(attributes[key]!);
      shapes.add((
        path: switch (name) {
          'rect' => Path()
            ..addRRect(RRect.fromRectAndRadius(
              Rect.fromLTWH(number('x'), number('y'), number('width'), number('height')),
              Radius.circular(number('rx')),
            )),
          'path' => parseSvgPath(attributes['d']!),
          'polygon' => Path()..addPolygon(_points(attributes['points']!), true),
          _ => throw FormatException('<$name> is not read here'),
        },
        transform: transforms.last,
        fill: _color(attributes['fill']),
        stroke: _color(attributes['stroke']),
        strokeWidth: double.parse(attributes['stroke-width'] ?? '0'),
        kind: attributes['class'],
      ));
    }
    return _Icon._(shapes, background!);
  }

  static Matrix4 _transform(String value) {
    final numbers = RegExp(r'-?[\d.]+').allMatches(value).map((m) => double.parse(m[0]!)).toList();
    if (value.startsWith('translate')) return Matrix4.translationValues(numbers[0], numbers[1], 0);
    if (!value.startsWith('rotate')) throw FormatException('$value is not read here');
    return Matrix4.translationValues(numbers[1], numbers[2], 0)
      ..multiply(Matrix4.rotationZ(numbers[0] * math.pi / 180))
      ..multiply(Matrix4.translationValues(-numbers[1], -numbers[2], 0));
  }

  static Color? _color(String? value) =>
      value == null || value == 'none' ? null : Color(0xFF000000 | int.parse(value.substring(1), radix: 16));

  static List<Offset> _points(String value) => [
        for (final pair in value.split(' '))
          Offset(double.parse(pair.split(',').first), double.parse(pair.split(',').last)),
      ];

  void background(Canvas canvas, Size size) => canvas.drawRect(Offset.zero & size, Paint()..color = _background);

  /// The whole icon, to the edges.
  void square(Canvas canvas, Size size) {
    background(canvas, size);
    artwork(canvas, Offset.zero & size);
  }

  /// The tiles and the bolt without what is behind them, with the square they
  /// were drawn on laid over [target] and [scale]d around its middle.
  ///
  /// [monochrome] is for the phone to paint in a colour of its own: it takes
  /// nothing from the layer but how solid it is, so the letters and the line
  /// around the bolt are holes there.
  void artwork(Canvas canvas, Rect target, {double scale = 1, bool monochrome = false}) {
    canvas
      ..saveLayer(null, Paint())
      ..translate(target.center.dx, target.center.dy)
      ..scale(target.width / _side * scale)
      ..translate(-_side / 2, -_side / 2);
    for (final shape in _shapes) {
      Paint paint(Color color) => Paint()
        ..isAntiAlias = true
        ..color = !monochrome
            ? color
            : Color.from(alpha: shape.kind == 'edge' ? .55 : 1, red: 1, green: 1, blue: 1)
        ..blendMode = !monochrome
            ? BlendMode.srcOver
            : shape.kind == 'cut'
                ? BlendMode.clear
                : BlendMode.src;
      canvas
        ..save()
        ..transform(shape.transform.storage);
      if (shape.fill case final fill?) canvas.drawPath(shape.path, paint(fill));
      if (shape.stroke case final stroke?) {
        canvas.drawPath(
          shape.path,
          paint(stroke)
            ..style = PaintingStyle.stroke
            ..strokeWidth = shape.strokeWidth
            ..strokeJoin = StrokeJoin.round
            ..strokeCap = StrokeCap.round,
        );
      }
      canvas.restore();
    }
    canvas.restore();
  }
}

// ---- the check sheet ----

/// The files as written, not the drawing again: masked by what a launcher
/// masks them with, tinted as a themed icon is, and at the size they are seen.
Future<void> _checkSheet() async {
  final font = FontLoader('SpaceGrotesk')
    ..addFont(File('assets/fonts/SpaceGrotesk-VariableFont_wght.ttf')
        .readAsBytes()
        .then((b) => ByteData.view(Uint8List.fromList(b).buffer)));
  await font.load();

  Future<ui.Image> read(String path) async {
    final codec = await ui.instantiateImageCodec(File(path).readAsBytesSync());
    return (await codec.getNextFrame()).image;
  }

  const width = 1180.0, height = 1010.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..drawRect(const Rect.fromLTWH(0, 0, width, height), Paint()..color = const Color(0xFFE4E7EA));

  void label(String text, double x, double y) {
    TextPainter(
      text: TextSpan(text: text, style: const TextStyle(fontFamily: 'SpaceGrotesk', fontSize: 15, color: _dark)),
      textDirection: TextDirection.ltr,
    )
      ..layout()
      ..paint(canvas, Offset(x, y));
  }

  void image(ui.Image image, Rect to, {Color? tint}) => canvas.drawImageRect(
        image,
        Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
        to,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..colorFilter = tint == null ? null : ColorFilter.mode(tint, BlendMode.srcIn),
      );

  Path circle(Rect r) => Path()..addOval(r);
  Path rounded(Rect r) => Path()..addRRect(RRect.fromRectAndRadius(r, Radius.circular(r.width * .22)));
  Path squircle(Rect r) {
    final path = Path();
    for (var i = 0; i < 180; i++) {
      final a = i * math.pi / 90;
      double part(double v) => v.sign * math.pow(v.abs(), 2 / 5) * r.width / 2;
      final point = r.center + Offset(part(math.cos(a)), part(math.sin(a)));
      i == 0 ? path.moveTo(point.dx, point.dy) : path.lineTo(point.dx, point.dy);
    }
    return path..close();
  }

  void adaptive(ui.Image layer, Rect at, Path Function(Rect) mask, {Color behind = _dark, Color? tint}) {
    canvas
      ..save()
      ..clipPath(mask(at))
      ..drawRect(at, Paint()..color = behind);
    image(layer, Rect.fromCircle(center: at.center, radius: at.width * 54 / 72), tint: tint);
    canvas.restore();
  }

  final foreground = await read('$_android/mipmap-xxxhdpi/ic_launcher_foreground.png');
  final single = await read('$_android/mipmap-xxxhdpi/ic_launcher_monochrome.png');
  for (final (i, (name, mask)) in [('circle', circle), ('squircle', squircle), ('rounded square', rounded)].indexed) {
    final x = 30.0 + i * 290;
    label(name, x, 14);
    adaptive(foreground, Rect.fromLTWH(x, 40, 260, 260), mask);
  }
  label('safe circle, 66 of 108dp', 900, 14);
  final whole = const Rect.fromLTWH(900, 40, 260, 260);
  canvas.drawRect(whole, Paint()..color = _dark);
  image(foreground, whole);
  canvas.drawCircle(
    whole.center,
    260 * 33 / 108,
    Paint()
      ..style = PaintingStyle.stroke
      ..color = const Color(0xFFFFFFFF),
  );

  for (final (i, (name, behind, tint)) in const [
    ('monochrome, light', Color(0xFFD6E3FF), Color(0xFF1F4A8A)),
    ('monochrome, dark', Color(0xFF253247), Color(0xFFC3D7FF)),
  ].indexed) {
    final x = 30.0 + i * 290;
    label(name, x, 320);
    adaptive(single, Rect.fromLTWH(x, 346, 260, 260), circle, behind: behind, tint: tint);
  }
  label('web maskable', 610, 320);
  final maskable = const Rect.fromLTWH(610, 346, 260, 260);
  canvas
    ..save()
    ..clipPath(circle(maskable));
  image(await read('web/icons/Icon-maskable-512.png'), maskable);
  canvas.restore();
  label('Google Play, iOS', 900, 320);
  final store = const Rect.fromLTWH(900, 346, 260, 260);
  canvas
    ..save()
    ..clipPath(rounded(store));
  image(await read('docs/play/icon-512.png'), store);
  canvas.restore();

  // Pixel for pixel from here on.
  for (final (row, density) in ['mdpi', 'xxhdpi'].indexed) {
    final side = 48 * _densities[density]!;
    final y = 656.0 + row * 100;
    label('48dp, $density: adaptive ×3, monochrome ×2, Android 7 square and round', 30, y - 26);
    final front = await read('$_android/mipmap-$density/ic_launcher_foreground.png');
    final one = await read('$_android/mipmap-$density/ic_launcher_monochrome.png');
    var x = 30.0;
    Rect next() {
      final at = Rect.fromLTWH(x, y, side, side);
      x += side + 16;
      return at;
    }

    for (final mask in [circle, squircle, rounded]) {
      adaptive(front, next(), mask);
    }
    adaptive(one, next(), circle, behind: const Color(0xFFD6E3FF), tint: const Color(0xFF1F4A8A));
    adaptive(one, next(), circle, behind: const Color(0xFF253247), tint: const Color(0xFFC3D7FF));
    for (final name in ['ic_launcher', 'ic_launcher_round']) {
      image(await read('$_android/mipmap-$density/$name.png'), next());
    }
  }
  label('iOS 20, 29, 40, 60pt @1x–@2x, favicon 48, 32, 16', 30, 922);
  var x = 30.0;
  for (final (path, side) in [
    ('$_ios/Icon-App-20x20@1x.png', 20.0),
    ('$_ios/Icon-App-29x29@1x.png', 29.0),
    ('$_ios/Icon-App-40x40@1x.png', 40.0),
    ('$_ios/Icon-App-29x29@2x.png', 58.0),
    ('web/favicon.png', 48.0),
    ('web/favicon.png', 32.0),
    ('web/favicon.png', 16.0),
  ]) {
    image(await read(path), Rect.fromLTWH(x, 944, side, side));
    x += side + 16;
  }

  final sheet = await recorder.endRecording().toImage(width.round(), height.round());
  final png = await sheet.toByteData(format: ui.ImageByteFormat.png);
  File('build/screens/icon-check.png')
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(png!.buffer.asUint8List());
}
