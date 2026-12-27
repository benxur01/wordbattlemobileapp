import 'dart:convert';

import 'package:crypto/crypto.dart';

/// What `tool/tunnel/publish.sh` writes into the public file: the server's
/// address, the time it was signed at, and the signature over both.
///
/// None of it means anything until [AddressKeys.hold] has said so.
class SignedAddress {
  const SignedAddress(this.api, this.t, this.sig);

  /// Null for anything that is not of this form. A file from before there were
  /// signatures, `{"api": "https://…"}`, is not either.
  static SignedAddress? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final api = json['api'], t = json['t'], sig = json['sig'];
    if (api is! String || t is! int || sig is! String) return null;
    // Twelve digits, as many as the script writes.
    if (t <= 0 || t > 999999999999) return null;
    return SignedAddress(api, t, sig);
  }

  final String api;

  /// Unix time by the clock of the computer the server is on. It says which of
  /// two is the later, and is never held against the clock of the phone, which
  /// may be years off.
  final int t;

  final String sig;

  Map<String, dynamic> toJson() => {'api': api, 't': t, 'sig': sig};

  /// Whether it may be followed by one that has already been seen as [last]. An
  /// older one is good for ever as far as its signature goes, so without this
  /// putting back an old file would send the players to an address long given
  /// up, and by now perhaps somebody else's.
  bool follows(SignedAddress? last) => last == null || t > last.t || (t == last.t && api == last.api);
}

/// The public keys an address may be signed with, as the build was given them:
///
///   --dart-define=WB_ADDRESS_KEYS=C41F…,D90A…
///
/// Each is the modulus of an RSA-3072 key in hexadecimal, which is how
/// `tool/tunnel/make_address_key.sh` prints it; the exponent is always 65537. A
/// second one is for the day the first is lost or stolen: installed copies
/// follow the spare already.
class AddressKeys {
  AddressKeys(String moduli)
      : _moduli = [
          for (final modulus in moduli.split(','))
            // Its highest bit set, or it is not of 3072 bits. What is not a key is
            // left out, and with none left nothing is ever accepted.
            if (_modulusForm.hasMatch(modulus.trim())) BigInt.parse(modulus.trim(), radix: 16),
        ];

  final List<BigInt> _moduli;

  static const _bytes = 384;
  static final _modulusForm = RegExp(r'^[89A-Fa-f][0-9A-Fa-f]{766}[13579BDFbdf]$');
  static final _signatureForm = RegExp(r'^[A-Za-z0-9+/]{512}$');
  static final _exponent = BigInt.from(65537);

  /// "What follows is a SHA-256 hash of 32 bytes", in ASN.1.
  static const _hashIsSha256 = '3031300d060960864801650304020105000420';

  bool get isEmpty => _moduli.isEmpty;

  /// Whether one of the keys has signed [said]: RSASSA-PKCS1-v1_5 with SHA-256.
  ///
  /// The block that was signed is not taken apart, it is put together and
  /// compared whole. Looking for the hash inside it instead, and passing over
  /// what stands around it, is how signatures have been forged without a key.
  bool hold(SignedAddress said) {
    if (!_signatureForm.hasMatch(said.sig)) return false;
    final signature = _number(base64.decode(said.sig));
    final hash = sha256.convert(utf8.encode('wb-address-v1\n${said.api}\n${said.t}\n')).toString();
    final padding = 'ff' * (_bytes - 3 - (_hashIsSha256.length + hash.length) ~/ 2);
    final block = BigInt.parse('0001${padding}00$_hashIsSha256$hash', radix: 16);
    return _moduli.any((modulus) => signature < modulus && signature.modPow(_exponent, modulus) == block);
  }

  static BigInt _number(List<int> bytes) =>
      BigInt.parse([for (final byte in bytes) byte.toRadixString(16).padLeft(2, '0')].join(), radix: 16);
}
