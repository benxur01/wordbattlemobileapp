import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:word_battle/api/api_client.dart';
import 'package:word_battle/api/api_config.dart';
import 'package:word_battle/api/api_exception.dart';
import 'package:word_battle/api/game_socket.dart';
import 'package:word_battle/api/server_address.dart';
import 'package:word_battle/app_root.dart';
import 'package:word_battle/screens/lobby_screen.dart';

import 'address_signer.dart';
import 'socket_lifecycle_test.dart' show FakeChannel;

/// The server moves, and the app goes after it.
///
/// Until there is a domain the server is behind a tunnel whose address lasts as
/// long as the tunnel does. Compiled into the app, it broke every installed copy
/// each time the laptop had slept. Now a small public file says where the server
/// is, and what is held here is that the app follows it — and that it follows
/// nothing else, since whoever it follows is sent the players' passwords. The
/// file is as public to write as the repository it lies in, so it is the owner's
/// signature that counts, and `address_signature_test.dart` is about that alone.

const _compiled = 'https://first-old-words.trycloudflare.com';
const _a = 'https://some-calm-river.trycloudflare.com';
const _b = 'https://other-loud-hill.trycloudflare.com';
const _file = 'https://files.example.org/o/r/server-address/server.json';

const _me = {'id': 1, 'nickname': 'jasur_07', 'initial': 'J', 'rating': 1284};

/// Everything the app can reach: the server, at whichever address it is alive,
/// and the file.
class _Net {
  /// Where the server answers. Anywhere else there is only the dead tunnel.
  Set<String> alive = {};

  /// What stands in for the server at a dead address: Cloudflare's error page,
  /// or an exception for a name that is not there at all.
  Object dead = http.Response('error code: 1033', 530);

  /// The server's own answer.
  http.Response Function(http.Request request) answer =
      (request) => _json(request.url.path == '/api/users/me' ? _me : const <Object>[]);

  /// What the file holds, or the whole answer to a request for it. Null is a
  /// phone that cannot get at it.
  Object? file;

  /// How long the file takes to come.
  Duration fileDelay = Duration.zero;

  final List<http.Request> asked = [];
  final List<http.BaseRequest> looks = [];

  http.Client get server => MockClient((request) async {
        asked.add(request);
        if (alive.contains(request.url.origin)) return answer(request);
        final dead = this.dead;
        return dead is http.Response ? dead : throw dead;
      });

  http.Client get files => MockClient((request) async {
        looks.add(request);
        if (fileDelay > Duration.zero) await Future<void>.delayed(fileDelay);
        final file = this.file;
        if (file == null) throw const SocketException('no route');
        return file is http.Response ? file : http.Response(file is String ? file : jsonEncode(file), 200);
      });

  List<String> get askedAt => [for (final request in asked) request.url.origin];
}

