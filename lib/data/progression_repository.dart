import 'dart:convert';

import 'package:flutter/services.dart';

import '../i18n/pt_br_overlay.dart';
import '../i18n/pt_br_preview_values.dart';

/// Proyección estática de la evidencia de Onix. No acredita estado de partida.
class ProgressionData {
  ProgressionData(this.raw);
  final Map<String, dynamic> raw;

  List<Map> recipes(String game, String itemId) =>
      (((raw['recipes'] as Map)[game == 'g1' ? 'grounded1' : 'grounded2']
                      as Map)[itemId]
                  as List? ??
              const [])
          .cast<Map>();

  String name(String id, String language) {
    final names = (raw['names'] as Map)[id] as Map?;
    if (PtBrOverlay.isPreview(language)) {
      final label = PtBrPreviewValues.progressionNames[id];
      if (label != null) return label;
    }
    final fallback = id
        .split(':')
        .last
        .replaceAllMapped(
          RegExp(r'([a-z0-9])([A-Z])'),
          (match) => '${match[1]} ${match[2]}',
        );
    return (names?[language] ?? names?['en'] ?? fallback).toString();
  }

  List<Map> loot(String creatureId) =>
      (((raw['lootG1'] as Map)[creatureId] as List?) ?? const []).cast<Map>();

  List<Map> site(String siteId) =>
      (((raw['siteConditionsG1'] as Map)[siteId] as List?) ?? const [])
          .cast<Map>();

  List<Map> locations(String game, String itemId) =>
      (((raw['acquisition'] as Map)[game == 'g1' ? 'grounded1' : 'grounded2']
                      as Map)[itemId]
                  as List? ??
              const [])
          .cast<Map>();

  /// Un sitio es exclusivo solo si cada fuente tiene un mínimo nativo propio.
  bool exclusiveSite(String siteId, List<Map> sources) {
    final conditions = site(siteId);
    return sources.isNotEmpty &&
        sources.every(
          (source) => conditions.any(
            (c) =>
                c['minNgPlus'] != null &&
                c['itemId']?.toString().split(':').last == source['itemId'],
          ),
        );
  }

  static bool applies(Map condition, int level) {
    final min = condition['minNgPlus'] as int?;
    final max = condition['maxNgPlusRaw'] as int?;
    if (min == null || level < min) return false;
    return max == null || max < 0 || level <= max;
  }
}

class ProgressionRepository {
  static Future<ProgressionData>? _cache;
  static ProgressionData? _data;
  static ProgressionData? get cached => _data;
  static Future<ProgressionData> load() => _cache ??= _load();
  static Future<ProgressionData> _load() async => _data = ProgressionData(
    jsonDecode(await rootBundle.loadString('assets/data/progression_v1.json'))
        as Map<String, dynamic>,
  );
}
