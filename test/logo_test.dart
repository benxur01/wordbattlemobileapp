import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';

import 'package:word_battle/screens/loading_screen.dart';
import 'package:word_battle/screens/onboarding1_screen.dart';
import 'package:word_battle/theme.dart';
import 'package:word_battle/widgets/wb_mark.dart';

import 'layout_harness.dart';

/// The logo is the app's icon: the one the phone shows, and not the one it used
/// to be. Every screen it is on is also rendered into `build/screens`, as
/// `logo-*.png`, to be looked at.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    Future<ByteData> read(String path) => File(path).readAsBytes().then(ByteData.sublistView);

    await (FontLoader('SpaceGrotesk')..addFont(read('assets/fonts/SpaceGrotesk-VariableFont_wght.ttf'))).load();
    final sdk = Platform.environment['FLUTTER_ROOT'] ?? '';
    final icons = '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
    if (File(icons).existsSync()) await (FontLoader('MaterialIcons')..addFont(read(icons))).load();
    Directory('build/screens').createSync(recursive: true);
  });
  tearDown(() => WBTheme.followPlatform(Brightness.dark));

  testWidgets('the mark is the one on the icon', (tester) async {
    tester.view
      ..physicalSize = const Size(512, 512)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: ColoredBox(
        color: const Color(0xFF131F24),
        child: Stack(
          textDirection: TextDirection.ltr,
          children: [
            Positioned(
              left: WBMark.bounds.left,
              top: WBMark.bounds.top,
              child: WBMark(width: WBMark.bounds.width),
            ),
          ],
        ),
      ),
    ));

    await tester.runAsync(() async {
      final icon = await _pixels(await _decoded('docs/play/icon-512.png'));
      final drawn = await _pixels(await _shot(key));
      expect(drawn.length, icon.length);
      // Edges may be smoothed a little differently; a letter, a corner or a
      // colour that is not where it was is thousands of pixels.
      var off = 0;
      for (var i = 0; i < icon.length; i += 4) {
        if ([0, 1, 2].any((c) => (icon[i + c] - drawn[i + c]).abs() > 24)) off++;
      }
      expect(off, lessThan(512 * 512 ~/ 1000));
    });
  });

  final screens = <String, Widget Function()>{
    'sign-in': () => Onboarding1Screen(onGoogle: () {}, onRegister: (_, _, _) {}, onLogin: (_, _) {}),
    'loading': () => const LoadingScreen(),
    'waking': () => const LoadingScreen(waking: true),
    'offline': () => LoadingScreen(message: "Serverga ulanib bo'lmadi", onRetry: () {}),
  };
  for (final brightness in Brightness.values) {
    for (final size in const [Size(360, 780), Size(320, 568)]) {
      for (final MapEntry(key: name, value: screen) in screens.entries) {
        final where = '$name-${size.width.toInt()}x${size.height.toInt()}-${brightness.name}';
        testWidgets(where, (tester) async {
          WBTheme.followPlatform(brightness);
          tester.view
            ..physicalSize = size * 3
            ..devicePixelRatio = 3;
          addTearDown(tester.view.reset);
          for (final type in const [1.0, 2.0]) {
            final key = GlobalKey();
            await tester.pumpWidget(RepaintBoundary(key: key, child: canvas(screen(), size: size, textScale: type)));
            await tester.pump(const Duration(milliseconds: 500));

            expect(tester.takeException(), isNull);
            expect(find.byType(WBMark), findsOneWidget);
            await tester.runAsync(() async {
              final png = await (await _shot(key, 2)).toByteData(format: ui.ImageByteFormat.png);
              File('build/screens/logo-$where${type == 1 ? '' : '-large'}.png')
                  .writeAsBytesSync(png!.buffer.asUint8List());
            });
          }
        });
      }
    }
  }
}

Future<ui.Image> _shot(GlobalKey key, [double ratio = 1]) =>
    (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: ratio);

Future<ui.Image> _decoded(String path) async =>
    (await (await ui.instantiateImageCodec(File(path).readAsBytesSync())).getNextFrame()).image;

Future<Uint8List> _pixels(ui.Image image) async => (await image.toByteData())!.buffer.asUint8List();
