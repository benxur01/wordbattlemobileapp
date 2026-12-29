import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show EventChannel, MethodChannel;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:word_battle/api/api_client.dart';
import 'package:word_battle/api/game_socket.dart';
import 'package:word_battle/app_root.dart';
import 'package:word_battle/widgets/bottom_nav.dart';

import 'socket_lifecycle_test.dart' show FakeChannel;

const me = {'id': 1, 'nickname': 'jasur_07', 'initial': 'J', 'rating': 1284};
const friend = {'id': 2, 'nickname': 'malika_x', 'initial': 'M', 'rating': 1301};
const partner = {'id': 3, 'nickname': 'sardor_b', 'initial': 'S', 'rating': 1240};
const stranger = {'id': 4, 'nickname': 'dilnoza', 'initial': 'D', 'rating': 1270};

/// Answers one REST call: a JSON value for a plain 200, or a whole response.
typedef Route = FutureOr<Object?> Function(http.Request request);

/// The real [AppRoot], under the same Scaffold as in `main.dart`, against a
/// server the test plays: REST is answered from [routes], and the socket is one
/// the test speaks on.
class AppDriver {
  AppDriver(this.tester);

  final WidgetTester tester;

  /// By method and path, `GET /api/friends`. What is not named here gets an
  /// empty list.
  final Map<String, Route> routes = {'GET /api/users/me': (_) => me};

  /// Every socket the app has dialled, oldest first.
  final List<FakeChannel> channels = [];

  FakeChannel get channel => channels.last;

  late MockStreamHandlerEventSink _links;

  /// Starts the app on a phone of [size], its text set to [textScale], with
  /// [stored] kept from an earlier launch, and waits for its lobby — or, with no
  /// [token], its sign-in screen. A tapped [link] is what started it, if given.
  /// With no server that is [up] there is nothing to wait for.
  Future<void> boot({
    Size size = const Size(360, 784),
    double textScale = 1,
    String? token = 'token',
    Map<String, Object> stored = const {},
    String? link,
    bool up = true,
  }) async {
    SharedPreferences.setMockInitialValues({'wb_sound_muted': true, ...stored});
    FlutterSecureStorage.setMockInitialValues({'wb_token': ?token});
    tester.view
      ..devicePixelRatio = _pixels
      ..physicalSize = size * _pixels
      ..padding = const FakeViewPadding(top: statusBar * _pixels)
      ..viewPadding = const FakeViewPadding(top: statusBar * _pixels);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(const MethodChannel('com.llfbandit.app_links/messages'), (_) async => link)
      ..setMockStreamHandler(
        const EventChannel('com.llfbandit.app_links/events'),
        MockStreamHandler.inline(onListen: (_, events) {
          _links = events;
        }),
      );

    final api = ApiClient(httpClient: MockClient(_answer));
    final socket = GameSocket(dial: (token) {
      channels.add(FakeChannel(token));
      return channel;
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          resizeToAvoidBottomInset: false,
          body: AppRoot(api: api, socket: socket),
        ),
      ),
    );
    // The stored token, `/me` and the socket each take a turn of the loop.
    for (var i = 0; up && i < 20 && channels.isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump();
    expect(channels.isEmpty, token == null || !up, reason: 'a stored token signs in and dials');
  }

  static const _pixels = 3.0;
  static const statusBar = 36.0;

  Future<http.Response> _answer(http.Request request) async {
    final route = routes['${request.method} ${request.url.path}'];
    final answer = route == null ? const <Object>[] : await route(request);
    if (answer is http.Response) return answer;
    return http.Response(jsonEncode(answer), 200, headers: {'content-type': 'application/json; charset=utf-8'});
  }

  /// A frame from the server, and the frames of the app that answer it.
  Future<void> receive(String type, [Map<String, Object?> payload = const {}]) async {
    channel.incoming.add(jsonEncode({'type': type, 'payload': payload}));
    await tester.pump();
    await tester.pump();
  }

  /// The server's first frame. With no [state] it is a server from before that
  /// was said; otherwise the fields not given in it are null, as they are sent
  /// for what does not exist.
  Future<void> hello([Map<String, Object?>? state]) => receive('hello', {
        'user': me,
        'onlineCount': 57,
        if (state != null)
          'state': {
            'duelId': null,
            'teamDuelId': null,
            'team': null,
            'queue': null,
            'missedResult': false,
            ...state,
          },
      });

  /// The connection lost, and the one the app makes in its place.
  Future<void> reconnect() async {
    final before = channels.length;
    channel.die();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(channels, hasLength(before + 1));
  }

  /// The account opened on another phone: the server says so, and closes the
  /// connection with a code of its own.
  Future<void> replaced({bool frame = true, bool close = true}) async {
    if (frame) channel.incoming.add(jsonEncode({'type': 'session.replaced', 'payload': <String, Object>{}}));
    if (close) channel.die(4001);
    await tester.pump();
    await tester.pump();
  }

  /// A link tapped somewhere else on the phone.
  Future<void> openLink(String link) async {
    _links.success(link);
    await tester.pump();
    await tester.pump();
  }

  /// The frames the app has sent since it dialled, as `type` alone, and without
  /// the heartbeat: that is not an answer to anything. See [pings].
  List<String> get sent => [
        for (final frame in _frames)
          if (frame['type'] != 'ping') frame['type'] as String,
      ];

  /// What each beat of the heartbeat has said since the app dialled.
  List<Object?> get pings => [
        for (final frame in _frames)
          if (frame['type'] == 'ping') frame['payload'],
      ];

  Iterable<Map<String, dynamic>> get _frames => channel.sent.map((frame) => jsonDecode(frame) as Map<String, dynamic>);

  /// The app sent to the background, or brought back from it.
  Future<void> lifecycle(AppLifecycleState state) async {
    addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
    tester.binding.handleAppLifecycleStateChanged(state);
    await tester.pump();
  }

  Future<void> tap(String label) => _tap(find.text(label));

  /// A tab of the bar along the bottom, whose names are on the screens too.
  Future<void> tab(String label) =>
      _tap(find.descendant(of: find.byType(BottomNav), matching: find.text(label)));

  Future<void> _tap(Finder what) async {
    await tester.tap(what);
    await tester.pump();
    await tester.pump();
  }

  /// The system's back button.
  Future<void> back() async {
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump();
  }

  /// The keyboard, [height] high; none at 0.
  Future<void> keyboard(double height) async {
    tester.view.viewInsets = FakeViewPadding(bottom: height * _pixels);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// Against [friend], or against the bot, which is told by its id alone: a
  /// duel with a person may be unrated as well.
  Future<void> startDuel({bool rated = true, bool bot = false}) => receive('match.found', {
        'duelId': 'duel-1',
        'opponent': bot ? {...friend, 'id': -1, 'nickname': 'Bot'} : friend,
        'rated': rated && !bot,
        'yourTurn': true,
        'needLetter': 'a',
        'turnSeconds': 15,
      });

  Future<void> startTeamDuel() => receive('team_duel.match_found', {
        'duelId': 'team-duel-1',
        'partner': partner,
        'opponentOne': friend,
        'opponentTwo': stranger,
        'seedWord': 'battle',
        'yourTurn': true,
        'turnPlayerId': 1,
        'needLetter': 'e',
        'turnSeconds': 15,
      });

  /// The app owns a periodic ticker; it has to go before the test can finish.
  Future<void> close() => tester.pumpWidget(const SizedBox());
}
