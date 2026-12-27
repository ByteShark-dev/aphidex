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

  /// Resolve an editorial label only against the creature's native loot IDs.
  String? lootIdForCreature(
    String game,
    String creatureId,
    String english,
    Set<String> nativeIds,
  ) {
    final scopedId = const {
      'g2_red_worker_ant': {
        'Ant Head': 'grounded2:item:AntHead',
        'Ant Part': 'grounded2:item:AntPart',
      },
    }[creatureId]?[english];
    // The G2 editorial O.R.C. Chip is the native ORCChip row, displayed
    // in game as O.R.C. Receiver. Still require it in this profile.
    final exactAlias = game == 'g2' && english == 'O.R.C.Chip'
        ? 'grounded2:item:ORCChip'
        : null;
    final mapped = legacyLootId(game, english) ?? scopedId ?? exactAlias;
    if (mapped != null && nativeIds.contains(mapped)) return mapped;
    // The exact native row spelling can differ from the official display
    // name. Accept it only when present in this creature's native profiles.
    final rowId =
        "grounded${game == 'g1' ? 1 : 2}:item:${english.replaceAll(' ', '')}";
    return nativeIds.contains(rowId) ? rowId : null;
  }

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
