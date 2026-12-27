import 'package:flutter_test/flutter_test.dart';

import 'package:word_battle/api/address_signature.dart';

import 'address_signer.dart';

/// The signature on the server's address, checked by our own few lines of
/// arithmetic. They have to say yes to what openssl signs — see
/// `tunnel_scripts_test.dart` — and are held here to saying no to everything
/// else, the badly made blocks other readers have fallen for in particular.

const _api = 'https://some-calm-river.trycloudflare.com';
const _t = 1700000000;
const _text = 'wb-address-v1\n$_api\n$_t\n';

bool _holds(String sig, {String? keys, String api = _api, int t = _t}) =>
    AddressKeys(keys ?? ownKey.modulus).hold(SignedAddress(api, t, sig));

void main() {
  final good = ownKey.sign(_text);
  final block = AddressSigner.block(_text);

  test('a good one holds, for its key alone', () {
    expect(_holds(good), isTrue);
    expect(_holds(good, keys: spareKey.modulus), isFalse);
    expect(_holds(good, keys: '${spareKey.modulus},${ownKey.modulus}'), isTrue);
    expect(_holds(good, keys: ''), isFalse);
  });

  test('for what was signed alone', () {
    expect(_holds(good, api: '${_api}x'), isFalse);
    expect(_holds(good, t: _t + 1), isFalse);
    expect(_holds(good, t: _t - 1), isFalse);
    // The same letters, divided otherwise.
    expect(_holds(good, api: '$_api\n1', t: 700000000), isFalse);
  });

  group('the block is compared whole:', () {
    final hash = block.substring(768 - 102);

    test('the helper makes the right one', () {
      expect(block, startsWith('0001ffffffff'));
      expect(block, hasLength(768));
      expect(_holds(ownKey.signBlock(block)), isTrue);
    });

    for (final MapEntry(key: name, value: bad) in {
      // Bleichenbacher's: little padding, the hash, and the rest to play with.
      'garbage after the hash': '0001${'ff' * 8}00$hash${'a5' * (384 - 62)}',
      'one byte after the hash': '0001${'ff' * (384 - 55)}00${hash}00',
      'padding that is not all ff': '0001fe${block.substring(6)}',
      'padding that ends early': '0001${'ff' * 100}00${'00' * (384 - 154)}$hash',
      'the block type for encryption': '0002${block.substring(4)}',
      'no block type': '0000${block.substring(4)}',
      'another hash function': block.replaceFirst('0d060960864801650304020105000420', '0d060960864801650304020305000420'),
      'the hash with no name to it': '0001${'ff' * (384 - 35)}00${hash.substring(38)}',
      'the parameters left out':
          '0001${'ff' * (384 - 52)}00302f300b0609608648016503040201' '0420${hash.substring(38)}',
      'the hash of something else': AddressSigner.block('$_text '),
    }.entries) {
      test(name, () {
        expect(bad, hasLength(768));
        expect(_holds(ownKey.signBlock(bad)), isFalse);
      });
    }
  });

  group('the signature is of one form:', () {
    for (final MapEntry(key: name, value: sig) in {
      'nothing': '',
      'a byte short': good.substring(0, 508),
      'a letter short': good.substring(0, 511),
      'four letters over': '${good}AAAA',
      'zeros in front': 'AAAA$good',
      'padded': '${good.substring(0, 511)}=',
      'with a new line': '$good\n',
      'with a space': '${good.substring(0, 511)} ',
      'nought': 'A' * 512,
      'one': '${'A' * 511}B',
      'all ones': '/' * 512,
      'one letter changed': '${good[0] == 'A' ? 'B' : 'A'}${good.substring(1)}',
    }.entries) {
      test(name, () => expect(_holds(sig), isFalse));
    }

    test('and is below the modulus', () {
      // Only some fit in 384 bytes with the modulus on top; one of these does.
      final (t, more) = [
        for (var t = _t; t < _t + 60; t++) (t, ownKey.shifted(ownKey.sign('wb-address-v1\n$_api\n$t\n'))),
      ].firstWhere((made) => made.$2 != null);
      expect(_holds(ownKey.sign('wb-address-v1\n$_api\n$t\n'), t: t), isTrue);
      expect(_holds(more!, t: t), isFalse);
    });
  });

  test('a key is 3072 bits, and what is not one is passed over', () {
    final own = ownKey.modulus;
    expect(AddressKeys(own).isEmpty, isFalse);
    expect(AddressKeys(own.toUpperCase()).isEmpty, isFalse, reason: 'as the script prints it');
    for (final bad in [
      '',
      ',',
      own.substring(2),
      '00$own',
      '0${own.substring(1)}',
      '${own.substring(0, 767)}0',
      'g${own.substring(1)}',
      '0x$own',
    ]) {
      expect(AddressKeys(bad).isEmpty, isTrue, reason: bad);
    }
  });

  test('the time is a whole number, and no more of it than the script writes', () {
    for (final t in [null, 0, -1, 1.5, 1000000000000, '1700000000']) {
      expect(SignedAddress.fromJson({'api': _api, 't': t, 'sig': good}), isNull, reason: '$t');
    }
    expect(SignedAddress.fromJson({'api': _api, 't': 999999999999, 'sig': good}), isNotNull);
  });
}
