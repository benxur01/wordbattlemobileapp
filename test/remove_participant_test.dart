import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:word_battle/screens/duel_screen.dart';
import 'package:word_battle/screens/organize_tournament_manage_screen.dart';

import 'app_driver.dart';

/// Taking a seat back in one's own tournament, and offering it to another.
///
/// Whoever had been invited stayed on the list for good. One friend who did not
/// answer kept the bracket from ever starting, and all there was to do was call
/// the whole of it off.

const _another = {'id': 5, 'nickname': 'bekzod', 'displayName': 'Bekzod', 'initial': 'B', 'rating': 1100, 'streakDays': 0};
const _users = [friend, partner, stranger, _another];

/// The setup screen of a private tournament of [size] seats, on a server that
/// keeps the seats as the real one does, and what has been asked of it.
Future<(AppDriver, List<String>)> _managing(
  WidgetTester tester,
  List<Map<String, Object?>> seats, {
  bool team = false,
  String visibility = 'private',
  int size = 4,
}) async {
  final app = AppDriver(tester);
  final calls = <String>[];
  final own = {
    'id': 9,
    'name': 'jasur_07 turniri',
    'size': size,
    'status': 'open',
    'visibility': visibility,
    'format': team ? 'team' : 'solo',
  };
  Map<String, Object?> seat(List<int> ids) => {
        'userId': ids.first,
        'user': _users.firstWhere((user) => user['id'] == ids.first),
        'status': 'invited',
        if (ids.length > 1) ...{
          'partnerUserId': ids[1],
          'partner': _users.firstWhere((user) => user['id'] == ids[1]),
          'partnerStatus': 'invited',
        },
      };
  Map<String, dynamic> note(String what, http.Request request) {
    calls.add('$what ${request.body}');
    return jsonDecode(request.body) as Map<String, dynamic>;
  }

  app.routes.addAll({
    'GET /api/friends': (_) => [
          for (final user in _users) {'user': user, 'online': true, 'inBattle': false},
        ],
    'POST /api/tournaments': (_) => own,
    'GET /api/tournaments/9': (_) => own,
    'GET /api/tournaments/9/participants': (_) => [...seats],
    'POST /api/tournaments/9/remove': (request) {
      final id = note('remove', request)['userId'];
      seats.removeWhere((seat) => seat['userId'] == id || seat['partnerUserId'] == id);
      return http.Response('', 200);
    },
    'POST /api/tournaments/9/invite': (request) {
      seats.add(seat([note('invite', request)['userId'] as int]));
      return http.Response('', 200);
    },
    'POST /api/tournaments/9/invite-team': (request) {
      final body = note('invite-team', request);
      seats.add(seat([body['userId'] as int, body['partnerUserId'] as int]));
      return http.Response('', 200);
    },
  });
  await app.boot();
  await app.tab("Do'stlar");
  await app.tap('Turnir tashkil qilish');
  // The quickest way to the setup screen; what is in it is said above.
  await app.tap('Ommaviy');
  await app.tap('4 kishi');
  await app.tap('Turnir yaratish');
  await tester.pump();
  expect(find.byType(OrganizeTournamentManageScreen), findsOneWidget);
  return (app, calls);
}

Map<String, Object?> _seat(Map<String, Object?> user, {String status = 'invited'}) =>
    {'userId': user['id'], 'user': user, 'status': status};

Map<String, Object?> _pair(Map<String, Object?> one, Map<String, Object?> two) =>
    {..._seat(one, status: 'accepted'), 'partnerUserId': two['id'], 'partner': two, 'partnerStatus': 'invited'};

Future<void> _dialog(AppDriver app) => app.tester.pump(const Duration(milliseconds: 400));

Future<void> _press(AppDriver app, Finder what) async {
  await app.tester.ensureVisible(what);
  await app.tester.tap(what);
  await app.tester.pump();
  await _dialog(app);
}

final _remove = find.bySemanticsLabel("O'yinchini chiqarish");

