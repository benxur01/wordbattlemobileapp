import 'package:flutter/gestures.dart' show kPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:word_battle/theme.dart';
import 'package:word_battle/widgets/primary_button.dart';
import 'package:word_battle/widgets/spinner_ring.dart';

void main() {
  Future<void> pumpButton(WidgetTester tester, Widget button, {bool still = false}) => tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: still),
            child: Scaffold(body: Center(child: SizedBox(width: 300, child: button))),
          ),
        ),
      );

  ChunkyFace face(WidgetTester tester) => tester.widget<ChunkyFace>(find.byType(ChunkyFace));
  // The face alone, without the lip it rests on.
  Rect faceRect(WidgetTester tester) => tester.getRect(
        find.descendant(of: find.byType(AnimatedPadding), matching: find.byType(DecoratedBox)).first,
      );

  group('WBButton', () {
    testWidgets('answers a tap and is announced as a button', (tester) async {
      final semantics = tester.ensureSemantics();
      var taps = 0;
      await pumpButton(tester, WBButton(label: 'Boshlash', tone: WBTone.green, onTap: () => taps++));

      expect(
        tester.getSemantics(find.text('Boshlash')),
        matchesSemantics(
          label: 'Boshlash',
          isButton: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      expect(face(tester).face, WBTone.green.fill);
      expect(face(tester).lip, WBTone.green.lip);

      await tester.tap(find.byType(WBButton));
      await tester.pump(const Duration(milliseconds: 100));
      expect(taps, 1);
      semantics.dispose();
    });

    testWidgets('lies flat and stays silent while disabled', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpButton(tester, WBButton(label: 'Boshlash', tone: WBTone.green, onTap: null));

      expect(
        tester.getSemantics(find.text('Boshlash')),
        matchesSemantics(label: 'Boshlash', isButton: true, hasEnabledState: true),
      );
      expect(face(tester).face, WBColors.bgPressed);
      expect(face(tester).lip, isNull);

      await tester.tap(find.byType(WBButton));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });

    testWidgets('keeps its colour while loading but does not answer', (tester) async {
      final semantics = tester.ensureSemantics();
      var taps = 0;
      await pumpButton(
        tester,
        WBButton(label: 'Yuborilmoqda…', tone: WBTone.green, loading: true, onTap: () => taps++),
      );

      expect(find.byType(SpinnerRing), findsOneWidget);
      expect(face(tester).face, WBTone.green.fill);
      expect(
        tester.getSemantics(find.text('Yuborilmoqda…')),
        matchesSemantics(label: 'Yuborilmoqda…', isButton: true, hasEnabledState: true),
      );

      await tester.tap(find.byType(WBButton));
      await tester.pump(const Duration(milliseconds: 100));
      expect(taps, 0);
      semantics.dispose();
    });

    testWidgets('announces a semantic label instead of its icon', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpButton(
        tester,
        WBButton.quiet(
          onTap: () {},
          semanticLabel: 'Yuborish',
          child: const Text('↑'),
        ),
      );

      expect(find.bySemanticsLabel('Yuborish'), findsOneWidget);
      expect(find.bySemanticsLabel('↑'), findsNothing);
      semantics.dispose();
    });

    testWidgets('sinks onto its lip while held, without changing size', (tester) async {
      await pumpButton(tester, WBButton(label: 'Boshlash', tone: WBTone.green, onTap: () {}));
      final rest = faceRect(tester);
      final whole = tester.getRect(find.byType(WBButton));
      expect(rest.top, whole.top);
      expect(rest.bottom, whole.bottom - WBButton.depth);

      final finger = await tester.startGesture(whole.center);
      await tester.pumpAndSettle();
      expect(faceRect(tester), rest.translate(0, WBButton.depth));
      expect(tester.getRect(find.byType(WBButton)), whole);

      await finger.up();
      await tester.pumpAndSettle();
      expect(faceRect(tester), rest);
    });

    testWidgets('jumps instead of sliding when animations are turned off', (tester) async {
      await pumpButton(tester, WBButton(label: 'Boshlash', tone: WBTone.green, onTap: () {}), still: true);
      final rest = faceRect(tester);

      final finger = await tester.startGesture(tester.getCenter(find.byType(WBButton)));
      // Past the moment a press is told from the start of a scroll, then a
      // single frame: nothing may still be on its way.
      await tester.pump(kPressTimeout);
      await tester.pump();
      expect(faceRect(tester), rest.translate(0, WBButton.depth));
      expect(tester.hasRunningAnimations, isFalse);

      await finger.up();
      await tester.pump();
    });

    testWidgets('shrinks a label that is too long rather than cutting it', (tester) async {
      await pumpButton(
        tester,
        WBButton(label: "Do'stingizni ushbu turnirga hoziroq taklif qilish", tone: WBTone.blue, onTap: () {}),
      );

      expect(tester.takeException(), isNull);
      final label = tester.getRect(find.byType(FittedBox));
      expect(label.width, lessThanOrEqualTo(300 - 32));
    });
  });
}
