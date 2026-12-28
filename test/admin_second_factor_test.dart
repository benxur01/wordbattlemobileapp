import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:word_battle/admin/admin_api_client.dart';
import 'package:word_battle/admin/admin_login_screen.dart';
import 'package:word_battle/admin/admin_metrics_screen.dart';
import 'package:word_battle/admin/admin_root.dart';
import 'package:word_battle/admin/admin_second_factor_screen.dart';
import 'package:word_battle/api/api_exception.dart';
import 'package:word_battle/theme.dart';

http.Response _json(Object? body, [int status = 200]) => http.Response(jsonEncode(body), status,
    headers: {'content-type': 'application/json; charset=utf-8'});

http.Response _refusal(int status, String code, String message) => _json({'code': code, 'message': message}, status);

/// The server, as far as the panel sees it: closed without the pass it gave last.
class _Server {
  bool ready = true;
  bool here = true;
  String goodCode = '123456';
  String recoveryCode = 'ABCD-EFGH-IJKL-MNOP';
  String? pass;
  int passes = 0;
  int secrets = 0;
  int left = 8;
  http.Response? instead;

  final asked = <String>[];
  final bodies = <String, Object?>{};

  static const secret = 'GEZD GNBV GY3T QOJQ GEZD GNBV GY3T QOJQ';
  static final link = 'otpauth://totp/Word%20Battle:feruz_admin?secret=${secret.replaceAll(' ', '')}'
      '&issuer=Word%20Battle&algorithm=SHA1&digits=6&period=30';
  static final codes = [for (final a in 'ABCDEFGH'.split('')) '${a}2K7-QXWM-5TRN-VY3$a'];

  String _givePass() => pass = 'pass-${++passes}';

  /// What the hour without use does.
  void expire() => pass = 'nobody has this one';

  Future<http.Response> answer(http.Request request) async {
    final path = request.url.path.replaceFirst('/api', '');
    final call = '${request.method} $path';
    asked.add(call);
    final body = request.body.isEmpty ? null : jsonDecode(request.body) as Map<String, dynamic>;
    bodies[call] = body;
    final code = body?['code'];
    switch (call) {
      case 'POST /auth/login':
        return _json({'token': 'a-session', 'user': _me, 'needsNickname': false});
      case 'POST /auth/logout':
        return http.Response('', 204);
      case 'GET /users/me':
        return _json(_me);
      case 'GET /admin/second-factor':
        return _json({'ready': ready, 'here': here, 'recoveryCodesLeft': ready ? left : 0});
      case 'POST /admin/second-factor/pass':
        if (instead case final refusal?) return refusal;
        if (code == recoveryCode) return _json({'pass': _givePass()});
        if (code != goodCode) return _refusal(400, 'wrong_code', "Kod noto'g'ri yoki vaqti o'tgan");
        return _json({'pass': _givePass()});
      case 'POST /admin/second-factor/set-up':
        if (ready && code != goodCode) return _refusal(400, 'wrong_code', "Kod noto'g'ri yoki vaqti o'tgan");
        return _json({'secret': secrets++ == 0 ? secret : 'MFRG $secret'.substring(0, 39), 'link': link});
      case 'POST /admin/second-factor/confirm':
        if (instead case final refusal?) {
          instead = null;
          return refusal;
        }
        if (code != goodCode) return _refusal(400, 'wrong_code', "Kod noto'g'ri yoki vaqti o'tgan");
        ready = true;
        return _json({'pass': _givePass(), 'recoveryCodes': codes});
    }
    if (request.headers['X-Admin-Pass'] != pass || pass == null) {
      return _refusal(403, 'second_factor_required', 'Autentifikator ilovasidagi kodni kiriting');
    }
    return switch (call) {
      'POST /admin/second-factor/recovery-codes' => code == goodCode
          ? _json({'recoveryCodes': codes})
          : _refusal(400, 'wrong_code', "Kod noto'g'ri yoki vaqti o'tgan"),
      'GET /admin/metrics' => _json({'totalUsers': 1843, 'bannedUsers': 4, 'battlesToday': 212}),
      'GET /admin/users' => _json({'items': [_player(false)], 'page': 0, 'size': 20, 'total': 1, 'totalPages': 1}),
      'POST /admin/users/7/ban' => _json(_player(true)),
      _ => _json(<String, Object?>{}),
    };
  }

