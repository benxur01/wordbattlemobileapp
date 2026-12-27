import 'dart:convert';

import 'package:crypto/crypto.dart';

/// The owner's side of `lib/api/address_signature.dart`, for tests: what
/// `tool/tunnel/publish.sh` does with openssl.
///
/// The two keys were made for this file and guard nothing. That everybody can
/// read them here is the reason never to give either to a build.
class AddressSigner {
  AddressSigner._(this.modulus, String exponent)
      : _n = BigInt.parse(modulus, radix: 16),
        _d = BigInt.parse(exponent, radix: 16);

  /// As `WB_ADDRESS_KEYS` takes it.
  final String modulus;
  final BigInt _n;
  final BigInt _d;

  static int _time = 1700000000;

  /// The file for [api], signed a second after the one before it unless [t] is
  /// given.
  Map<String, Object?> says(Object? api, {int? t}) {
    final time = t ?? ++_time;
    return {'api': api, 't': time, 'sig': sign('wb-address-v1\n$api\n$time\n')};
  }

  String sign(String text) => signBlock(block(text));

  /// The hash of [text] as it is signed, all 384 bytes of it.
  static String block(String text) {
    final hash = '3031300d060960864801650304020105000420${sha256.convert(utf8.encode(text))}';
    return '0001${''.padLeft(768 - 6 - hash.length, 'f')}00$hash';
  }

  /// The key's work on any [block] at all, a badly made one too.
  String signBlock(String block) =>
      encode(BigInt.parse(block, radix: 16).modPow(_d, _n));

  /// The same signature as another number, which only a careless reader takes
  /// for one; null when that would not fit in the 384 bytes.
  String? shifted(String signature) {
    final hex = [for (final byte in base64.decode(signature)) byte.toRadixString(16).padLeft(2, '0')].join();
    final more = BigInt.parse(hex, radix: 16) + _n;
    return more.bitLength > 3072 ? null : encode(more);
  }

  static String encode(BigInt number) {
    final hex = number.toRadixString(16).padLeft(768, '0');
    return base64.encode([for (var i = 0; i < 768; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)]);
  }
}

/// The key the app under test goes by.
final ownKey = AddressSigner._(
  '94f56dce4e2e51f2b0fe606c044c5e064f6c9ccb4887c453bc94cf2793a11c01863bc68d06c6ec60edc1f077478fe3cd'
  'cb3cde34c764e5b81d1ab228f29d817c712a9720b3b354dbec3ffd3bb29955ac108d381dbcbba6b97a0d6daca546f753'
  '8a3cb0d51ee0a650fd2a4d116487911871b6265c4c824926d4243d768ae0f4d6e37ecb15106ef1d2d7d4facde465d577'
  'bb7ee27ce17c866c833e555019a3763e2f618c454e1859df4fcd0a1b185928a14828ce0eeec68dc4d5b8a7db32dce76e'
  '4f3fb93739d5d78aad1b73a7f5cba33655ca54627013d41f52cbc15bb0d86b32c451e9f8539b4ffeb9f4b8a578b85f4e'
  'c01aef09a8d52993546df57fc90ffd815a03b92860050128c474430b11d40324c80d9b000fcf4717bc308e1dabb0379a'
  '86fc12d6e44883baace9d07b6beefdabff7eed2c1db0f3cc57df41d19de81834800cc081cac7c11420c51b5ab4bfcd75'
  '4d072f4e8ebcacfe27f3e4613f5ed5e517f9ae33f881a6914aa4f5565c288538784890818c986cf3c913e973a0c43889',
  '35fcf22c68e79ee9f03e72221438bd8759f80aa81f049e229f61ebe6f339dc55ad1a332f5ffa6f27fe64614c4a129bc5'
  '35d93ccc324c9e79e98a887210e5074e5c11ccae9c92edb9bbd9c16586a8ce854b8673854ba753993be46c10bbe289b7'
  'ac8daca5c1c8385f783281b6411265834f8b6e41dbb508e05ad93bb1a04a42533426fb620a0fbbf3e8281832d18a1b21'
  '874248c26c535ec12b9c46fd7e1d61b8ce2173de969c7ace56350169aa9c7dfe5e91f3853403a0d46b85bec8d2998003'
  '4c81a8edd47275a3dc499759ca14b501edbe805272b31517869948177f2f7ca06aa891080142f9da1f565f7ada59f5c7'
  '875a35840b2e7ae480a84ddaf4c0ee4a062e9d805c18e031c38dc49aafaae3fa8c53d97508c159b7ddc687a8cdbee539'
  '374ba1cab8eff5062a17a970c4d91ba7e56f3c08d20b07a6cbc6be3b82d4a395a46d7d7e17b286cd15cb4f8df4ff162b'
  '9cbbe572756732af0c8c82f97d49441c8ff2992323d78ff2ee1d005bbe4e64c92d864ea8d364b1a78044f5c840d95765',
);

/// Another: the spare one, or a stranger's.
final spareKey = AddressSigner._(
  'b7ac957967703ca93e64b356dd49629a2056bd6bc6dbb7037871a512c14ed61ecd648350f61af4eda2c36a726af96751'
  '7c3d5969d1b269aa8a7518f48180f307bea32e359b644ff0fa8d27346fddc923106e78d8cc6549c6cefd7ad9588e8ee8'
  'de9326d8f1d1a7e80a3707740e5114a81b348b6996c1006d26737c5cc5f132ccb1e8245430ae17f6e5fdde791566417c'
  '5802f00438efc0972f4fde980d030dda9dc648788c0bc1eb7334e5d7f79ebd0d6befa8f9dbdba5544ca6df43944cee70'
  '59de72919a89fb0af3d99fb964f88f4945424118c9e913053e4021edfe4bd542f189daf319834360efced366d8cac0ec'
  'dc521a383c0de21897a6c5cbe88c2909c0c631a57f460c70ae1a9f74a2a3fd1fa973adbdad15d88193c27b2328fc1111'
  '69d66c936ae4a3903681323512f2bc06c033b1e2fdfe92060bf0c1153d3cc3cea563e65b89fb877f79bd6e4817649a05'
  'c5e3fadec4559b7f92d278c12117d58f1f80bc1ddbf830fa708ba1198236b60f380808a4419e1619efdb286b7ceb659b',
  '5129768d848b408aead2b5bab322ebeabe5285f65b93983df4d986ff90230593ebdfb7f52d23014b06cac23d580ee83c'
  '462197e29e326fe5d7b3e1b89d873d1d157ce6fcf232f3ee40d0e1db96791319a6f7a1f7eeeded19683af32f9aa5b7f9'
  'a7ecaf545b1af14ea440e7cebd4acfcd6ee41b9ca76c968324e41036b0932206f8b063693e6f979056d6051a4d3df7be'
  'f9e726673f3f964358393b5bc6182ce5872568bdb7e8b422963070462c19dd61526a3f2955a12bdfe1d5354018069caf'
  '8f8fc3617a17077cc11540142e3075966bcd2f3eb977c7f729a35246887a0aeb61c718748e4a0d5a6bcd740849ec1775'
  'e811b4767ef9633535044d6a4ff8b4fb61d5d86b140dcd8ee5107be885dab5d6dbb93a1c5b23d1714e7e0da867ac72c1'
  'dff30aa77b6e0792b62927cd807ead816c9ef8cb33d5284768d62cda318701653d2bfde68c8f6be191c5a17ea93ce718'
  '5dbd24546fc4852d83366dc264cdad06cc71976c6cfa19789a9fda6ac5ffc1d4f6a71599ab2753d4a317c104f284f8c9',
);
