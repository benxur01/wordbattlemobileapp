@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:word_battle/api/address_signature.dart';

/// The scripts of `tool/tunnel/` tell every installed app where the server is,
/// and nothing else runs them before the laptop does. Their own tests are bash
/// and need no internet; this only has them run with all the others.
void main() {
  test('the scripts that keep the tunnel open do what they say', () async {
    final run = await Process.run('bash', ['tool/tunnel/test/run.sh']);
    expect(run.exitCode, 0, reason: '${run.stdout}\n${run.stderr}');
  }, timeout: const Timeout(Duration(minutes: 5)));

  // The two ends of the signature are written in different languages, and each
  // has its own tests: this is where they meet.
  test('the app believes what publish.sh has openssl sign, and with that key alone', () async {
    final home = await Directory.systemTemp.createTemp('wb-address');
    addTearDown(() => home.delete(recursive: true));
    final environment = {
      'PATH': Platform.environment['PATH']!,
      'HOME': home.path,
      'GIT_CONFIG_NOSYSTEM': '1',
      'TUNNEL_CONFIG': '${home.path}/none',
      'TUNNEL_STATE': '${home.path}/state',
      'TUNNEL_REPO': '${home.path}/origin.git',
    };
    Future<String> run(String program, List<String> arguments) async {
      final result = await Process.run(program, arguments, environment: environment, includeParentEnvironment: false);
      expect(result.exitCode, 0, reason: '$program $arguments\n${result.stdout}\n${result.stderr}');
      return result.stdout as String;
    }

    await run('git', ['init', '--quiet', '--bare', '${home.path}/origin.git']);
    await run('tool/tunnel/make_address_key.sh', []);
    await run('tool/tunnel/make_address_key.sh', ['${home.path}/wordbattle-keys/spare.pem']);
    final key = File('${home.path}/wordbattle-keys/address-key.pub').readAsStringSync();
    final spare = File('${home.path}/wordbattle-keys/spare.pub').readAsStringSync();

    const address = 'https://some-calm-river.trycloudflare.com';
    await run('tool/tunnel/publish.sh', [address]);
    final file = await run('git', ['--git-dir=${home.path}/origin.git', 'show', 'server-address:server.json']);
    // The app reads no more of the file than this.
    expect(utf8.encode(file).length, lessThan(2048));
    final said = SignedAddress.fromJson(jsonDecode(file))!;

    expect(said.api, address);
    expect(AddressKeys(key).hold(said), isTrue);
    expect(AddressKeys('$spare,$key').hold(said), isTrue);
    expect(AddressKeys(spare).hold(said), isFalse);
    expect(AddressKeys(key).hold(SignedAddress('${address}x', said.t, said.sig)), isFalse);
    expect(AddressKeys(key).hold(SignedAddress(address, said.t + 1, said.sig)), isFalse);
  });
}