  static const _me = {'id': 1, 'nickname': 'feruz_admin', 'initial': 'F', 'rating': 1200, 'streakDays': 0};

  static Map<String, Object?> _player(bool banned) => {
        'id': 7, 'nickname': 'umida_plays', 'rating': 1310, 'battles': 40, 'wins': 23,
        'admin': false, 'banned': banned, 'deleted': false,
      };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    Future<ByteData> read(String path) async => ByteData.sublistView(await File(path).readAsBytes());
    await (FontLoader('SpaceGrotesk')..addFont(read('assets/fonts/SpaceGrotesk-VariableFont_wght.ttf'))).load();
    final mono = FontLoader('JetBrainsMono');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      mono.addFont(read('assets/fonts/JetBrainsMono-$weight.ttf'));
    }
    await mono.load();
    final icons = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
    if (File(icons).existsSync()) await (FontLoader('MaterialIcons')..addFont(read(icons))).load();
    Directory('build/screens').createSync(recursive: true);
  });

  late _Server server;
  late List<String> copied;
  const storage = FlutterSecureStorage();

  setUp(() {
    server = _Server();
    copied = [];
    FlutterSecureStorage.setMockInitialValues({'wb_admin_token': 'a-session'});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
        return null;
      },
    );
  });

  tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, null));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> open(WidgetTester tester, {Size size = const Size(1440, 1000), Brightness? palette, Key? key}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        key: UniqueKey(),
        debugShowCheckedModeBanner: false,
        theme: palette == null ? null : ThemeData(brightness: palette, fontFamily: 'SpaceGrotesk'),
        home: AdminRoot(api: AdminApiClient(httpClient: MockClient(server.answer))),
      ),
    ));
    await settle(tester);
  }

  final field = find.descendant(of: find.byType(AdminCodeEntry), matching: find.byType(TextField));

  Future<void> type(WidgetTester tester, String code) async {
    await tester.enterText(field, code);
    await settle(tester);
  }

  group('the code', () {
    testWidgets('comes after the sign-in and opens the panel', (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      await open(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Taxallus (Nickname)'), 'feruz_admin');
      await tester.enterText(find.widgetWithText(TextField, 'Parol'), 'parol');
      await tester.tap(find.widgetWithText(FilledButton, 'Kirish'));
      await settle(tester);

      expect(find.byType(AdminSecondFactorGate), findsOneWidget);
      expect(find.text('feruz_admin'), findsOneWidget);
      expect(find.byType(AdminMetricsScreen), findsNothing);
      expect(tester.widget<TextField>(field).keyboardType, TextInputType.number);

      // Sent by itself with the last digit, spaces and all.
      await type(tester, '123 45');
      expect(server.asked, isNot(contains('POST /admin/second-factor/pass')));
      await type(tester, '123 456');

      expect(find.byType(AdminSecondFactorGate), findsNothing);
      expect(find.text('1843'), findsOneWidget);
      expect(await storage.read(key: 'wb_admin_pass'), 'pass-1');
    });

    testWidgets('is not asked for again when the page is loaded again', (tester) async {
      server.pass = 'pass-0';
      FlutterSecureStorage.setMockInitialValues({'wb_admin_token': 'a-session', 'wb_admin_pass': 'pass-0'});
      await open(tester);
      expect(find.text('1843'), findsOneWidget);
      expect(server.asked, isNot(contains('GET /admin/second-factor')));
    });

    testWidgets('a wrong one says so and leaves the field empty for the next', (tester) async {
      await open(tester);
      await type(tester, '000000');
      expect(find.text("Kod noto'g'ri yoki vaqti o'tgan"), findsOneWidget);
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);

      server.instead = _refusal(429, 'too_many_attempts', "Juda ko'p noto'g'ri kod — o'n daqiqadan keyin urinib ko'ring");
      await type(tester, '123456');
      expect(find.textContaining("o'n daqiqadan keyin"), findsOneWidget);

      server.instead = null;
      await type(tester, '123456');
      expect(find.byType(AdminMetricsScreen), findsOneWidget);
    });

    testWidgets('a recovery code does in its place', (tester) async {
      await open(tester);
      await tester.tap(find.text('Zaxira kod bilan'));
      await settle(tester);
      expect(tester.widget<TextField>(field).keyboardType, isNot(TextInputType.number));
      await type(tester, 'ABCD-EFGH-IJKL-MNOP');
      // As long as it is being typed there is no telling that it is whole.
      expect(find.byType(AdminSecondFactorGate), findsOneWidget);
      await tester.tap(find.text('Davom etish'));
      await settle(tester);
      expect(find.byType(AdminMetricsScreen), findsOneWidget);
    });

    testWidgets('whoever has none signs out, and the pass goes with the session', (tester) async {
      server.pass = 'another';
      FlutterSecureStorage.setMockInitialValues({'wb_admin_token': 'a-session', 'wb_admin_pass': 'too-old'});
      await open(tester);
      // Nothing is open yet that could be said to be still there.
      expect(find.textContaining('Vaqt tugadi'), findsNothing);
      await tester.tap(find.text('Chiqish'));
      await settle(tester);

      expect(find.byType(AdminLoginScreen), findsOneWidget);
      expect(server.asked, contains('POST /auth/logout'));
      expect(await storage.read(key: 'wb_admin_token'), isNull);
      expect(await storage.read(key: 'wb_admin_pass'), isNull);
    });

    testWidgets('a session that ends meanwhile leads back to the sign-in', (tester) async {
      await open(tester);
      server.instead = _refusal(401, 'unauthorized', 'Token eskirgan');
      await type(tester, '123456');
      expect(find.byType(AdminLoginScreen), findsOneWidget);
      expect(find.text('Sessiya tugadi — qaytadan kiring'), findsOneWidget);
    });
  });

  group('running out in the middle of work', () {
    testWidgets('what was being done is done after the code, with what was typed for it', (tester) async {
      await open(tester);
      await type(tester, '123456');
      await tester.tap(find.text('Foydalanuvchilar').first);
      await settle(tester);
      await tester.enterText(find.byType(TextField), 'umida');
      await tester.tap(find.byTooltip('Bloklash'));
      await settle(tester);
      await tester.enterText(
          find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), "so'kindi");
      server.expire();
      await tester.tap(find.widgetWithText(FilledButton, 'Bloklash'));
      await settle(tester);

      expect(find.byType(AdminSecondFactorGate), findsOneWidget);
      expect(find.textContaining('joyida turibdi'), findsOneWidget);
      await type(tester, '123456');

      expect(find.byType(AdminSecondFactorGate), findsNothing);
      expect(server.bodies['POST /admin/users/7/ban'], {'reason': "so'kindi"});
      expect(find.text('BLOK'), findsOneWidget);
      expect(find.text('umida'), findsOneWidget, reason: 'the search is as it was');
    });

    test('calls refused together ask once, and one that comes late does not ask again', () async {
      final api = AdminApiClient(httpClient: MockClient((request) async {
        // The second one is answered long after the first.
        if (request.url.path.endsWith('/users') && request.headers['X-Admin-Pass'] == null) {
          await Future<void>.delayed(const Duration(milliseconds: 40));
        }
        return server.answer(request);
      }))
        ..token = 'a-session';
      var times = 0;
      api.onPassNeeded = () async {
        times++;
        api.pass = await api.passFor('123456');
        return true;
      };

      final (metrics, users) = await (api.metrics(), api.users()).wait;

      expect(metrics.totalUsers, 1843);
      expect(users.items, hasLength(1));
      expect(times, 1);
    });

    test('nobody to ask, it is a refusal like any other and not one of the role', () async {
      final api = AdminApiClient(httpClient: MockClient(server.answer))..token = 'a-session';
      await expectLater(
        api.metrics(),
        throwsA(isA<ApiException>()
            .having((e) => e.needsSecondFactor, 'needsSecondFactor', isTrue)
            .having((e) => e.isRoleRefusal, 'isRoleRefusal', isFalse)),
      );
    });
  });

  group('setting it up', () {
    testWidgets('the secret, a first code, and the recovery codes, in that order', (tester) async {
      server.ready = false;
      await open(tester, size: const Size(1440, 1200));
      expect(find.text(_Server.secret), findsOneWidget);
      expect(find.text(_Server.link), findsOneWidget);
      await tester.tap(find.byTooltip('Nusxa olish').first);
      await settle(tester);
      expect(copied, [_Server.secret.replaceAll(' ', '')]);

      await type(tester, '000000');
      expect(find.text("Kod noto'g'ri yoki vaqti o'tgan"), findsOneWidget);
      expect(find.text(_Server.secret), findsOneWidget);
      await type(tester, '123456');

      // The panel waits until they are written down.
      expect(find.byType(AdminRecoveryCodes), findsOneWidget);
      expect(find.text(_Server.codes.join('\n')), findsOneWidget);
      expect(find.text(_Server.secret), findsNothing);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Davom etish')).onPressed, isNull);
      await tester.tap(find.byTooltip('Nusxa olish'));
      await tester.tap(find.text('Yozib oldim'));
      await settle(tester);
      expect(copied.last.split('\n'), _Server.codes);
      await tester.tap(find.text('Davom etish'));
      await settle(tester);
      expect(find.byType(AdminMetricsScreen), findsOneWidget);
    });

    testWidgets('elsewhere it says where to go, and looks again when asked', (tester) async {
      server
        ..ready = false
        ..here = false;
      await open(tester);
      expect(find.textContaining('server turgan mashinaning'), findsOneWidget);
      expect(find.text('ssh -L 8080:localhost:8080 SERVER'), findsOneWidget);
      expect(server.asked, isNot(contains('POST /admin/second-factor/set-up')));
      expect(field, findsNothing);

      server.ready = true;
      await tester.tap(find.text('Qayta tekshirish'));
      await settle(tester);
      await type(tester, '123456');
      expect(find.byType(AdminMetricsScreen), findsOneWidget);
    });

    testWidgets('left for too long it begins again', (tester) async {
      server
        ..ready = false
        ..instead = _refusal(409, 'second_factor_no_set_up', "Sozlash vaqti o'tgan — boshidan boshlang");
      await open(tester, size: const Size(1440, 1200));
      await type(tester, '123456');
      expect(find.textContaining('Sozlash vaqti o‘tdi'), findsOneWidget);
      expect(server.secrets, 2);
      expect(find.text(_Server.secret), findsNothing);
      expect(find.textContaining('MFRG'), findsOneWidget);
      await type(tester, '123456');
      expect(find.byType(AdminRecoveryCodes), findsOneWidget);
    });
  });

  group('its place in the panel', () {
    Future<void> openPage(WidgetTester tester) async {
      await open(tester, size: const Size(1440, 1300));
      await type(tester, '123456');
      await tester.tap(find.text('Ikki bosqichli kirish'));
      await settle(tester);
    }

    testWidgets('new recovery codes for a code', (tester) async {
      server.left = 2;
      await openPage(tester);
      expect(find.text('2 ta ishlatilmagan kod qoldi.'), findsOneWidget);
      await tester.tap(find.text('Yangilarini olish'));
      await settle(tester);
      // One of the old ones is not enough for that, and is not offered.
      expect(find.text('Zaxira kod bilan'), findsNothing);
      await type(tester, '123456');
      expect(find.byType(AdminRecoveryCodes), findsOneWidget);
      await tester.tap(find.text('Yozib oldim'));
      await settle(tester);
      await tester.tap(find.text('Davom etish'));
      await settle(tester);
      expect(find.textContaining('Zaxira kodlar yangilandi'), findsOneWidget);
      expect(find.byType(AdminRecoveryCodes), findsNothing);
    });

    testWidgets('another app for a code of the one there is, and the panel stays open', (tester) async {
      await openPage(tester);
      await tester.tap(find.text('Ilovani almashtirish'));
      await settle(tester);
      expect(server.asked, isNot(contains('POST /admin/second-factor/set-up')));
      await type(tester, '000000');
      expect(find.text(_Server.secret), findsNothing);
      await type(tester, '123456');
      expect(find.text(_Server.secret), findsOneWidget);
      await type(tester, '123456');
      expect(find.byType(AdminRecoveryCodes), findsOneWidget);
      // There is nothing left to go back to.
      expect(find.text('Bekor qilish'), findsNothing);
      await tester.tap(find.text('Yozib oldim'));
      await settle(tester);
      await tester.tap(find.text('Davom etish'));
      await settle(tester);
      expect(find.text('Kod ilovasi ulandi'), findsOneWidget);

      await tester.tap(find.text('Ko‘rsatkichlar').first);
      await settle(tester);
      expect(find.text('1843'), findsOneWidget);
      expect(find.byType(AdminSecondFactorGate), findsNothing);
    });
  });

  testWidgets('drawn', (tester) async {
    addTearDown(() => WBTheme.followPlatform(Brightness.dark));

    for (final (palette, size, suffix) in [
      (Brightness.dark, const Size(1440, 900), 'dark'),
      (Brightness.light, const Size(1440, 900), 'light'),
      (Brightness.dark, const Size(420, 900), 'dark-narrow'),
      (Brightness.light, const Size(420, 900), 'light-narrow'),
    ]) {
      WBTheme.followPlatform(palette);
      final key = GlobalKey();

      Future<void> draw(String name) async {
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull, reason: '$name $suffix');
        await tester.runAsync(() async {
          final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          File('build/screens/admin-2fa-$name-$suffix.png').writeAsBytesSync(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      Future<void> tap(Finder what) async {
        await tester.ensureVisible(what);
        await tester.tap(what);
        await settle(tester);
      }

      server = _Server()..ready = false;
      FlutterSecureStorage.setMockInitialValues({'wb_admin_token': 'a-session'});
      await open(tester, size: size, palette: palette, key: key);
      await draw('set-up');
      await type(tester, '123456');
      await draw('recovery-codes');

      server = _Server()
        ..ready = false
        ..here = false;
      await open(tester, size: size, palette: palette, key: key);
      await draw('elsewhere');

      server = _Server();
      FlutterSecureStorage.setMockInitialValues({'wb_admin_token': 'a-session', 'wb_admin_pass': 'old'});
      await open(tester, size: size, palette: palette, key: key);
      await draw('code');
      await type(tester, '000000');
      await draw('wrong-code');
      await tap(find.text('Zaxira kod bilan'));
      await draw('recovery');
      await tap(find.text('Ilovadagi kod bilan'));
      await type(tester, '123456');
      await tap(find.byIcon(Icons.phonelink_lock_outlined));
      await draw('page');
      await tap(find.text('Ilovani almashtirish'));
      await draw('page-replace');
      await type(tester, '123456');
      await draw('page-new-app');
      server.expire();
      await tap(find.byTooltip('Ko‘rsatkichlar').evaluate().isEmpty
          ? find.text('Ko‘rsatkichlar').first
          : find.byTooltip('Ko‘rsatkichlar'));
      await draw('ran-out');
    }
  });
}
