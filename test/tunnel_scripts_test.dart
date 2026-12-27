@TestOn('linux')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The scripts of `tool/tunnel/` tell every installed app where the server is,
/// and nothing else runs them before the laptop does. Their own tests are bash
/// and need no internet; this only has them run with all the others.
void main() {
  test('the scripts that keep the tunnel open do what they say', () async {
    final run = await Process.run('bash', ['tool/tunnel/test/run.sh']);
    expect(run.exitCode, 0, reason: '${run.stdout}\n${run.stderr}');
  }, timeout: const Timeout(Duration(minutes: 5)));
}
