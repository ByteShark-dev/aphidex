import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/location.dart';

/// Verified static egg locations and hatchery recipes, indexed by buggy ID.
class G2TamingData {
  G2TamingData(this.raw);
  final Map<String, dynamic> raw;

  Map? recipe(String creatureId) => (raw['records'] as List)
      .cast<Map>()
      .where((r) => r['creatureId'] == creatureId)
      .firstOrNull;

  Map item(String id) => (raw['items'] as Map)[id] as Map;

  String name(String id, String language) {
    final names = item(id)['names'] as Map;
    return names[switch (language) {
          'es' => 'es',
          'ru' => 'ru',
          'pt' || 'pt-BR' => 'pt',
          _ => 'en',
        }]
        as String;
  }

  Iterable<LocationRecord> get markers sync* {
    for (final r in (raw['records'] as List).cast<Map>()) {
      final acquisition = r['acquisition'] as Map;
      for (final p
          in (acquisition['points'] as List? ?? const []).cast<Map>()) {
        yield LocationRecord.fromJson({
          'id': 'taming_egg_${p['guid']}',
          'targetType': 'egg',
          'targetId': r['creatureId'],
          'map': p['map'],
          'u': p['u'],
          'v': p['v'],
          'world': p['world'],
          'type': 'static_egg',
        });
      }
    }
  }
}

class G2TamingRepository {
  static Future<G2TamingData>? _cache;
  static G2TamingData? cached;
  static Future<G2TamingData> load() => _cache ??= _load();
  static Future<G2TamingData> _load() async => cached = G2TamingData(
    jsonDecode(await rootBundle.loadString('assets/data/g2_taming_v1.json'))
        as Map<String, dynamic>,
  );
}
