import 'dart:convert';

/// Repairs complete UTF-8 byte sequences that were read as Latin-1 or CP1252.
/// Invalid or incomplete sequences remain untouched; never inserts U+FFFD.
/// This is a compatibility path, not normalization of already valid Unicode.
String repairLegacyLocalizedText(String value) {
  for (var pass = 0; pass < 3; pass++) {
    final next = _repairOnce(value);
    if (next == value) return value;
    value = next;
  }
  return value;
}

String _repairOnce(String text) {
  final units = text.codeUnits;
  final result = StringBuffer();
  for (var i = 0; i < units.length;) {
    final lead = units[i];
    // Only the lead characters commonly seen in this catalog's bad decoding:
    // Latin accents, Cyrillic, curly punctuation and four-byte emoji.
    final length = switch (lead) {
      0xC2 || 0xC3 || 0xD0 || 0xD1 => 2,
      0xE2 => 3,
      0xF0 => 4,
      _ => 0,
    };
    if (length > 0 && i + length <= units.length) {
      final bytes = <int>[lead];
      for (var n = 1; n < length; n++) {
        final unit = units[i + n];
        final byte = _cp1252[unit] ?? unit;
        if (byte < 0x80 || byte > 0xBF) break;
        bytes.add(byte);
      }
      if (bytes.length == length) {
        try {
          final repaired = utf8.decode(bytes);
          // A decoded control character or replacement marker is not repair.
          if (repaired.runes.every(
            (point) => point >= 0xA0 && point != 0xFFFD,
          )) {
            result.write(repaired);
            i += length;
            continue;
          }
        } on FormatException {
          // Leave the original sequence untouched.
        }
      }
    }
    result.writeCharCode(lead);
    i++;
  }
  return result.toString();
}

const _cp1252 = <int, int>{
  0x20AC: 0x80,
  0x201A: 0x82,
  0x0192: 0x83,
  0x201E: 0x84,
  0x2026: 0x85,
  0x2020: 0x86,
  0x2021: 0x87,
  0x02C6: 0x88,
  0x2030: 0x89,
  0x0160: 0x8A,
  0x2039: 0x8B,
  0x0152: 0x8C,
  0x017D: 0x8E,
  0x2018: 0x91,
  0x2019: 0x92,
  0x201C: 0x93,
  0x201D: 0x94,
  0x2022: 0x95,
  0x2013: 0x96,
  0x2014: 0x97,
  0x02DC: 0x98,
  0x2122: 0x99,
  0x0161: 0x9A,
  0x203A: 0x9B,
  0x0153: 0x9C,
  0x017E: 0x9E,
  0x0178: 0x9F,
};
