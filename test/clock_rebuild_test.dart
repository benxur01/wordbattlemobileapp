import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:word_battle/api/api_client.dart';
import 'package:word_battle/api/game_socket.dart';
import 'package:word_battle/app_root.dart';
import 'package:word_battle/screens/duel_screen.dart';
import 'package:word_battle/screens/friends_screen.dart';
import 'package:word_battle/screens/invite_screen.dart';
import 'package:word_battle/theme.dart';
import 'package:word_battle/widgets/duel_parts.dart';
import 'package:word_battle/widgets/progress_ring.dart';

import 'socket_lifecycle_test.dart' show FakeChannel;

/// A tick of the clock redraws what shows the time and nothing around it.
///
/// The app root measures time with `DateTime.now()`, which `pump` does not
/// move: [_pass] really waits, then lets the 100ms ticker fire once, and that
/// tick finds the time gone by. A loaded machine can only make more of it pass,
/// so the assertions on a running clock are inequalities or leave most of a
/// second to spare.

const _me = {'id': 1, 'nickname': 'jasur_07', 'initial': 'J', 'rating': 1284};
const _friend = {'id': 2, 'nickname': 'malika_x', 'initial': 'M', 'rating': 1301};

Future<void> _pass(WidgetTester tester, int milliseconds) async {
  sleep(Duration(milliseconds: milliseconds));
  await tester.pump(const Duration(milliseconds: 100));
}

