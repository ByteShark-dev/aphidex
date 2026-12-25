import 'dart:convert';
import 'dart:typed_data';

/// Decoder for the small, dependency-free AXM1 model container.
/// The packer is tool/pack_recommendation_models.py.
Map<String, dynamic> decodeRecommendationModel(ByteData data) {
  final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  if (bytes.length < 8 || ascii.decode(bytes.sublist(0, 4)) != 'AXM1') {
    throw const FormatException('Invalid recommendation model');
  }
  final length = data.getUint32(4, Endian.little);
  if (length > 64 * 1024 * 1024) throw const FormatException('Model too large');
  final output = Uint8List(length);
  var src = 8, dst = 0;
  while (dst < length) {
    if (src >= bytes.length) throw const FormatException('Truncated model');
    final flags = bytes[src++];
    for (var bit = 0; bit < 8 && dst < length; bit++) {
      if ((flags & (1 << bit)) == 0) {
        if (src >= bytes.length) {
          throw const FormatException('Truncated literal');
        }
        output[dst++] = bytes[src++];
      } else {
        if (src + 3 > bytes.length) {
          throw const FormatException('Truncated match');
        }
        final distance = bytes[src] | (bytes[src + 1] << 8);
        final count = bytes[src + 2] + 3;
        src += 3;
        if (distance == 0 || distance > dst || dst + count > length) {
          throw const FormatException('Invalid match');
        }
        for (var i = 0; i < count; i++) {
          output[dst] = output[dst - distance];
          dst++;
        }
      }
    }
  }
  if (src != bytes.length) throw const FormatException('Trailing model data');
  return jsonDecode(utf8.decode(output)) as Map<String, dynamic>;
}
