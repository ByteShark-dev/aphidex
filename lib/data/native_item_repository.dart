import 'dart:convert';

import 'package:flutter/services.dart';

class NativeItemData {
  NativeItemData(this.raw);
  final Map<String, dynamic> raw;

  Map? item(String game, String id) {
    final prefix = game == 'g1' ? 'grounded1:' : 'grounded2:';
    if (id.startsWith('grounded') && !id.startsWith(prefix)) return null;
    final key = id.startsWith('grounded')
        ? id
        : 'grounded${game == 'g1' ? 1 : 2}:item:$id';
    return (raw['items'] as Map)[key] as Map?;
  }

  String? legacyLootId(String game, String english) =>
      ((raw['legacyLoot'] as Map)[game] as Map?)?[english] as String?;

  String? name(Map item, String language) {
    final names = item['names'] as Map;
    final key = switch (language) {
      'es' => 'es-MX',
      'pt' || 'pt-BR' => 'pt-BR',
      'ru' => 'ru',
      _ => 'en',
    };
    return names[key] as String?;
  }
}

class NativeItemRepository {
  static Future<NativeItemData>? _cache;
  static NativeItemData? cached;
  static Future<NativeItemData> load() => _cache ??= _load();
  static Future<NativeItemData> _load() async => cached = NativeItemData(
    jsonDecode(
          await rootBundle.loadString(
            'assets/data/native_item_presentation_v1.json',
          ),
        )
        as Map<String, dynamic>,
  );
}