http.Response _json(Object? body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json; charset=utf-8'});

ServerAddress _follow(_Net net, {String source = _file, String compiled = _compiled, String? keys}) {
  final before = ServerAddress.instance;
  final address = ServerAddress(
    source: source,
    compiled: compiled,
    keys: keys ?? ownKey.modulus,
    client: () => net.files,
  );
  ServerAddress.instance = address;
  addTearDown(() => ServerAddress.instance = before);
  return address;
}

/// [api] as an earlier launch has left it on the phone.
String _kept(String api, {AddressSigner? by, int? t}) => jsonEncode((by ?? ownKey).says(api, t: t));

/// The address the next launch will start from.
Future<String?> _stored() async {
  final kept = (await SharedPreferences.getInstance()).getString(ServerAddress.prefsKey);
  return kept == null ? null : (jsonDecode(kept) as Map<String, dynamic>)['api'] as String;
}

Future<Object?> _failure(Future<Object?> call) async {
  try {
    await call;
    return null;
  } catch (e) {
    return e;
  }
}

/// The app on a phone with a session, and every address its socket has dialled.
class _Phone {
  _Phone(this.tester, this.net);

  final WidgetTester tester;
  final _Net net;
  final List<FakeChannel> channels = [];
  final List<Uri> dialled = [];

  Future<void> start({String? remembered}) async {
    SharedPreferences.setMockInitialValues({
      'wb_sound_muted': true,
      if (remembered != null) ServerAddress.prefsKey: _kept(remembered, t: 1),
    });
    FlutterSecureStorage.setMockInitialValues({'wb_token': 'token'});
    tester.view.physicalSize = const Size(1080, 2352);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AppRoot(
          api: ApiClient(httpClient: net.server),
          socket: GameSocket(dial: (token) {
            dialled.add(ApiConfig.socket());
            channels.add(FakeChannel(token));
            // A dead tunnel refuses the handshake.
            if (!net.alive.contains(ApiConfig.baseUrl)) channels.last.die();
            return channels.last;
          }),
        ),
      ),
    ));
    await settle();
  }

  Future<void> settle() async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// The server's first frame on the socket there is now.
  Future<void> hello() async {
    channels.last.incoming.add(jsonEncode({
      'type': 'hello',
      'payload': {'user': _me, 'onlineCount': 3},
    }));
    await settle();
  }

  Future<void> wait(Duration time) async {
    for (var gone = Duration.zero; gone < time; gone += const Duration(seconds: 1)) {
      await tester.pump(const Duration(seconds: 1));
    }
    await settle();
  }

  /// The ticker of the app and the timers of the address both have to go before
  /// the test can finish.
  Future<void> close(ServerAddress address) async {
    await tester.pumpWidget(const SizedBox());
    address.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('without the define', () {
    test('the address is WB_API, and there is nothing to look at', () async {
      expect(ServerAddress.instance.enabled, isFalse);
      expect(ApiConfig.baseUrl, ApiConfig.compiledUrl);
      expect(ApiConfig.linkHost, 'wordbattle.example.uz');
    });

    test('a dead server is asked once, and nothing else is', () async {
      SharedPreferences.setMockInitialValues({ServerAddress.prefsKey: _kept(_a)});
      final net = _Net()..file = ownKey.says(_b);
      final address = _follow(net, source: '');
      final api = ApiClient(httpClient: net.server)..token = 'token';

      final failure = await _failure(api.me());

      expect(failure, isA<ApiException>().having((e) => e.statusCode, 'statusCode', 530));
      expect(net.askedAt, [_compiled], reason: 'not even what an earlier build remembered');
      expect(net.looks, isEmpty);
      address.dispose();
    });

    test('nor is a file that is not on https', () {
      expect(ServerAddress(source: 'http://files.example.org/server.json', keys: ownKey.modulus).enabled, isFalse);
    });
  });

  group('at launch', () {
    test('with nothing remembered the first request waits for the file', () async {
      final net = _Net()
        ..alive = {_a}
        ..file = ownKey.says(_a);
      final address = _follow(net);
      final api = ApiClient(httpClient: net.server)..token = 'token';

      await api.me();

      expect(net.askedAt, [_a]);
      expect(await _stored(), _a, reason: 'the server has answered there');
      address.dispose();
    });

    testWidgets('but not for long: then it is WB_API', (tester) async {
      final net = _Net()
        ..alive = {_compiled}
        ..file = ownKey.says(_a)
        ..fileDelay = const Duration(minutes: 1);
      final address = _follow(net);
      final api = ApiClient(httpClient: net.server)..token = 'token';

      final answer = api.me();
      await tester.pump(ServerAddress.firstWait - const Duration(milliseconds: 100));
      expect(net.asked, isEmpty);
      await tester.pump(const Duration(milliseconds: 200));
      await answer;

      expect(net.askedAt, [_compiled]);
      expect(await _stored(), isNull, reason: 'WB_API is in the build already');
      await tester.pump(const Duration(minutes: 1));
      address.dispose();
    });

    testWidgets('with one remembered nothing waits', (tester) async {
      SharedPreferences.setMockInitialValues({ServerAddress.prefsKey: _kept(_a)});
      final net = _Net()
        ..alive = {_a}
        ..fileDelay = const Duration(seconds: 4);
      final address = _follow(net);
      final api = ApiClient(httpClient: net.server)..token = 'token';

      final answer = api.me();
      await tester.pump();
      await tester.pump();
      await answer;

      expect(net.askedAt, [_a]);
      expect(net.looks, hasLength(1), reason: 'the file is read all the same');
      await tester.pump(const Duration(seconds: 5));
      address.dispose();
    });

    test('one remembered under other rules is not gone back to', () async {
      SharedPreferences.setMockInitialValues({ServerAddress.prefsKey: _kept('https://evil.example.com')});
      final net = _Net()..alive = {_compiled};
      final address = _follow(net);

      await (ApiClient(httpClient: net.server)..token = 'token').me();

      expect(net.askedAt, [_compiled]);
      address.dispose();
    });

    test('an address nobody has answered at is not remembered', () async {
      final net = _Net()..file = ownKey.says(_a);
      final address = _follow(net);

      await _failure((ApiClient(httpClient: net.server)..token = 'token').me());

      expect(ApiConfig.baseUrl, _a);
      expect(await _stored(), isNull);
      address.dispose();
    });
  });

  test('a tunnel is left for a hosting that has a name of its own', () async {
    SharedPreferences.setMockInitialValues({ServerAddress.prefsKey: _kept(_a, t: 1)});
    const lasting = 'https://wordbattle-x1y2.onrender.com';
    final net = _Net()
      ..alive = {lasting}
      ..file = ownKey.says(lasting);
    final address = _follow(net);

    expect(await _failure((ApiClient(httpClient: net.server)..token = 'token').me()), isNull);

    expect(ApiConfig.baseUrl, lasting);
    expect(await _stored(), lasting);
    address.dispose();
  });

  group('the file is ignored when it says', () {
    // Each is signed as it should be and later than what is remembered, so that
    // what it says is the one thing wrong with it.
    final long = 'a' * 70;
    final cases = <String, Object?>{
      'http': ownKey.says('http://some-calm-river.trycloudflare.com'),
      'a foreign host': ownKey.says('https://evil.example.com'),
      'a host that only ends alike': ownKey.says('https://eviltrycloudflare.com'),
      'a host that only begins alike': ownKey.says('https://x.trycloudflare.com.evil.com'),
      "a hosting's name that only ends alike": ownKey.says('https://evilonrender.com'),
      'the bare domain': ownKey.says('https://trycloudflare.com'),
      'a user name': ownKey.says('https://user:pw@x.trycloudflare.com'),
      'a host as a user name': ownKey.says('https://x.trycloudflare.com@evil.com'),
      'a port': ownKey.says('https://x.trycloudflare.com:8443'),
      'even the usual port': ownKey.says('https://x.trycloudflare.com:443'),
      'a path': ownKey.says('https://x.trycloudflare.com/api'),
      'a query': ownKey.says('https://x.trycloudflare.com?a=b'),
      'a fragment': ownKey.says('https://evil.com#.trycloudflare.com'),
      'a backslash': ownKey.says(r'https://evil.com\.trycloudflare.com'),
      'an escape': ownKey.says('https://evil.com%2f.trycloudflare.com'),
      'a new line': ownKey.says('$_b\n'),
      'a letter that looks like another': ownKey.says('https://х.trycloudflare.com'),
      'an empty label': ownKey.says('https://.trycloudflare.com'),
      'an endless label': ownKey.says('https://$long.trycloudflare.com'),
      'no text': ownKey.says(7),
      'nothing': <String, Object?>{},
      'a list': [_b],
      'no JSON': '<html>$_b</html>',
      'an error': http.Response(jsonEncode(ownKey.says(_b)), 404),
      'a redirect': http.Response(jsonEncode(ownKey.says(_b)), 302, headers: {'location': _file}),
      'far too much': jsonEncode({'pad': 'x' * 5000, ...ownKey.says(_b)}),
      'the host of the file': ownKey.says('https://files.example.org'),
    };
    for (final MapEntry(key: name, value: file) in cases.entries) {
      test(name, () async {
        SharedPreferences.setMockInitialValues({ServerAddress.prefsKey: _kept(_a, t: 1)});
        final net = _Net()..file = file;
        final address = _follow(net);

        final failure = await _failure((ApiClient(httpClient: net.server)..token = 'token').me());

        expect(failure, isA<ApiException>());
        expect(net.looks, isNotEmpty);
        expect(ApiConfig.baseUrl, _a, reason: 'the address in use stays');
        expect(net.askedAt.toSet(), {_a});
        address.dispose();
      });
    }

    test('and none of that is because the file is never followed', () async {
      SharedPreferences.setMockInitialValues({ServerAddress.prefsKey: _kept(_a, t: 1)});
      final net = _Net()..file = ownKey.says(_b);
      final address = _follow(net);
      await _failure((ApiClient(httpClient: net.server)..token = 'token').me());
      expect(ApiConfig.baseUrl, _b);
      address.dispose();
    });

    test('the host in WB_API is good without being on the list, and the list can be another', () {
      final own = ServerAddress(source: _file, compiled: 'https://wordbattle.uz');
      expect(own.accept('https://wordbattle.uz'), 'https://wordbattle.uz');
      expect(own.accept('https://api.wordbattle.uz'), isNull);
      final other = ServerAddress(source: _file, hosts: ' tunnel.example.net , ', compiled: 'http://localhost:8080');
      expect(other.accept('https://x.tunnel.example.net'), 'https://x.tunnel.example.net');
      expect(other.accept(_a), isNull);
      expect(other.accept('https://localhost'), isNull);
    });

    test('the file is never sent through a redirect, and never told the token', () async {
      final net = _Net()
        ..alive = {_a}
        ..file = ownKey.says(_a);
      final address = _follow(net);

      await (ApiClient(httpClient: net.server)..token = 'token').me();

      expect(net.asked.single.headers['Authorization'], 'Bearer token');
      expect(net.looks.single.url, Uri.parse(_file));
      expect(net.looks.single.followRedirects, isFalse);
      expect(net.looks.single.headers.keys.map((name) => name.toLowerCase()), isNot(contains('authorization')));
      expect('${net.looks.single.url}${net.looks.single.headers}', isNot(contains('token')));
      address.dispose();
    });
  });

  group('only the owner is followed:', () {
    /// The app at [_a], which it remembers from time 1000, after it has read
    /// [file]. True when it has gone on to [_b].
    Future<bool> follows(Object? file, {String? keys}) async {
      SharedPreferences.setMockInitialValues({ServerAddress.prefsKey: _kept(_a, t: 1000)});
      final net = _Net()..file = file;
      final address = _follow(net, keys: keys);
      await _failure((ApiClient(httpClient: net.server)..token = 'token').me());
      expect(net.looks, isNotEmpty);
      final now = ApiConfig.baseUrl;
      expect(now, anyOf(_a, _b));
      address.dispose();
      return now == _b;
    }

    final good = ownKey.says(_b, t: 2000);

    test('what they have signed is', () async => expect(await follows(good), isTrue));

    for (final MapEntry(key: name, value: file) in <String, Object?>{
      'no signature': {'api': _b},
      'a time but no signature': {'api': _b, 't': 2000},
      'an empty signature': {...good, 'sig': ''},
      'a signature that is no text': {...good, 'sig': 7},
      "a stranger's signature": spareKey.says(_b, t: 2000),
      'the signature of another address': {...ownKey.says(_a, t: 2000), 'api': _b},
      'a later time than was signed': {...good, 't': 2001},
      'a time in text': {...good, 't': '2000'},
      'a time with a fraction': '{"api": "$_b", "t": 2000.0, "sig": "${good['sig']}"}',
      'no time': {'api': _b, 'sig': good['sig']},
      'a time of nothing': ownKey.says(_b, t: 0),
      'a time before the last': ownKey.says(_b, t: 999),
      'the very time of the last': ownKey.says(_b, t: 1000),
    }.entries) {
      test('$name will not do', () async => expect(await follows(file), isFalse));
    }

    test('the spare key is as good, once the build has been given it', () async {
      final file = spareKey.says(_b, t: 2000);
      expect(await follows(file, keys: '${ownKey.modulus},${spareKey.modulus}'), isTrue);
      expect(await follows(file, keys: ' ${ownKey.modulus} , ${spareKey.modulus},'), isTrue);
      expect(await follows(good, keys: '${ownKey.modulus},${spareKey.modulus}'), isTrue);
    });

    test('the clock of the phone is not asked', () async {
      expect(await follows(ownKey.says(_b, t: 1001)), isTrue, reason: 'half a century ago');
      expect(await follows(ownKey.says(_b, t: 99999999999)), isTrue, reason: 'three thousand years from now');
    });

    for (final (name, keys) in [('no key', ''), ('what is no key', 'C41F'), ('a short key', 'c' * 512)]) {
      test('a build with $name is one without the file', () async {
        SharedPreferences.setMockInitialValues({ServerAddress.prefsKey: _kept(_a)});
        final said = <String?>[];
        final print = debugPrint;
        debugPrint = (message, {wrapWidth}) => said.add(message);
        final net = _Net()..file = good;
        final address = _follow(net, keys: keys);

        await address.ready();
        await address.ready();
        await _failure((ApiClient(httpClient: net.server)..token = 'token').me());
        debugPrint = print;

        expect(address.enabled, isFalse);
        expect(net.looks, isEmpty);
        expect(net.askedAt, [_compiled]);
        expect(said.single, contains('WB_ADDRESS_KEYS'), reason: 'and a debug build says why');
        address.dispose();
      });
    }

    test('an older address is refused after a restart too, though nobody ever answered at the later', () async {
      SharedPreferences.setMockInitialValues({ServerAddress.prefsKey: _kept(_a, t: 1000)});
      final net = _Net()..file = ownKey.says('https://a-third-one.trycloudflare.com', t: 3000);
      var address = _follow(net);
      await _failure((ApiClient(httpClient: net.server)..token = 'token').me());
      expect(ApiConfig.baseUrl, 'https://a-third-one.trycloudflare.com');
      expect(await _stored(), _a);
      address.dispose();

      net.file = ownKey.says(_b, t: 2000);
      address = _follow(net);
      await _failure((ApiClient(httpClient: net.server)..token = 'token').me());
      expect(ApiConfig.baseUrl, _a);
      address.dispose();
    });

    test('the same file again is no news, and no reason to refuse it', () async {
      final file = ownKey.says(_b, t: 2000);
      SharedPreferences.setMockInitialValues({
        ServerAddress.prefsKey: _kept(_a, t: 1000),
        ServerAddress.latestKey: jsonEncode(file),
      });
      final net = _Net()..file = file;
      final address = _follow(net);
      await _failure((ApiClient(httpClient: net.server)..token = 'token').me());
      expect(ApiConfig.baseUrl, _b);
      address.dispose();
    });
  });

  group('what is remembered is looked at as closely:', () {
    final good = ownKey.says(_a, t: 1000);

    /// Where the first request of an app goes that finds [kept] on the phone
    /// and cannot get at the file.
    Future<String> startsAt(String kept) async {
      SharedPreferences.setMockInitialValues({ServerAddress.prefsKey: kept});
      final net = _Net();
      final address = _follow(net);
      await _failure((ApiClient(httpClient: net.server)..token = 'token').me());
      address.dispose();
      return net.askedAt.first;
    }

    test('as it was written it is gone back to', () async => expect(await startsAt(jsonEncode(good)), _a));

    for (final MapEntry(key: name, value: kept) in {
      'the bare address of an earlier version': _a,
      'another address': jsonEncode({...good, 'api': _b}),
      'another time': jsonEncode({...good, 't': 2000}),
      'no signature': jsonEncode({'api': _a, 't': 1000}),
      "a stranger's signature": jsonEncode(spareKey.says(_a, t: 1000)),
      'something else altogether': '[]',
      'half of it': jsonEncode(good).substring(0, 300),
    }.entries) {
      test('$name is not', () async => expect(await startsAt(kept), _compiled));
    }

    test('nor does a made-up time keep the app from what is signed', () async {
      SharedPreferences.setMockInitialValues({
        ServerAddress.latestKey: jsonEncode({...good, 't': 99999999999}),
      });
      final net = _Net()..file = ownKey.says(_b, t: 2000);
      final address = _follow(net);
      await _failure((ApiClient(httpClient: net.server)..token = 'token').me());
      expect(ApiConfig.baseUrl, _b);
      address.dispose();
    });
  });

  group('a request', () {
    /// Signed in and working at [_a], which the file names as well. The pause
    /// after the look at launch is over.
    Future<(ServerAddress, ApiClient, _Net)> working(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({ServerAddress.prefsKey: _kept(_a)});
      final net = _Net()
        ..alive = {_a}
        ..file = ownKey.says(_a);
      final address = _follow(net);
      final api = ApiClient(httpClient: net.server)..token = 'token';
      final first = api.me();
      await tester.pump();
      await tester.pump();
      await first;
      await tester.pump(ServerAddress.spacing);
      net.asked.clear();
      net.looks.clear();
      return (address, api, net);
    }

    for (final (name, dead) in [
      ("Cloudflare's 530", http.Response('error code: 1033', 530)),
      ("Cloudflare's 502", http.Response('<html>502 Bad Gateway</html>', 502)),
      ('a name that is gone', const SocketException('Failed host lookup')),
    ]) {
      testWidgets('that only reads is made again where the server is now: $name', (tester) async {
        final (address, api, net) = await working(tester);
        net
          ..alive = {_b}
          ..file = ownKey.says(_b)
          ..dead = dead;

        final answer = _failure(api.me());
        await tester.pump();
        await tester.pump();

        expect(await answer, isNull);
        expect(net.askedAt, [_a, _b]);
        expect(net.asked.last.headers['Authorization'], 'Bearer token');
        expect(await _stored(), _b);
        expect(ApiConfig.socket(), Uri.parse('wss://other-loud-hill.trycloudflare.com/ws'));
        expect(ApiConfig.termsUrl, Uri.parse('$_b/terms'));
        expect(ApiConfig.privacyPolicyUrl, Uri.parse('$_b/privacy'));
        expect(ApiConfig.tournamentLink(5), '$_b/t/5');
        address.dispose();
      });
    }

    testWidgets('that writes is not, and the next one goes to the new address', (tester) async {
      final (address, api, net) = await working(tester);
      net
        ..alive = {_b}
        ..file = ownKey.says(_b);

      final failure = _failure(api.loginDev('jasur'));
      await tester.pump();
      await tester.pump();

      expect(await failure, isA<ApiException>().having((e) => e.code, 'code', 'network'));
      expect([for (final request in net.asked) '${request.method} ${request.url.origin}'], ['POST $_a']);
      expect(ApiConfig.baseUrl, _b);
      address.dispose();
    });

    testWidgets('the live server refuses is no reason to look', (tester) async {
      final (address, api, net) = await working(tester);
      net.file = ownKey.says(_b);
      for (final status in [400, 401, 404, 429, 500, 502, 503]) {
        net.answer = (_) => _json({'code': 'some_code', 'message': 'Xato'}, status);
        final failure = _failure(api.me());
        await tester.pump();
        expect(await failure, isA<ApiException>().having((e) => e.statusCode, 'statusCode', status));
      }
      await tester.pump(const Duration(minutes: 10));
      expect(net.looks, isEmpty);
      expect(ApiConfig.baseUrl, _a);
      address.dispose();
    });

    testWidgets('and another make one look between them, and the looks grow rarer', (tester) async {
      final (address, api, net) = await working(tester);
      net.alive = {};
      final at = <int>[];
      for (var second = 0; second < 600; second++) {
        final before = net.looks.length;
        unawaited(_failure(api.me()));
        unawaited(_failure(api.friends()));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(net.looks.length - before, lessThan(2));
        if (net.looks.length > before) at.add(second);
      }
      final pauses = [for (var i = 1; i < at.length; i++) at[i] - at[i - 1]];
      expect(pauses.first, inInclusiveRange(44, 46));
      expect(pauses.last, inInclusiveRange(119, 121));
      expect(at.length, lessThan(9));
      address.dispose();
    });
  });

  group('the app', () {
    testWidgets('comes back by itself when the tunnel is opened again mid-session', (tester) async {
      final net = _Net()
        ..alive = {_a}
        ..file = ownKey.says(_a);
      final address = _follow(net);
      final phone = _Phone(tester, net);
      await phone.start(remembered: _a);
      await phone.hello();
      expect(phone.dialled.single.host, Uri.parse(_a).host);
      await phone.wait(const Duration(minutes: 2));

      // The tunnel dies. The file does not know yet.
      net.alive = {};
      phone.channels.last.die();
      await phone.settle();
      expect(find.text('Aloqa uzildi — qayta ulanmoqda…'), findsOneWidget);
      await phone.wait(const Duration(seconds: 20));
      expect(phone.dialled.map((uri) => uri.host).toSet(), {Uri.parse(_a).host});

      net
        ..alive = {_b}
        ..file = ownKey.says(_b);
      for (var second = 0; second < 120 && ApiConfig.baseUrl != _b; second++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await phone.settle();

      // At once, and not after the quarter of a minute the socket was waiting.
      expect(phone.dialled.last, Uri.parse('wss://other-loud-hill.trycloudflare.com/ws'));
      expect(phone.channels.last.token, 'token', reason: 'the same session, not a new sign-in');
      final dials = phone.channels.length;
      await phone.hello();
      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(find.text('Aloqa uzildi — qayta ulanmoqda…'), findsNothing);
      await phone.wait(const Duration(minutes: 1));
      expect(phone.channels, hasLength(dials), reason: 'and there it stays');
      await phone.close(address);
    });

    testWidgets('leaves a socket that works alone when the file names another address', (tester) async {
      final net = _Net()
        ..alive = {_a, _b}
        ..file = ownKey.says(_b)
        ..fileDelay = const Duration(seconds: 2);
      final address = _follow(net);
      final phone = _Phone(tester, net);
      await phone.start(remembered: _a);
      await phone.hello();

      await phone.wait(const Duration(seconds: 5));

      expect(ApiConfig.baseUrl, _b);
      expect(phone.channels, hasLength(1), reason: 'there may be a duel on it');
      expect(phone.channels.single.closed, isFalse);
      await phone.close(address);
    });

    testWidgets('opened with no server anywhere goes in once there is one', (tester) async {
      final net = _Net()..file = ownKey.says(_a);
      final address = _follow(net);
      final phone = _Phone(tester, net);
      await phone.start(remembered: _a);
      expect(find.text('Qayta urinish'), findsOneWidget);
      expect(phone.channels, isEmpty);

      net
        ..alive = {_b}
        ..file = ownKey.says(_b);
      await phone.wait(const Duration(minutes: 2));

      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(phone.dialled.single.host, Uri.parse(_b).host);
      await phone.close(address);
    });

    testWidgets('looks for nobody while it is away, and at once on coming back', (tester) async {
      final net = _Net()..file = ownKey.says(_a);
      final address = _follow(net);
      final phone = _Phone(tester, net);
      await phone.start(remembered: _a);
      addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      net
        ..alive = {_b}
        ..file = ownKey.says(_b);
      final looks = net.looks.length;
      await phone.wait(const Duration(minutes: 5));
      expect(net.looks, hasLength(looks));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await phone.settle();

      expect(net.looks, hasLength(looks + 1));
      expect(find.byType(LobbyScreen), findsOneWidget);
      await phone.close(address);
    });
  });

  group('a move', () {
    (GameSocket, List<FakeChannel>) socketWithFakes() {
      final opened = <FakeChannel>[];
      return (
        GameSocket(dial: (token) {
          opened.add(FakeChannel(token));
          return opened.last;
        }),
        opened,
      );
    }

    test('replaces a socket the old address has not answered', () async {
      final (socket, opened) = socketWithFakes();
      socket.connect('token');
      socket.redial();
      expect(opened, hasLength(2));
      expect(opened.first.closed, isTrue);
      expect(opened.last.token, 'token');
      await pumpEventQueue();
      expect(socket.isConnected, isTrue, reason: 'the end of the first is not the end of the second');
      await socket.dispose();
    });

    test('dials nothing before a login, after a logout or for another device', () async {
      final (socket, opened) = socketWithFakes();
      socket.redial();
      expect(opened, isEmpty);
      socket.connect('token');
      await socket.disconnect();
      socket.redial();
      expect(opened, hasLength(1));
      socket.connect('token');
      opened.last.die(4001);
      await pumpEventQueue();
      socket.redial();
      expect(opened, hasLength(2));
      await socket.dispose();
    });
  });
}
