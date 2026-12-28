import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:word_battle/admin/admin_api_client.dart';
import 'package:word_battle/admin/admin_pace_screen.dart';
import 'package:word_battle/admin/admin_root.dart';
import 'package:word_battle/theme.dart';

/// The administrators' list of players who answer as a program does. It accuses
/// people, so what it says of them has to be right, and has to say that it may
/// not be.

Map<String, Object?> _duel(int id, {bool team = false, bool fast = true, bool steady = false, int day = 20}) => {
      'id': id,
      'team': team,
      'others': team ? ['sardor_b', 'dilnoza', 'bekzod_99'] : ['malika_x'],
      'playedAt': '2026-12-${day}T14:05:00Z',
      'words': 9,
      'fastWords': fast ? 9 : 0,
      'msPerLetter': fast ? 18 + id % 5 : 420 + id % 7,
      'averageMs': fast ? 96 : 2412,
      'spreadPercent': steady ? 2 : 31,
      'fast': fast,
      'steady': steady,
    };

final _players = [
  {
    'userId': 41,
    'nickname': 'tezkor_uz',
    'rating': 1612,
    'banned': false,
    'judgedDuels': 6,
    'duels': [for (var i = 0; i < 5; i++) _duel(5210 - i, team: i == 2, day: 27 - i)],
  },
  {
    'userId': 77,
    'nickname': 'bir_maromda',
    'rating': 1184,
    'banned': true,
    'judgedDuels': 9,
    'duels': [for (var i = 0; i < 4; i++) _duel(4980 - i, fast: false, steady: true, day: 19 - i)],
  },
];

http.Response _json(Object? body, [int status = 200]) => http.Response(jsonEncode(body), status,
    headers: {'content-type': 'application/json; charset=utf-8'});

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

  late List<Map<String, Object?>> listed;
  late List<String> asked;

  setUp(() {
    listed = _players;
    asked = [];
  });

  AdminApiClient api({http.Response? instead}) => AdminApiClient(httpClient: MockClient((request) async {
        asked.add('${request.method} ${request.url.path}');
        if (request.url.path.endsWith('/review')) {
          listed = [for (final player in listed) if (!request.url.path.contains('/${player['userId']}/')) player];
          return http.Response('', 204);
        }
        return instead ??
            switch (request.url.path) {
              '/api/admin/pace' => _json({
                  'limits': {'machineMsPerLetter': 80, 'steadySpreadPercent': 5, 'windowDays': 30},
                  'players': listed,
                }),
              '/api/users/me' => _json({'id': 1, 'nickname': 'feruz_admin', 'initial': 'F', 'rating': 1200}),
              _ => _json(<String, Object?>{}),
            };
      }));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<List<int>> open(WidgetTester tester, {http.Response? instead}) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final opened = <int>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AdminPaceScreen(api: api(instead: instead), onAuthFailure: (_) {}, onOpenUser: opened.add),
      ),
    ));
    await settle(tester);
    return opened;
  }

  testWidgets('says in words why somebody is there, and that it is only a suspicion', (tester) async {
    final opened = await open(tester);

    expect(find.textContaining("Bu faqat gumon: server hech kimga chora ko'rmaydi"), findsOneWidget);
    expect(find.textContaining('Yozuvlar 30 kun saqlanadi'), findsOneWidget);
    expect(find.text("Tekshirishga yetarli so'z bo'lgan 6 ta reytingli jangidan 5 tasida sezildi."), findsOneWidget);
    expect(find.textContaining('Juda tez — 5 ta jangda: bir harfga 18–22 ms ketgan.'), findsOneWidget);
    expect(find.textContaining("Bir xil — 4 ta jangda: javob vaqtlari o'z o'rtachasidan atigi 2% chetlashgan."), findsOneWidget);
    // The duels it comes from.
    expect(find.text('#5210'), findsOneWidget);
    expect(find.text('2v2 #5208'), findsOneWidget);
    expect(find.text('sardor_b, dilnoza, bekzod_99'), findsOneWidget);
    expect(find.text('9 / 9'), findsNWidgets(5));
    expect(find.text('TEZ'), findsNWidgets(5));
    expect(find.text('BIR XIL'), findsNWidgets(4));
    expect(find.text('BLOK'), findsOneWidget);

    await tester.tap(find.text('tezkor_uz'));
    expect(opened, [41]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('somebody looked at is taken off, once it is confirmed', (tester) async {
    await open(tester);

    await tester.tap(find.text("Ko'rib chiqildi").first);
    await settle(tester);
    await tester.tap(find.text('Bekor qilish'));
    await settle(tester);
    expect(asked, ['GET /api/admin/pace']);

    await tester.tap(find.text("Ko'rib chiqildi").first);
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, "Ko'rib chiqildi"));
    await settle(tester);

    expect(asked, ['GET /api/admin/pace', 'POST /api/admin/pace/41/review', 'GET /api/admin/pace']);
    expect(find.text('tezkor_uz'), findsNothing);
    expect(find.text('bir_maromda'), findsOneWidget);
    expect(find.text("tezkor_uz: ko'rib chiqildi"), findsOneWidget);
  });

  testWidgets('an empty list and a failed one are told apart', (tester) async {
    listed = [];
    await open(tester);
    expect(find.text("Ko'rib chiqiladigan o'yinchi yo'q"), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await open(tester, instead: _json({'code': 'server_error', 'message': 'Server xatosi'}, 500));
    expect(find.text('Server xatosi'), findsOneWidget);
    expect(find.text('Qayta urinish'), findsOneWidget);
  });

  testWidgets('has its place in the panel', (tester) async {
    addTearDown(() => WBTheme.followPlatform(Brightness.dark));
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    for (final (palette, width) in [(Brightness.dark, 1440.0), (Brightness.light, 1440.0), (Brightness.dark, 1000.0)]) {
      FlutterSecureStorage.setMockInitialValues({'wb_admin_token': 'a-real-token'});
      WBTheme.followPlatform(palette);
      tester.view.physicalSize = Size(width, 900);
      final key = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(
        key: key,
        child: MaterialApp(
          key: UniqueKey(),
          debugShowCheckedModeBanner: false,
          theme: ThemeData(brightness: palette, fontFamily: 'SpaceGrotesk'),
          home: AdminRoot(api: api()),
        ),
      ));
      await settle(tester);

      await tester.tap(find.text('Shubhali tezlik'));
      await settle(tester);

      expect(find.byType(AdminPaceScreen), findsOneWidget);
      expect(find.text('tezkor_uz'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.runAsync(() async {
        final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final name = 'admin-pace-${palette.name}${width < 1200 ? '-narrow' : ''}';
        File('build/screens/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }
  });
}
