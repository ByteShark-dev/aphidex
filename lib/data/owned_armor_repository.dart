import 'dart:convert';

import 'local_storage.dart';

/// A personal copy references a catalog item without changing catalog data.
class OwnedArmorCopy {
  const OwnedArmorCopy({
    required this.id,
    required this.itemId,
    this.equipped = false,
    this.level = 0,
    this.route,
  });
  final String id;
  final String itemId;
  final bool equipped;
  final int level;
  final String? route;

  OwnedArmorCopy withEquipped(bool value) => OwnedArmorCopy(
    id: id,
    itemId: itemId,
    equipped: value,
    level: level,
    route: route,
  );

  OwnedArmorCopy withConfiguration(int level, String? route) => OwnedArmorCopy(
    id: id,
    itemId: itemId,
    equipped: equipped,
    level: level,
    route: route,
  );

  OwnedArmorCopy duplicate(String newId) =>
      OwnedArmorCopy(id: newId, itemId: itemId, level: level, route: route);

  Map<String, dynamic> toJson() => {
    'id': id,
    'itemId': itemId,
    'equipped': equipped,
    'level': level,
    if (route != null) 'route': route,
  };

  factory OwnedArmorCopy.fromJson(Map<String, dynamic> json) => OwnedArmorCopy(
    id: json['id'] as String,
    itemId: json['itemId'] as String,
    equipped: json['equipped'] == true,
    level: json['level'] is int ? json['level'] as int : 0,
    route: json['route'] is String ? json['route'] as String : null,
  );
}

class OwnedArmorRepository {
  static String _key(String game) => 'owned_armor_copies_v1_$game';

  static List<OwnedArmorCopy> load(String game) {
    final raw = LocalStorage.getString(_key(game));
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .whereType<Map>()
          .map((row) => OwnedArmorCopy.fromJson(row.cast<String, dynamic>()))
          .toList();
    } on FormatException {
      return [];
    } on TypeError {
      return [];
    }
  }

  static Future<void> save(String game, List<OwnedArmorCopy> copies) =>
      LocalStorage.setString(
        _key(game),
        jsonEncode(copies.map((c) => c.toJson()).toList()),
      );

  static OwnedArmorCopy create(String itemId) => OwnedArmorCopy(
    id: DateTime.now().microsecondsSinceEpoch.toString(),
    itemId: itemId,
  );
}
