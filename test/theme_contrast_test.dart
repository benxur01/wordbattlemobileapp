import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:word_battle/theme.dart';

/// WCAG's contrast ratio between [fg] and the opaque [bg] it is drawn on. A
/// translucent [fg] is judged by the colour it ends up as there.
double contrast(Color fg, Color bg) {
  final a = Color.alphaBlend(fg, bg).computeLuminance() + .05;
  final b = bg.computeLuminance() + .05;
  return a > b ? a / b : b / a;
}

/// WCAG's floor for text of ordinary size. Large and bold text may go down to
/// 3:1, but the same tokens are used at every size, so they are all held to
/// this.
const _readable = 4.5;

Map<String, WBTone> get _tones => {
      'green': WBTone.green,
      'blue': WBTone.blue,
      'purple': WBTone.purple,
      'orange': WBTone.orange,
      'yellow': WBTone.yellow,
      'red': WBTone.red,
      'rose': WBTone.rose,
      'teal': WBTone.teal,
      'indigo': WBTone.indigo,
      'silver': WBTone.silver,
      'bronze': WBTone.bronze,
    };

Map<String, Color> get _surfaces => {
      'bg': WBColors.bg,
      'bgPanel': WBColors.bgPanel,
      'bgSurface': WBColors.bgSurface,
      'bgElevated': WBColors.bgElevated,
    };

void main() {
  void expectReadable(Color fg, Color bg, String what) {
    final ratio = contrast(fg, bg);
    expect(ratio, greaterThanOrEqualTo(_readable), reason: '$what is ${ratio.toStringAsFixed(2)}:1');
  }

  for (final palette in Brightness.values) {
    group('${palette.name} palette', () {
      setUp(() => WBTheme.followPlatform(palette));
      tearDown(() => WBTheme.followPlatform(Brightness.dark));

      for (final name in _tones.keys) {
        test('$name is readable in every role it has', () {
          final tone = _tones[name]!;
          expectReadable(tone.ink, tone.fill, 'ink on fill');
          expectReadable(tone.onWhite, Colors.white, 'onWhite on a white button');
          expectReadable(tone.text, tone.tint, 'text on its own tint');
          for (final surface in _surfaces.entries) {
            expectReadable(tone.text, surface.value, 'text on ${surface.key}');
          }
        });
      }

      test('the online count is readable on the darker green it stands on', () {
        expectReadable(WBTone.green.ink, WBTone.green.lip, 'green ink on its lip');
      });

      test('plain and muted text is readable on every surface and tint', () {
        final behind = {
          ..._surfaces,
          'bgPressed': WBColors.bgPressed,
          'bgDeep': WBColors.bgDeep,
          for (final tone in _tones.entries) '${tone.key} tint': tone.value.tint,
        };
        // However faint a label asks to be, WBText holds it to a floor, so the
        // floor is the worst any of them can look.
        final faintest = WBText.grotesk(size: 13, color: WBColors.textA(.1)).color!;
        for (final surface in behind.entries) {
          expectReadable(WBColors.text, surface.value, 'text on ${surface.key}');
          expectReadable(faintest, surface.value, 'the faintest text on ${surface.key}');
        }
      });

      test('the plain colour names stay labels for the background', () {
        final labels = {
          'accent': WBColors.accent,
          'amber': WBColors.amber,
          'green': WBColors.green,
          'red': WBColors.red,
          'flameText': WBColors.flameText,
          'purpleText': WBColors.purpleText,
          'indigo': WBColors.indigo,
          'grey': WBColors.grey,
        };
        for (final label in labels.entries) {
          expectReadable(label.value, WBColors.bg, '${label.key} on bg');
        }
      });
    });
  }

  test('a fill, its lip and its ink are the same in both palettes', () {
    addTearDown(() => WBTheme.followPlatform(Brightness.dark));
    List<Color> solids() => [
          for (final tone in _tones.values) ...[tone.fill, tone.lip, tone.ink, tone.onWhite],
        ];
    WBTheme.followPlatform(Brightness.dark);
    final dark = solids();
    WBTheme.followPlatform(Brightness.light);
    expect(solids(), dark);
  });
}
