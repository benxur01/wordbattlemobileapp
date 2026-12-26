import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';

import 'stress_harness.dart';

/// Without this the test binding measures every string in its placeholder
/// font, where each glyph is a full em square — text comes out ~80% wider than
/// Space Grotesk and every row reports a false overflow.
Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> paths) async {
    final loader = FontLoader(family);
    for (final path in paths) {
      loader.addFont(File(path).readAsBytes().then((b) => ByteData.view(Uint8List.fromList(b).buffer)));
    }
    await loader.load();
  }

  await load('SpaceGrotesk', ['assets/fonts/SpaceGrotesk-VariableFont_wght.ttf']);
  await load('JetBrainsMono', [
    'assets/fonts/JetBrainsMono-Regular.ttf',
    'assets/fonts/JetBrainsMono-Medium.ttf',
    'assets/fonts/JetBrainsMono-SemiBold.ttf',
    'assets/fonts/JetBrainsMono-Bold.ttf',
  ]);
}

/// The phone the game was drawn on and a short one, each as it comes and with
/// the largest type Android offers.
const _phones = [phone, Size(360, 640)];
const _textScales = [1.0, 2.0];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);

  for (final size in _phones) {
    for (final textScale in _textScales) {
      final where = 'on a ${size.width.round()}×${size.height.round()}dp phone'
          '${textScale == 1 ? '' : ' at ${textScale.round()}× type'}';

      Future<void> layOut(WidgetTester tester, String key, {double keyboardInset = 0}) async {
        tester.view.physicalSize = size * 3;
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          canvas(buildScreens()[key]!, size: size, keyboardInset: keyboardInset, textScale: textScale),
        );
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull);
      }

      for (final key in buildScreens().keys) {
        testWidgets('$key lays out $where', (tester) => layOut(tester, key));
      }

      // The screens with a text field, with the keyboard covering 320dp.
      for (final key in [
        'onb1',
        'onb1-dev',
        'onb2-idle',
        'onb2-taken',
        'duel',
        'duel-error',
        'duel-substituted',
        'duel-bot',
        'practice',
        'friends',
        'team-duel',
        'team-duel-error',
        'team-duel-substituted',
      ]) {
        testWidgets('$key lays out $where with the keyboard open',
            (tester) => layOut(tester, key, keyboardInset: keyboard));
      }
    }
  }
}
