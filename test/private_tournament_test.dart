import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:word_battle/screens/lobby_screen.dart';
import 'package:word_battle/screens/organize_tournament_manage_screen.dart';
import 'package:word_battle/screens/tournament_bracket_screen.dart';
import 'package:word_battle/widgets/tournament_parts.dart';

import 'app_driver.dart';

/// A shared link is sent on to whoever it is sent on to, and a private
/// tournament is only shown to those invited to it. The server tells the rest
/// what it says of an id that was never given out.
const _link = 'https://wordbattle.uz/t/7';
const _hidden = "Bu turnir sizga ko'rinmaydi";
const _why = "U yopiq bo'lishi yoki endi mavjud bo'lmasligi mumkin. Yopiq turnirni faqat taklif qilinganlar "
    "ko'radi — tashkilotchidan sizni taklif qilishini so'rang.";

http.Response _notFound(http.Request _) =>
    http.Response('{"code":"tournament_not_found","message":"Turnir topilmadi"}', 404,
        headers: {'content-type': 'application/json; charset=utf-8'});

Map<String, Object?> _bracket({String visibility = 'private', String kind = 'friend'}) => {
      'id': 7,
      'name': 'Kuz kubogi',
      'size': 4,
      'status': 'in_progress',
      'visibility': visibility,
      'kind': kind,
    };

void _saidPlainly() {
  expect(find.byType(TournamentBracketScreen), findsOneWidget);
  expect(find.text(_hidden), findsOneWidget);
  expect(find.text(_why), findsOneWidget);
  expect(find.byType(TournamentLoading), findsNothing, reason: 'nothing more is coming');
  expect(find.text('Turnir topilmadi'), findsNothing, reason: 'nothing has gone wrong');
}

void main() {
  testWidgets('a link to one says why there is nothing to see, and leads back', (tester) async {
    final app = AppDriver(tester);
    app.routes['GET /api/tournaments/7'] = _notFound;
    await app.boot();

    await app.openLink(_link);
    await tester.pump();

    _saidPlainly();
    await app.back();
    expect(find.byType(LobbyScreen), findsOneWidget);
    await app.close();
  });

  testWidgets('it does so when the link has started the app, on a small phone with large type', (tester) async {
    final app = AppDriver(tester);
    app.routes['GET /api/tournaments/7'] = _notFound;
    await app.boot(link: _link, size: const Size(320, 568), textScale: 2);
    await tester.pump();

    _saidPlainly();
    expect(tester.takeException(), isNull);
    await app.close();
  });

  testWidgets('once they are invited the same link opens it', (tester) async {
    final app = AppDriver(tester);
    app.routes['GET /api/tournaments/7'] = _notFound;
    await app.boot();
    await app.openLink(_link);
    await tester.pump();
    app.routes['GET /api/tournaments/7'] = (_) => _bracket();

    // Without tapping anything, for whoever has stayed to wait for it.
    await app.receive('tournament.invite', {'tournamentId': 7, 'name': 'Kuz kubogi', 'size': 4, 'status': 'invited'});
    await tester.pump();

    expect(find.text('Kuz kubogi'), findsOneWidget);
    expect(find.text(_hidden), findsNothing);

    await app.back();
    await app.openLink(_link);
    await tester.pump();
    expect(find.text('Kuz kubogi'), findsOneWidget);
    await app.close();
  });

  testWidgets('a bracket they were taken out of is not left on the screen', (tester) async {
    final app = AppDriver(tester);
    app.routes['GET /api/tournaments/7'] = (_) => _bracket();
    await app.boot();
    await app.openLink(_link);
    await tester.pump();
    app.routes['GET /api/tournaments/7'] = _notFound;

    await app.receive('tournament.removed', {'tournamentId': 7, 'name': 'Kuz kubogi', 'message': 'Chiqarildingiz'});
    await tester.pump();

    _saidPlainly();
    expect(find.text('Chiqarildingiz'), findsOneWidget);
    await app.close();
  });

  // It used to say "come and join" to people the link then turned away.
  group('what is shared', () {
    late String shared;

    Future<void> share(WidgetTester tester, AppDriver app) async {
      const channel = MethodChannel('dev.fluttercommunity.plus/share');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        shared = (call.arguments as Map)['text'] as String;
        return 'success';
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
      await tester.tap(find.bySemanticsLabel('Ulashish'));
      await tester.pump();
    }

    testWidgets('of a private bracket says whom it opens for', (tester) async {
      final app = AppDriver(tester);
      app.routes['GET /api/tournaments/7'] = (_) => _bracket();
      await app.boot();
      await app.openLink(_link);
      await tester.pump();

      await share(tester, app);

      expect(shared, startsWith('Kuz kubogi — yopiq turnir, havola faqat taklif qilinganlarga ochiladi: https://'));
      expect(shared, endsWith('/t/7'));
      await app.close();
    });

    testWidgets('of a public or a Global one is an invitation, as before', (tester) async {
      final app = AppDriver(tester);
      await app.boot();
      for (final bracket in [_bracket(visibility: 'public'), _bracket(kind: 'global')]) {
        app.routes['GET /api/tournaments/7'] = (_) => bracket;
        await app.openLink(_link);
        await tester.pump();
        await share(tester, app);
        expect(shared, startsWith("Kuz kubogi turniriga qo'shil! https://"));
      }
      await app.close();
    });

    testWidgets('from the setup screen says so too', (tester) async {
      final app = AppDriver(tester);
      final own = {..._bracket(), 'status': 'open'};
      app.routes.addAll({
        'GET /api/friends': (_) => [
              for (final user in [friend, partner, stranger, {...stranger, 'id': 5, 'nickname': 'bekzod'}])
                {'user': user, 'online': true, 'inBattle': false},
            ],
        'POST /api/tournaments': (_) => own,
        'GET /api/tournaments/7': (_) => own,
      });
      await app.boot();
      await app.tab("Do'stlar");
      await app.tap('Turnir tashkil qilish');
      await app.tap("Do'stlar bilan");
      await app.tap('Yakka · 1v1');
      await app.tap('4 kishi');
      for (final name in ['malika_x', 'sardor_b', 'dilnoza', 'bekzod']) {
        await tester.ensureVisible(find.text(name));
        await app.tap(name);
      }
      await app.tap('Taklif yuborish');
      await tester.pump();
      expect(find.byType(OrganizeTournamentManageScreen), findsOneWidget);

      await share(tester, app);

      expect(shared, startsWith('Kuz kubogi — yopiq turnir'));
      await app.close();
    });
  });
}
