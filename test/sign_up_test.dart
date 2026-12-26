import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:word_battle/screens/onboarding1_screen.dart';
import 'package:word_battle/theme.dart';
import 'package:word_battle/widgets/wb_controls.dart';

import 'layout_harness.dart' show canvas;

/// Choosing a password for a new account. The reset form knew the server's
/// rules and this one did not: it sent anything, and the refusal came back in
/// the banner, a round trip later and nowhere near the field.

const _tooShort = "Parol kamida 6 ta belgidan iborat bo'lishi kerak";
const _tooSimple = "Parolda kamida bitta harf va bitta raqam bo'lishi kerak";

const _toSignUp = "Akkountingiz yo'qmi? Ro'yxatdan o'tish";
const _toSignIn = 'Akkountingiz bormi? Kirish';

typedef _Sent = ({List<String> signUps, List<String> signIns});

/// The sign-up form with everything but the password filled in, and the
/// passwords it has asked the server to take.
Future<_Sent> _signingUp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 2352);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final _Sent sent = (signUps: [], signIns: []);
  await tester.pumpWidget(canvas(Onboarding1Screen(
    onGoogle: () {},
    onRegister: (_, _, password) => sent.signUps.add(password),
    onLogin: (_, password) => sent.signIns.add(password),
  )));
  await _tap(tester, _toSignUp);
  await tester.enterText(find.byType(EditableText).at(0), 'jasur_07');
  await tester.enterText(find.byType(EditableText).at(1), 'jasur@example.com');
  await tester.ensureVisible(find.byType(WBCheckBox));
  await tester.tap(find.byType(WBCheckBox));
  await tester.pump();
  return sent;
}

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.tap(find.text(label));
  await tester.pump();
  await tester.pump();
}

Future<void> _type(WidgetTester tester, String password) async {
  await tester.enterText(find.byType(EditableText).last, password);
  await tester.pump();
}

/// The frame of the password field is red as well.
Matcher get _marked => isA<WBFieldBox>().having((field) => field.tone, 'tone', same(WBTone.red));

WBFieldBox _passwordField(WidgetTester tester) => tester.widgetList<WBFieldBox>(find.byType(WBFieldBox)).last;

void main() {
  testWidgets('a password the server would refuse is not sent, and the reason is under the field', (tester) async {
    final sent = await _signingUp(tester);
    for (final (password, problem) in [('abc1', _tooShort), ('abcdef', _tooSimple)]) {
      await _type(tester, password);
      await _tap(tester, "Ro'yxatdan o'tish");
      expect(find.text(problem), findsOneWidget);
      expect(_passwordField(tester), _marked);
      final below = tester.getTopLeft(find.text(problem)).dy - tester.getBottomLeft(find.byType(WBFieldBox).last).dy;
      expect(below, inInclusiveRange(0, 12));
    }
    expect(sent.signUps, isEmpty);
  });

  testWidgets('the reason waits for the button, then follows the typing', (tester) async {
    final sent = await _signingUp(tester);
    await _type(tester, 'abc');
    expect(find.text(_tooShort), findsNothing, reason: 'the first letters of any password are too few');

    await _tap(tester, "Ro'yxatdan o'tish");
    expect(find.text(_tooShort), findsOneWidget);
    await _type(tester, 'abcdef');
    expect(find.text(_tooSimple), findsOneWidget);
    await _type(tester, 'abcdef1');
    expect(find.text(_tooSimple), findsNothing);
    expect(_passwordField(tester), isNot(_marked));

    await _tap(tester, "Ro'yxatdan o'tish");
    expect(sent.signUps, ['abcdef1']);
  });

  testWidgets('the Done key asks the same', (tester) async {
    final sent = await _signingUp(tester);
    await _type(tester, 'abcdef');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();

    expect(find.text(_tooSimple), findsOneWidget);
    expect(sent.signUps, isEmpty);
  });

  // An account may be older than the rules, and its password is what it is.
  testWidgets('signing in asks for no such thing, and does not inherit the reason', (tester) async {
    final sent = await _signingUp(tester);
    await _type(tester, 'abc');
    await _tap(tester, "Ro'yxatdan o'tish");
    await _tap(tester, _toSignIn);
    expect(find.text(_tooShort), findsNothing);
    expect(_passwordField(tester), isNot(_marked));

    await _tap(tester, 'Kirish');
    expect(sent.signIns, ['abc']);

    await _tap(tester, _toSignUp);
    expect(find.text(_tooShort), findsNothing);
  });
}
