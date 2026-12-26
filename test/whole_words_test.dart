import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:word_battle/widgets/whole_words.dart';

/// [text] in a box of [width], with the test font: every letter a square of 10.
Widget _box(String text, {required double width, double textScale = 1, bool measured = false}) {
  final words = WholeWords(child: Text(text, style: const TextStyle(fontSize: 10, height: 1)));
  return MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox(
          width: width,
          child: measured ? IntrinsicHeight(child: words) : Column(mainAxisSize: MainAxisSize.min, children: [words]),
        ),
      ),
    ),
  );
}

void main() {
  /// As it is on the screen: what it is scaled by counts.
  Size drawn(WidgetTester tester) => tester.getRect(find.byType(Text)).size;

  testWidgets('a text with room for its longest word is left alone', (tester) async {
    await tester.pumpWidget(_box('uch soz bor', width: 70));
    expect(drawn(tester), const Size(70, 20));
    expect(tester.getSize(find.byType(WholeWords)), const Size(70, 20));
  });

  testWidgets('a word too wide for it makes the whole text smaller, by just enough', (tester) async {
    // Ten letters where there is room for five: half the size, in two lines.
    await tester.pumpWidget(_box('uch qidirilmoq', width: 50));
    expect(drawn(tester), const Size(50, 10));
    expect(tester.getSize(find.byType(WholeWords)), const Size(50, 10));
  });

  testWidgets('it follows the size the player sets their text to', (tester) async {
    await tester.pumpWidget(_box('qidirilmoq', width: 150));
    expect(drawn(tester), const Size(100, 10));
    await tester.pumpWidget(_box('qidirilmoq', width: 150, textScale: 1.5));
    expect(drawn(tester), const Size(150, 15));
    await tester.pumpWidget(_box('qidirilmoq', width: 150, textScale: 2));
    expect(drawn(tester), const Size(150, 15));
  });

  testWidgets('it can be measured before it is laid out', (tester) async {
    await tester.pumpWidget(_box('uch qidirilmoq', width: 50, measured: true));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(WholeWords)), const Size(50, 10));
  });
}