void main() {
  testWidgets('a player is removed after a question, and the list says so', (tester) async {
    final (app, calls) = await _managing(tester, [_seat(friend), _seat(partner, status: 'accepted')]);
    expect(_remove, findsNWidgets(2));

    await _press(app, _remove.first);
    expect(find.text('malika_x chiqarilsinmi?'), findsOneWidget);
    expect(calls, isEmpty);

    await _press(app, find.text('Chiqarish'));
    await tester.pump();

    expect(calls.single, 'remove {"userId":2}');
    expect(find.text('malika_x'), findsNothing);
    expect(find.text('sardor_b'), findsOneWidget);
    await app.close();
  });

  testWidgets('a player stays when the question is answered with no', (tester) async {
    final (app, calls) = await _managing(tester, [_seat(friend)]);
    await _press(app, _remove);

    await _press(app, find.text('Bekor qilish'));

    expect(calls, isEmpty);
    expect(find.text('malika_x'), findsOneWidget);
    await app.close();
  });

  testWidgets('somebody else is invited to the free seat at once', (tester) async {
    final (app, calls) = await _managing(tester, [_seat(friend), _seat(partner), _seat(stranger), _seat(_another)]);
    expect(find.text('Taklif qilish'), findsNothing, reason: 'every seat is offered to somebody');
    await _press(app, _remove.first);
    await _press(app, find.text('Chiqarish'));
    await tester.pump();
    expect(find.text("1 ta bo'sh o'rin bor"), findsOneWidget);

    await _press(app, find.text('Taklif qilish'));
    expect(find.text('sardor_b'), findsNothing, reason: 'only those who have no seat yet');
    await _press(app, find.text('malika_x'));
    await tester.pump();

    expect(calls.last, 'invite {"userId":2}');
    expect(_remove, findsNWidgets(4));
    expect(find.text('Taklif qilish'), findsNothing);
    await app.close();
  });

  testWidgets('a seat that was turned down counts as free', (tester) async {
    final (app, _) = await _managing(
      tester,
      [_seat(friend, status: 'declined'), _seat(partner), _seat(stranger), _seat(_another)],
    );
    expect(find.text("1 ta bo'sh o'rin bor"), findsOneWidget);
    await app.close();
  });

  testWidgets('of a team the whole seat goes, and the question says so', (tester) async {
    final (app, calls) = await _managing(tester, [_pair(friend, partner)], team: true);

    await _press(app, find.bySemanticsLabel('Jamoani chiqarish'));
    expect(find.textContaining('malika_x va sardor_b bitta o\'rinni egallagan: ikkalasi ham'), findsOneWidget);
    await _press(app, find.text('Chiqarish'));
    await tester.pump();

    expect(calls.single, 'remove {"userId":2}');
    expect(find.text('malika_x'), findsNothing);
    expect(find.text('sardor_b'), findsNothing);

    await _press(app, find.text('Taklif qilish'));
    await _press(app, find.text('malika_x'));
    expect(find.text("malika_x kim bilan o'ynaydi?"), findsOneWidget);
    await _press(app, find.text('bekzod'));
    await tester.pump();

    expect(calls.last, 'invite-team {"userId":2,"partnerUserId":5}');
    expect(find.text('bekzod'), findsOneWidget);
    await app.close();
  });

  testWidgets('a refusal is shown, and the list read again', (tester) async {
    final seats = [_seat(friend)];
    final (app, _) = await _managing(tester, seats);
    app.routes['POST /api/tournaments/9/remove'] = (_) {
      seats.clear();
      return http.Response(
        jsonEncode({'code': 'participant_not_found', 'message': "Bu o'yinchi turnir ro'yxatida yo'q"}),
        404,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    };

    await _press(app, _remove);
    await _press(app, find.text('Chiqarish'));
    await tester.pump();

    expect(find.text("Bu o'yinchi turnir ro'yxatida yo'q"), findsOneWidget);
    expect(find.text('malika_x'), findsNothing);
    await app.close();
  });

  testWidgets('a public tournament fills its seats by itself', (tester) async {
    final (app, _) = await _managing(tester, [_seat(friend, status: 'accepted')], visibility: 'public');

    expect(_remove, findsOneWidget);
    expect(find.text('Taklif qilish'), findsNothing);
    await app.close();
  });

  testWidgets('a duel that begins is not covered by the list of friends', (tester) async {
    final (app, _) = await _managing(tester, [_seat(friend)]);
    await _press(app, find.text('Taklif qilish'));

    await app.startDuel();

    expect(find.byType(DuelScreen).hitTestable(), findsOneWidget);
    await app.close();
  });
}