/// The whole app, signed in and on the lobby, with a socket the test speaks on.
Future<FakeChannel> _boot(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({'wb_sound_muted': true});
  FlutterSecureStorage.setMockInitialValues({'wb_token': 'token'});
  tester.view.physicalSize = const Size(1080, 2352);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  FakeChannel? channel;
  final api = ApiClient(
    httpClient: MockClient((request) async =>
        http.Response(jsonEncode(request.url.path == '/api/users/me' ? _me : <Object>[]), 200)),
  );
  await tester.pumpWidget(
    MaterialApp(home: Scaffold(body: AppRoot(api: api, socket: GameSocket(dial: (t) => channel = FakeChannel(t))))),
  );
  // The stored token, `/me` and the socket each take a turn of the loop.
  for (var i = 0; i < 20 && channel == null; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pump();
  expect(channel, isNotNull, reason: 'the app signed in and dialled');
  return channel!;
}

/// A frame from the server, and the one frame of the app that answers it. The
/// tick before it is so that the next one counts from now and not from boot.
Future<void> _receive(WidgetTester tester, FakeChannel channel, String type, Map<String, Object?> payload) async {
  await tester.pump(const Duration(milliseconds: 100));
  channel.incoming.add(jsonEncode({'type': type, 'payload': payload}));
  await tester.pump();
  await tester.pump();
}

Map<String, Object?> _turn({required int timeLeftMs}) => {
      'duelId': 'duel-1',
      'chain': <Object>[],
      'yourTurn': true,
      'needLetter': 'a',
      'timeLeftMs': timeLeftMs,
      'turnSeconds': 15,
    };

Future<void> _startDuel(WidgetTester tester, FakeChannel channel) =>
    _receive(tester, channel, 'match.found', {
      'duelId': 'duel-1',
      'opponent': _friend,
      'yourTurn': true,
      'needLetter': 'a',
      'turnSeconds': 15,
    });

double _ring(WidgetTester tester) => tester
    .widget<ProgressRing>(find.descendant(of: find.byType(DuelHeader), matching: find.byType(ProgressRing)))
    .progress;

/// The colour the seconds inside the ring are written in.
Color? _secondsColour(WidgetTester tester, String seconds) =>
    tester.widget<Text>(find.descendant(of: find.byType(DuelHeader), matching: find.text(seconds))).style?.color;

/// How many times each kind of widget is built while [body] runs.
Future<Map<Type, int>> _builds(Future<void> Function() body) async {
  final counts = <Type, int>{};
  debugOnRebuildDirtyWidget = (element, _) {
    counts.update(element.widget.runtimeType, (n) => n + 1, ifAbsent: () => 1);
  };
  try {
    await body();
  } finally {
    debugOnRebuildDirtyWidget = null;
  }
  return counts;
}

/// The app owns a periodic ticker; unmount it so the test can finish.
Future<void> _close(WidgetTester tester) => tester.pumpWidget(const SizedBox());

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    Future<ByteData> font(String file) async =>
        ByteData.view(Uint8List.fromList(await File('assets/fonts/$file').readAsBytes()).buffer);
    await (FontLoader('SpaceGrotesk')..addFont(font('SpaceGrotesk-VariableFont_wght.ttf'))).load();
    final mono = FontLoader('JetBrainsMono');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      mono.addFont(font('JetBrainsMono-$weight.ttf'));
    }
    await mono.load();
  });

  testWidgets('ticks move the duel clock without rebuilding the board', (tester) async {
    final channel = await _boot(tester);
    await _startDuel(tester, channel);
    final before = _ring(tester);

    final seen = <double>[];
    final builds = await _builds(() async {
      for (var i = 0; i < 5; i++) {
        await _pass(tester, 120);
        seen.add(_ring(tester));
      }
    });

    expect(seen.first, lessThan(before));
    for (var i = 1; i < seen.length; i++) {
      expect(seen[i], lessThan(seen[i - 1]), reason: 'every tick moves the ring');
    }
    expect(builds[ProgressRing], greaterThanOrEqualTo(5));
    expect(builds[AppRoot], isNull);
    expect(builds[DuelScreen], isNull);
    expect(builds[DuelHeader], isNull);
    expect(builds[DuelPlayer], isNull);
    await _close(tester);
  });

  testWidgets('ticks count an invite down without rebuilding the screen', (tester) async {
    final channel = await _boot(tester);
    await _receive(tester, channel, 'invite.sent', {'inviteId': 'i1', 'to': _friend, 'expiresInSeconds': 12});
    expect(find.text('0:12'), findsOneWidget);

    final builds = await _builds(() async {
      for (var i = 0; i < 5; i++) {
        await _pass(tester, 240);
      }
    });

    expect(find.text('0:12'), findsNothing);
    expect(find.textContaining(RegExp(r'^0:\d\d$')), findsOneWidget);
    expect(builds[AppRoot], isNull);
    expect(builds[InviteScreen], isNull);
    await _close(tester);
  });

  testWidgets('a new turn shows its own time on the first frame', (tester) async {
    final channel = await _boot(tester);
    await _startDuel(tester, channel);
    await _pass(tester, 1100);
    expect(find.text('15'), findsNothing);

    // Delivered and drawn without time moving, so no tick can have helped.
    channel.incoming.add(jsonEncode({'type': 'duel.update', 'payload': _turn(timeLeftMs: 15000)}));
    await tester.pump();
    await tester.pump();

    expect(find.text('15'), findsOneWidget);
    expect(_ring(tester), 1.0);
    await _close(tester);
  });

  testWidgets('the header turns red at five seconds and back on a new turn', (tester) async {
    final channel = await _boot(tester);
    await _startDuel(tester, channel);
    await _receive(tester, channel, 'duel.update', _turn(timeLeftMs: 5900));
    expect(_secondsColour(tester, '06'), isNot(WBTone.red.text));

    // The crossing is made by a tick, not by a frame.
    await _pass(tester, 1000);
    expect(_secondsColour(tester, '05'), WBTone.red.text);

    await _receive(tester, channel, 'duel.update', _turn(timeLeftMs: 15000));
    expect(_secondsColour(tester, '15'), isNot(WBTone.red.text));
    await _close(tester);
  });

  testWidgets('an invite that runs out leaves the screen', (tester) async {
    final channel = await _boot(tester);
    await _receive(tester, channel, 'invite.sent', {'inviteId': 'i1', 'to': _friend, 'expiresInSeconds': 1});
    expect(find.byType(InviteScreen), findsOneWidget);

    await _pass(tester, 1100);
    await tester.pump();

    expect(find.byType(InviteScreen), findsNothing);
    expect(find.byType(FriendsScreen), findsOneWidget);
    await _close(tester);
  });
}
