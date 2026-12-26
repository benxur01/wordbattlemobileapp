import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:word_battle/admin/admin_api_client.dart';
import 'package:word_battle/admin/admin_login_screen.dart';
import 'package:word_battle/admin/admin_root.dart';
import 'package:word_battle/admin/admin_tournament_detail_screen.dart';
import 'package:word_battle/admin/admin_tournaments_screen.dart';
import 'package:word_battle/admin/admin_users_screen.dart';
import 'package:word_battle/api/api_exception.dart';

/// The panel's screens, held to the one promise the whole thing rests on:
/// nothing fails quietly.
///
/// A refused role, a dead token, a server that is down and a nickname that is
/// taken all end up somewhere the admin can read. The failure mode being
/// guarded against is the opposite — a spinner that never resolves, or a ban
/// button that appears to do nothing.
void main() {
  /// Never `pumpAndSettle`: these screens show a `CircularProgressIndicator`
  /// while they load, which schedules frames forever and would time it out.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  void useDesktopWindow(WidgetTester tester) {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  http.Response json(Object body, [int status = 200]) => http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  Map<String, dynamic> userRow({int id = 7, bool banned = false, String? nickname = 'umida_plays'}) => {
        'id': id,
        'nickname': nickname,
        'displayName': 'Umida',
        'city': 'Toshkent',
        'rating': 1310,
        'battles': 40,
        'wins': 23,
        'admin': false,
        'banned': banned,
        'bannedAt': banned ? '2026-08-11T09:00:00Z' : null,
        'deleted': false,
        'createdAt': '2026-07-01T08:00:00Z',
        'lastSeenAt': '2026-08-10T20:15:00Z',
      };

  Map<String, dynamic> onePage(List<Map<String, dynamic>> items) => {
        'items': items,
        'page': 0,
        'size': 20,
        'total': items.length,
        'totalPages': 1,
      };

  Widget hosting(Widget child) => MaterialApp(home: Scaffold(body: child));

  group('getting into the panel', () {
    testWidgets('with no saved token the panel asks to sign in', (tester) async {
      useDesktopWindow(tester);
      FlutterSecureStorage.setMockInitialValues({});

      await tester.pumpWidget(MaterialApp(
        home: AdminRoot(api: AdminApiClient(httpClient: MockClient((_) async => json({})))),
      ));
      await settle(tester);

      expect(find.text('ADMIN PANEL'), findsOneWidget);
      expect(find.text('Google orqali kirish'), findsOneWidget);
    });

    testWidgets('a signed-in account that is not an admin is told so, not left guessing', (tester) async {
      useDesktopWindow(tester);
      FlutterSecureStorage.setMockInitialValues({'wb_admin_token': 'a-real-token'});

      // The token is perfectly good — `/users/me` answers it — and the admin
      // routes still refuse it. That is the whole case this screen exists for.
      final api = AdminApiClient(httpClient: MockClient((request) async {
        if (request.url.path == '/api/users/me') {
          return json({'id': 5, 'nickname': 'oddiy', 'initial': 'O', 'rating': 1200, 'streakDays': 0});
        }
        return json({'code': 'forbidden', 'message': "Ruxsat yo'q"}, 403);
      }));

      await tester.pumpWidget(MaterialApp(home: AdminRoot(api: api)));
      await settle(tester);

      expect(find.text("Ruxsat yo'q"), findsOneWidget);
      expect(find.textContaining('oddiy'), findsOneWidget);
      // Signing in again would produce the same answer, so the way out is to
      // use a different account rather than to retry this one.
      expect(find.text('Boshqa akkaunt bilan kirish'), findsOneWidget);
    });

    testWidgets('a server that cannot be reached keeps the token and offers a retry', (tester) async {
      useDesktopWindow(tester);
      FlutterSecureStorage.setMockInitialValues({'wb_admin_token': 'a-real-token'});

      // The rule the game's own session restore follows: a network that is down
      // says nothing about whether the token is good, so forgetting it here
      // would log the admin out for a lift or a tunnel.
      final api = AdminApiClient(httpClient: MockClient((_) async => throw const _Offline()));

      await tester.pumpWidget(MaterialApp(home: AdminRoot(api: api)));
      await settle(tester);

      expect(find.text('Qayta urinish'), findsOneWidget);
      expect(find.text('ADMIN PANEL'), findsNothing);
      expect(await const FlutterSecureStorage().read(key: 'wb_admin_token'), 'a-real-token');
    });
  });

  group('what the login screen says when it refuses', () {
    test('a banned account is named as banned, not left to the role screen', () {
      // The server refuses this one at `/auth/google` with the same `403` a
      // non-admin gets from the panel's own routes. Treating them alike would
      // put a banned player on a screen telling them to ask for an admin role
      // they never lacked, and there is nothing in this app that would help.
      final message = adminLoginMessage(ApiException('account_banned', 'Akkaunt bloklangan', statusCode: 403));

      expect(message, contains('bloklangan'));
      expect(message, isNot(contains('admin')));
    });

    test("every other failure keeps the server's own words", () {
      expect(
        adminLoginMessage(ApiException('network', "Serverga ulanib bo'lmadi — internetni tekshiring")),
        "Serverga ulanib bo'lmadi — internetni tekshiring",
      );
    });

    testWidgets('and it is drawn on the login screen rather than swallowed', (tester) async {
      useDesktopWindow(tester);

      await tester.pumpWidget(hosting(AdminLoginScreen(
        notice: adminLoginMessage(ApiException('account_banned', 'Akkaunt bloklangan', statusCode: 403)),
        onIdToken: (_) {},
        onError: (_) {},
      )));
      await settle(tester);

      expect(find.textContaining('bloklangan'), findsOneWidget);
      expect(find.text("Ruxsat yo'q"), findsNothing);
      // Still offered, because a different account may well work.
      expect(find.text('Google orqali kirish'), findsOneWidget);
    });
  });

  group('deleting an account for somebody who asked', () {
    const ask = "Akkauntni o'chirish";
    const confirm = "Butunlay o'chirish";
    const reason = "email orqali so'rov";

    Map<String, dynamic> detail({String? nickname = 'umida_plays', bool admin = false, String? email}) => {
          'user': {...userRow(nickname: nickname), 'admin': admin},
          'globalRank': 12,
          'winPercent': 57,
          'longestChain': 14,
          'wordsLearned': 90,
          'streakDays': 3,
          'lastPlayedOn': '2026-08-10',
          'recoveryEmail': email,
          'googleSignIn': false,
          'passwordSignIn': true,
        };

    /// The panel with account #7 open, and what it was sent to delete.
    Future<List<http.Request>> open(
      WidgetTester tester,
      Map<String, dynamic> account, {
      Future<http.Response> Function()? onDelete,
    }) async {
      useDesktopWindow(tester);
      FlutterSecureStorage.setMockInitialValues({'wb_admin_token': 'a-real-token'});
      final deletions = <http.Request>[];
      var lists = 0;
      final api = AdminApiClient(httpClient: MockClient((request) async {
        if (request.method == 'DELETE') {
          deletions.add(request);
          return onDelete == null ? http.Response('', 204) : await onDelete();
        }
        return switch (request.url.path) {
          '/api/users/me' => json({'id': 1, 'nickname': 'feruz_admin', 'initial': 'F', 'rating': 1200}),
          '/api/admin/metrics' => json({'totalUsers': 2}),
          '/api/admin/users/7' => json(account),
          '/api/admin/users' => json(onePage([
              {...userRow(nickname: lists++ == 0 ? 'umida_plays' : null), 'displayName': null, 'deleted': lists > 1},
            ])),
          _ => json({'code': 'not_found', 'message': request.url.path}, 404),
        };
      }));
      await tester.pumpWidget(MaterialApp(home: AdminRoot(api: api)));
      await settle(tester);
      await tester.tap(find.text('Foydalanuvchilar'));
      await settle(tester);
      await tester.tap(find.byTooltip('Batafsil'));
      await settle(tester);
      return deletions;
    }

    Future<void> openDialog(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(FilledButton, ask));
      await settle(tester);
    }

    Future<void> fill(WidgetTester tester, {String why = '', String name = ''}) async {
      final fields = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
      await tester.enterText(fields.first, why);
      await tester.enterText(fields.last, name);
      await tester.pump();
    }

    bool unlocked(WidgetTester tester) =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, confirm)).onPressed != null;

    testWidgets('the detail shows what a letter is checked against', (tester) async {
      await open(tester, detail(email: 'umida@example.test'));
      expect(find.text('umida@example.test'), findsOneWidget);
      expect(find.text('bor'), findsOneWidget, reason: 'the password');
    });

    testWidgets('an address nobody has proven is said to be missing', (tester) async {
      await open(tester, detail());
      expect(find.text("yo'q yoki tasdiqlanmagan"), findsOneWidget);
    });

    testWidgets('the button stays locked until there is a reason and the very nickname', (tester) async {
      final deletions = await open(tester, detail());
      await openDialog(tester);
      expect(find.textContaining("qaytarib bo'lmaydi"), findsOneWidget);
      expect(find.textContaining("do'stlar"), findsWidgets);
      expect(unlocked(tester), isFalse);

      for (final (why, name) in [
        (reason, ''),
        (reason, 'umida_play'),
        (reason, 'Umida_plays'),
        (reason, '#7'),
        ('', 'umida_plays'),
        ('   ', 'umida_plays'),
      ]) {
        await fill(tester, why: why, name: name);
        expect(unlocked(tester), isFalse, reason: '"$why", "$name"');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await settle(tester);
        expect(find.byType(AlertDialog), findsOneWidget, reason: 'Enter is no way round it');
      }
      await fill(tester, why: reason, name: 'umida_plays');
      expect(unlocked(tester), isTrue);

      await tester.tap(find.text('Bekor qilish'));
      await settle(tester);
      expect(deletions, isEmpty);
      expect(find.text('Akkaunt #7'), findsOneWidget);
    });

    testWidgets('an account with no nickname is confirmed by its number', (tester) async {
      await open(tester, detail(nickname: null));
      await openDialog(tester);
      await fill(tester, why: reason, name: 'Umida');
      expect(unlocked(tester), isFalse);
      await fill(tester, why: reason, name: '7');
      expect(unlocked(tester), isTrue);
    });

    testWidgets('pressed twice it is sent once, and the list comes back fresh', (tester) async {
      final answer = Completer<http.Response>();
      final deletions = await open(tester, detail(), onDelete: () => answer.future);
      await openDialog(tester);
      await fill(tester, why: reason, name: 'umida_plays');
      final button = tester.getCenter(find.widgetWithText(FilledButton, confirm));
      await tester.tapAt(button);
      await tester.tapAt(button);
      await settle(tester);

      expect(deletions, hasLength(1));
      // Still on its way: none of the account's actions can be pressed again.
      expect(find.byType(AlertDialog), findsNothing);
      for (final label in [ask, 'Bloklash']) {
        expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, label)).onPressed, isNull);
      }

      answer.complete(http.Response('', 204));
      await settle(tester);
      expect(deletions, hasLength(1));
      expect(jsonDecode(deletions.single.body), {'reason': reason});
      expect(find.text('Akkaunt #7'), findsNothing);
      expect(find.text("Akkaunt #7 o'chirildi"), findsOneWidget);
      expect(find.text("O'CHIRILGAN"), findsOneWidget);
      expect(find.text('umida_plays'), findsNothing);
    });

    testWidgets('a refusal is shown on the account it was about', (tester) async {
      await open(tester, detail(),
          onDelete: () async => json({'code': 'already_deleted', 'message': "Bu akkaunt allaqachon o'chirilgan"}, 409));
      await openDialog(tester);
      await fill(tester, why: reason, name: 'umida_plays');
      await tester.tap(find.widgetWithText(FilledButton, confirm));
      await settle(tester);

      expect(find.text("Bu akkaunt allaqachon o'chirilgan"), findsOneWidget);
      expect(find.text('Akkaunt #7'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, ask)).onPressed, isNotNull);
    });

    testWidgets('an administrator is not offered for deletion', (tester) async {
      await open(tester, detail(admin: true));
      expect(find.text("Taxallusni o'zgartirish"), findsOneWidget);
      expect(find.text(ask), findsNothing);
    });
  });

  group('the user list', () {
    testWidgets('the accounts are drawn, banned ones marked', (tester) async {
      useDesktopWindow(tester);
      final api = AdminApiClient(
        httpClient: MockClient((_) async => json(onePage([
              userRow(),
              userRow(id: 8, nickname: 'ravshan', banned: true),
            ]))),
      );

      await tester.pumpWidget(hosting(
        AdminUsersScreen(api: api, onAuthFailure: (_) {}, onOpenUser: (_) {}),
      ));
      await settle(tester);

      expect(find.text('umida_plays'), findsOneWidget);
      expect(find.text('ravshan'), findsOneWidget);
      expect(find.text('BLOK'), findsOneWidget);
      expect(find.text('faol'), findsOneWidget);
    });

    testWidgets('a ban is confirmed first, then shown on the row it changed', (tester) async {
      useDesktopWindow(tester);
      final posted = <String>[];
      final api = AdminApiClient(httpClient: MockClient((request) async {
        if (request.method == 'POST') {
          posted.add(request.url.path);
          return json(userRow(banned: true));
        }
        return json(onePage([userRow()]));
      }));

      await tester.pumpWidget(hosting(
        AdminUsersScreen(api: api, onAuthFailure: (_) {}, onOpenUser: (_) {}),
      ));
      await settle(tester);

      await tester.tap(find.byTooltip('Bloklash'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Nothing has been sent yet: the dialog is the confirmation.
      expect(posted, isEmpty);
      expect(find.text('Akkauntni bloklash'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Bloklash'));
      await settle(tester);

      expect(posted, ['/api/admin/users/7/ban']);
      expect(find.text('BLOK'), findsOneWidget);
      expect(find.textContaining('bloklandi'), findsOneWidget);
    });

    testWidgets('backing out of the confirmation changes nothing', (tester) async {
      useDesktopWindow(tester);
      var posts = 0;
      final api = AdminApiClient(httpClient: MockClient((request) async {
        if (request.method == 'POST') {
          posts++;
          return json(userRow(banned: true));
        }
        return json(onePage([userRow()]));
      }));

      await tester.pumpWidget(hosting(
        AdminUsersScreen(api: api, onAuthFailure: (_) {}, onOpenUser: (_) {}),
      ));
      await settle(tester);

      await tester.tap(find.byTooltip('Bloklash'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Bekor qilish'));
      await settle(tester);

      expect(posts, 0);
      expect(find.text('BLOK'), findsNothing);
    });

    testWidgets('a nickname the server refuses is shown, not swallowed', (tester) async {
      useDesktopWindow(tester);
      final api = AdminApiClient(httpClient: MockClient((request) async {
        if (request.method == 'PUT') {
          return json({'code': 'nickname_taken', 'message': 'Bu taxallus band'}, 409);
        }
        return json(onePage([userRow()]));
      }));

      await tester.pumpWidget(hosting(
        AdminUsersScreen(api: api, onAuthFailure: (_) {}, onOpenUser: (_) {}),
      ));
      await settle(tester);

      await tester.tap(find.byTooltip("Taxallusni o'zgartirish"));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(find.byType(TextField).last, 'band_nom');
      await tester.tap(find.widgetWithText(FilledButton, "O'zgartirish"));
      await settle(tester);

      expect(find.text('Bu taxallus band'), findsOneWidget);
    });

    testWidgets('a failed load says what went wrong and offers the way back', (tester) async {
      useDesktopWindow(tester);
      final api = AdminApiClient(
        httpClient: MockClient((_) async => json({'code': 'internal', 'message': 'Server xatosi'}, 500)),
      );

      await tester.pumpWidget(hosting(
        AdminUsersScreen(api: api, onAuthFailure: (_) {}, onOpenUser: (_) {}),
      ));
      await settle(tester);

      expect(find.text('Server xatosi'), findsOneWidget);
      expect(find.text('Qayta urinish'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('a body that will not parse becomes a line rather than a spinner', (tester) async {
      useDesktopWindow(tester);
      // A `200` whose shape this client cannot read. Before the plain `catch`
      // in `AdminLoading.guard` this escaped as a `FormatException` and left
      // the screen loading forever with nothing said.
      final api = AdminApiClient(httpClient: MockClient((_) async => json({'items': 'not a list'})));

      await tester.pumpWidget(hosting(
        AdminUsersScreen(api: api, onAuthFailure: (_) {}, onOpenUser: (_) {}),
      ));
      await settle(tester);

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.textContaining("Javobni o'qib bo'lmadi"), findsOneWidget);
    });

    testWidgets('a dead token is handed up rather than shown as a banner', (tester) async {
      useDesktopWindow(tester);
      ApiException? handed;
      final api = AdminApiClient(
        httpClient: MockClient((_) async => json({'code': 'unauthorized', 'message': 'Token eskirgan'}, 401)),
      );

      await tester.pumpWidget(hosting(
        AdminUsersScreen(api: api, onAuthFailure: (e) => handed = e, onOpenUser: (_) {}),
      ));
      await settle(tester);

      // The screen cannot fix this one — only the root can, by dropping the
      // session and going back to the login screen.
      expect(handed?.isUnauthorized, isTrue);
      expect(find.text('Token eskirgan'), findsNothing);
    });
  });

  group('the seats of a tournament', () {
    const solo = {'userId': 7, 'label': 'umida_plays', 'status': 'invited'};
    const pair = {...solo, 'partnerUserId': 8, 'partnerLabel': 'otabek', 'partnerStatus': 'accepted'};

    /// The page of one tournament, whose seats the server gives back on
    /// removal. Returns what has been asked of it.
    Future<List<String>> open(
      WidgetTester tester, {
      required Map<String, Object?> seat,
      String status = 'open',
    }) async {
      useDesktopWindow(tester);
      final asked = <String>[];
      final seats = [seat];
      final api = AdminApiClient(httpClient: MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'POST') asked.add('${path.split('/').last} ${request.body}');
        if (path.endsWith('/remove')) seats.clear();
        if (request.method == 'POST') return http.Response('', 200);
        if (path.endsWith('/users/search')) return json([userRow()]);
        return json({
          'tournament': {
            'id': 9,
            'name': 'Kuz kubogi',
            'size': 4,
            'status': status,
            'format': seat['partnerUserId'] == null ? 'solo' : 'team',
          },
          'participants': seats,
        });
      }));
      await tester.pumpWidget(hosting(
        AdminTournamentDetailScreen(api: api, tournamentId: 9, onAuthFailure: (_) {}, onBack: () {}),
      ));
      await settle(tester);
      expect(find.text('umida_plays'), findsOneWidget);
      return asked;
    }

    testWidgets('one is given back after a question, and the player can be invited again', (tester) async {
      final asked = await open(tester, seat: solo);
      await tester.enterText(find.byType(TextField), 'umida');
      await tester.pump(const Duration(milliseconds: 600));
      await settle(tester);
      await tester.tap(find.text('Taklif qilish'));
      await settle(tester);
      expect(find.text('Taklif qilish'), findsNothing);
      asked.clear();

      await tester.tap(find.byTooltip('Chiqarish'));
      await settle(tester);
      expect(asked, isEmpty);
      await tester.tap(find.text('Chiqarish'));
      await settle(tester);

      expect(asked, ['remove {"userId":7}']);
      expect(find.byTooltip('Chiqarish'), findsNothing);
      expect(find.text('umida_plays turnirdan chiqarildi'), findsOneWidget);
      expect(find.text('Taklif qilish'), findsOneWidget);
    });

    testWidgets('of a pair both go, and the question names both', (tester) async {
      final asked = await open(tester, seat: pair);

      await tester.tap(find.byTooltip('Chiqarish'));
      await settle(tester);
      expect(find.text('Jamoani chiqarish'), findsOneWidget);
      expect(find.textContaining('umida_plays + otabek'), findsOneWidget);
      await tester.tap(find.text('Chiqarish'));
      await settle(tester);

      expect(asked, ['remove {"userId":7}']);
    });

    testWidgets('are not taken back once it has begun', (tester) async {
      await open(tester, seat: solo, status: 'in_progress');

      expect(find.byTooltip('Chiqarish'), findsNothing);
    });
  });

  testWidgets('a tournament name the server refuses goes back to its field', (tester) async {
    useDesktopWindow(tester);
    const refusal = 'Turnir nomida odobsiz so‘z bor';
    final names = <Object?>[];
    int? opened;
    final api = AdminApiClient(httpClient: MockClient((request) async {
      if (request.method == 'GET') return json(onePage([]));
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      names.add(body['name']);
      return names.length == 1
          ? json({'code': 'name_offensive', 'message': refusal}, 400)
          : json({'id': 9, 'name': body['name'], 'size': body['size'], 'status': 'open', 'format': body['format']});
    }));
    await tester.pumpWidget(hosting(
      AdminTournamentsScreen(api: api, onAuthFailure: (_) {}, onOpenTournament: (id) => opened = id),
    ));
    await settle(tester);
    await tester.tap(find.text('Yangi turnir'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'yomon nom');
    await tester.tap(find.text('16'));
    await tester.pump();
    await tester.tap(find.text('Yaratish'));
    await settle(tester);

    expect(find.text(refusal), findsOneWidget);
    expect(find.widgetWithText(TextField, 'yomon nom'), findsOneWidget);
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '16')).selected, isTrue);

    await tester.enterText(find.byType(TextField), 'yaxshi nom');
    await tester.pump();
    expect(find.text(refusal), findsNothing);
    await tester.tap(find.text('Yaratish'));
    await settle(tester);

    expect(names, ['yomon nom', 'yaxshi nom']);
    expect(opened, 9);
  });
}

/// Stands in for a dart:io SocketException without importing dart:io.
class _Offline implements Exception {
  const _Offline();
}
