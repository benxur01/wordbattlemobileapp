import 'dart:io';
import 'dart:typed_data';

/// [rgba] as a PNG of 24 bits a pixel. The engine only writes 32, and neither
/// Play's pictures nor an iOS icon may carry an alpha channel.
Uint8List opaquePng(Uint8List rgba, int width, int height) {
  final rows = Uint8List((width * 3 + 1) * height);
  var to = 0;
  for (var y = 0; y < height; y++) {
    rows[to++] = 0; // no filter
    for (var x = 0; x < width; x++) {
      final from = (y * width + x) * 4;
      if (rgba[from + 3] != 255) throw StateError('a see-through pixel at $x, $y');
      rows[to++] = rgba[from];
      rows[to++] = rgba[from + 1];
      rows[to++] = rgba[from + 2];
    }
  }

  final png = BytesBuilder()..add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  void chunk(String type, List<int> data) {
    final body = [...type.codeUnits, ...data];
    png
      ..add(_uint32(data.length))
      ..add(body)
      ..add(_uint32(_crc(body)));
  }

  chunk('IHDR', [..._uint32(width), ..._uint32(height), 8, 2, 0, 0, 0]);
  chunk('IDAT', ZLibCodec(level: 9).encode(rows));
  chunk('IEND', const []);
  return png.toBytes();
}

List<int> _uint32(int value) => [value >> 24 & 0xFF, value >> 16 & 0xFF, value >> 8 & 0xFF, value & 0xFF];

int _crc(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final byte in bytes) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      crc = crc & 1 == 1 ? crc >> 1 ^ 0xEDB88320 : crc >> 1;
    }
  }
  return crc ^ 0xFFFFFFFF;
}
