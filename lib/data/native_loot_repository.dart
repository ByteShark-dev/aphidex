import 'dart:convert';

import 'package:flutter/services.dart';

class NativeLootData {
  const NativeLootData(this.raw);
  final Map<String, dynamic> raw;

  List<Map> profiles(String game, String creature) =>
      ((raw[game] as Map?)?[creature] as List? ?? const []).cast<Map>();
}

class NativeLootRepository {
  static NativeLootData? cached;
  static Future<NativeLootData>? _loading;

  static Future<NativeLootData> load() => _loading ??= _load();

  static Future<NativeLootData> _load() async => cached = NativeLootData(
    jsonDecode(
          await rootBundle.loadString(
            'assets/data/native_loot_bindings_v1.json',
          ),
        )
        as Map<String, dynamic>,
  );
}
