import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/defense_event.dart';
import '../i18n/pt_br_overlay.dart';
import '../models/combat_recommendation.dart';
import '../models/equipment.dart';
import '../models/location.dart';
import 'native_item_repository.dart';
import 'weapon_presentation.dart';

class EquipmentRepository {
  static Future<EquipmentCatalog>? _cache;
  static Future<EquipmentCatalog>? _previewCache;

  static Future<EquipmentCatalog> load({bool ptBrPreview = false}) =>
      ptBrPreview ? _previewCache ??= _load(true) : _cache ??= _load(false);

  static Future<EquipmentCatalog> _load(bool ptBrPreview) async {
    final raw = await rootBundle.loadString('assets/data/g2/equipment.json');
    final json = jsonDecode(raw) as Map<String, dynamic>;
    if (ptBrPreview) (await PtBrOverlay.load()).shared('equipment', json);
    await WeaponPresentation.load('g2');
    final native = await NativeItemRepository.load();
    for (final item in (json['items'] as List).whereType<Map>()) {
      final id = item['id'].toString();
      final entry = native.item('g2', id);
      if (entry == null || item['name'] is! Map) continue;
      final names = item['name'] as Map;
      for (final language in ['en', 'es', 'ru', 'pt-BR']) {
        final label = WeaponPresentation.preferredWeaponName(
          'g2',
          id,
          language,
        );
        if (label != null && label.isNotEmpty) names[language] = label;
      }
    }
    return EquipmentCatalog(
      items: (json['items'] as List)
          .whereType<Map>()
          .map((item) => EquipmentItem.fromJson(item.cast<String, dynamic>()))
          .toList(growable: false),
      armorSets: (json['armorSets'] as List)
          .whereType<Map>()
          .map((item) => ArmorSet.fromJson(item.cast<String, dynamic>()))
          .toList(growable: false),
    );
  }

  static void clearCache() {
    _cache = null;
    _previewCache = null;
  }
}

class CombatRecommendationRepository {
  static Future<CombatRecommendationCatalog>? _cache;

  static Future<CombatRecommendationCatalog> load() => _cache ??= _load();

  static Future<CombatRecommendationCatalog> _load() async {
    final raw = await rootBundle.loadString(
      'assets/data/g2/combat_recommendations.json',
    );
    return CombatRecommendationCatalog.fromJson(
      (jsonDecode(raw) as Map).cast<String, dynamic>(),
    );
  }

  static void clearCache() => _cache = null;
}

class MapRepository {
  static Future<MapCatalog>? _cache;
  static Future<MapCatalog>? _g1Cache;

  static Future<MapCatalog> load() =>
      _cache ??= _load('assets/data/g2/map.json');
  static Future<MapCatalog> loadG1() =>
      _g1Cache ??= _load('assets/data/g1_map_v2.json');

  static Future<MapCatalog> _load(String asset) async {
    final raw = await rootBundle.loadString(asset);
    final json = jsonDecode(raw) as Map<String, dynamic>;
    final rawMaps = (json['maps'] as Map).cast<String, dynamic>();
    final maps = {
      for (final entry in rawMaps.entries)
        MapLayer.fromJson(entry.key): MapDefinition.fromJson(
          (entry.value as Map).cast<String, dynamic>(),
        ),
    };
    return MapCatalog(
      maps: maps,
      markers: (json['markers'] as List)
          .whereType<Map>()
          .map((item) {
            final value = item.cast<String, dynamic>();
            final layer = MapLayer.fromJson(value['map']);
            return LocationRecord.fromJson(
              value,
              transform: maps[layer]!.coordinateTransform,
            );
          })
          .toList(growable: false),
    );
  }

  static List<MapCluster> cluster(
    List<LocationRecord> markers, {
    double cellSize = 0.035,
  }) {
    final buckets = <String, List<LocationRecord>>{};
    for (final marker in markers) {
      final x = (marker.u / cellSize).floor();
      final y = (marker.v / cellSize).floor();
      buckets.putIfAbsent('$x:$y', () => []).add(marker);
    }
    return buckets.values
        .map((items) {
          final u =
              items.fold<double>(0, (sum, item) => sum + item.u) / items.length;
          final v =
              items.fold<double>(0, (sum, item) => sum + item.v) / items.length;
          return MapCluster(u: u, v: v, markers: items);
        })
        .toList(growable: false);
  }

  static List<LocationRecord> cull(
    Iterable<LocationRecord> markers,
    Rect visibleBounds,
  ) => markers
      .where((marker) => visibleBounds.contains(Offset(marker.u, marker.v)))
      .toList(growable: false);

  static void clearCache() {
    _cache = null;
    _g1Cache = null;
  }
}

