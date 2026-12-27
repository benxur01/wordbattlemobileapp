import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:word_battle/screens/onboarding1_screen.dart';
import 'package:word_battle/utils/password_rules.dart';

import 'layout_harness.dart' show canvas;

/// Choosing a new password with a reset code. The form took any text at all and
/// left the server to refuse it; it knows the server's rules itself now.

const _tooShort = "Parol kamida 8 ta belgidan iborat bo'lishi kerak";
const _tooLong = 'Parol hajmi 72 baytdan oshmasin';
const _tooSimple = "Parolda kamida bitta harf va bitta raqam bo'lishi kerak";

/// The form with the code already sent, and what it asks the server for.
Future<List<String>> _codeSent(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 2352);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final sent = <String>[];
  await tester.pumpWidget(canvas(Onboarding1Screen(
    onGoogle: () {},
    onRegister: (_, _, _) {},
    onLogin: (_, _) {},
    onRequestPasswordReset: (_) async => true,
    onCompletePasswordReset: (_, _, password) async {
      sent.add(password);
      return true;
    },
  )));
  await _tap(tester, 'Parolni unutdingizmi?');
  await tester.enterText(find.byType(EditableText), 'jasur@example.com');
  await tester.pump();
  await _tap(tester, 'Tiklash kodini yuborish');
  await tester.enterText(find.byType(EditableText).at(1), '12345678');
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

void main() {
  group('the rules are the server\'s', () {
    for (final (password, problem) in [
      ('', _tooShort),
      ('ab1', _tooShort),
      // Spaces around it do not make it longer.
      ('  abcd12  ', _tooShort),
      ('abcde1', _tooShort),
      ('abcdef1', _tooShort),
      ('abcd c12', null),
      ('abcdefg1', null),
      ('abcdefgh', _tooSimple),
      ('12345678', _tooSimple),
      ('!!!!!!!!', _tooSimple),
      ('пароль12', null),
      ('${'a' * 71}1', null),
      ('${'a' * 72}1', _tooLong),
      // 37 letters and a digit, but 75 bytes.
      ('${'п' * 37}1', _tooLong),
    ]) {
      test('"${password.length > 12 ? '${password.substring(0, 12)}…' : password}" — ${problem ?? 'will do'}', () {
        expect(PasswordRules.problemWith(password), problem);
      });
    }
  });

  testWidgets('a password the server would refuse is not sent, and the reason is shown', (tester) async {
    final sent = await _codeSent(tester);
    for (final (password, problem) in [('abc1', _tooShort), ('abcde12', _tooShort), ('abcdefgh', _tooSimple)]) {
      await _type(tester, password);
      await _tap(tester, 'Parolni yangilash');
      expect(find.text(problem), findsOneWidget);
    }
    expect(sent, isEmpty);
  });

  testWidgets('the reason waits for the button, then follows the typing', (tester) async {
    final sent = await _codeSent(tester);
    await _type(tester, 'abc');
    expect(find.text(_tooShort), findsNothing, reason: 'the first letters of any password are too few');

    await _tap(tester, 'Parolni yangilash');
    expect(find.text(_tooShort), findsOneWidget);
    await _type(tester, 'abcdefgh');
    expect(find.text(_tooSimple), findsOneWidget);
    await _type(tester, 'abcdefg1');
    expect(find.text(_tooSimple), findsNothing);

    await _tap(tester, 'Parolni yangilash');
    expect(sent, ['abcdefg1']);
  });

  testWidgets('the Done key asks the same', (tester) async {
    final sent = await _codeSent(tester);
    await _type(tester, 'abcdefgh');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();

    expect(find.text(_tooSimple), findsOneWidget);
    expect(sent, isEmpty);
  });
}