class MixrRepository {
  static Future<List<DefenseEvent>>? _cache;
  static Future<List<DefenseEvent>>? _previewCache;

  static Future<List<DefenseEvent>> load({bool ptBrPreview = false}) =>
      ptBrPreview ? _previewCache ??= _load(true) : _cache ??= _load(false);

  static Future<List<DefenseEvent>> _load(bool ptBrPreview) async {
    final raw = await rootBundle.loadString('assets/data/g2/mixr.json');
    final json = jsonDecode(raw) as Map<String, dynamic>;
    if (ptBrPreview) (await PtBrOverlay.load()).shared('mixr', json);
    return (json['variants'] as List)
        .whereType<Map>()
        .map((item) => DefenseEvent.fromJson(item.cast<String, dynamic>()))
        .toList(growable: false);
  }

  static void clearCache() {
    _cache = null;
    _previewCache = null;
  }
}

class DefenseRepository {
  static Future<List<DefenseDetail>>? _cache;
  static Future<List<DefenseDetail>>? _previewCache;

  static Future<List<DefenseDetail>> load({bool ptBrPreview = false}) =>
      ptBrPreview ? _previewCache ??= _load(true) : _cache ??= _load(false);

  static Future<List<DefenseDetail>> _load(bool ptBrPreview) async {
    final raw = await rootBundle.loadString('assets/data/g2/defenses.json');
    final json = jsonDecode(raw) as Map<String, dynamic>;
    if (ptBrPreview) (await PtBrOverlay.load()).shared('defenses', json);
    return (json['entries'] as List? ?? const [])
        .whereType<Map>()
        .map((row) => DefenseDetail.fromJson(row.cast<String, dynamic>()))
        .toList(growable: false);
  }

  static Future<DefenseDetail>? _g1Cache;
  static Future<DefenseDetail> loadG1() => _g1Cache ??= () async {
    final data =
        jsonDecode(
              await rootBundle.loadString('assets/data/g1_defenses_v1.json'),
            )
            as Map<String, dynamic>;
    return parseG1(data);
  }();

  static DefenseDetail parseG1(Map<String, dynamic> data) {
    final variants = <Map<String, dynamic>>[];
    for (final raw in data['variants'] as List) {
      final row = (raw as Map).cast<String, dynamic>();
      final groups = row['groups'] as List;
      final attackers = <String>{};
      for (final group in groups.cast<Map>()) {
        for (final encounter in (group['encounters'] as List).cast<Map>()) {
          for (final creature in (encounter['rows'] as List).cast<Map>()) {
            attackers.add(creature['publicId'] as String);
          }
        }
      }
      variants.add({
        ...row,
        'scheduledGroups': groups,
        'rewards': {
          if (row['science'] != null) 'rawScience': row['science'],
          if (row['id'] == 'g1_coaltana')
            'recipes': [
              {'id': 'KatanaSpicy'},
            ],
        },
        'attackers': [
          for (final id in attackers) {'publicId': id, 'count': 0},
        ],
      });
    }
    return DefenseDetail.fromJson({
      'id': 'g1_defenses',
      'kind': 'defense',
      'variants': variants,
    });
  }

  static Future<DefenseDetail?> find(
    String id, {
    bool ptBrPreview = false,
  }) async {
    if (id.startsWith('g1_')) {
      final g1 = await loadG1();
      if (id == 'g1_defenses') return g1;
      final variants = g1.variants
          .where(
            (v) => switch (id) {
              'g1_mixr_defenses' =>
                v.id.startsWith('g1_') &&
                    v.id != 'g1_coaltana' &&
                    v.id != 'g1_javamatic' &&
                    !v.id.startsWith('g1_super_'),
              'g1_super_mixr_defenses' => v.id.startsWith('g1_super_'),
              'g1_javamatic_cable_defense' => v.id == 'g1_javamatic',
              'g1_spicy_coaltana_event' => v.id == 'g1_coaltana',
              _ => v.id == id,
            },
          )
          .toList();
      return variants.isEmpty
          ? null
          : DefenseDetail(
              id: id,
              kind: 'defense',
              customAsset: '',
              variants: variants,
            );
    }
    final entries = await load(ptBrPreview: ptBrPreview);
    for (final entry in entries) {
      if (entry.id == id ||
          (id == 'g2_ice_sickles_event' &&
              entry.id == 'g2_ice_sickles_event')) {
        return entry;
      }
      final variants = entry.variants.where((v) => v.id == id).toList();
      if (variants.isNotEmpty) {
        return DefenseDetail(
          id: id,
          kind: 'defense',
          customAsset: '',
          variants: variants,
        );
      }
    }
    return null;
  }

  static void clearCache() {
    _cache = null;
    _previewCache = null;
    _g1Cache = null;
  }
}
