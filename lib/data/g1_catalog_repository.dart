import '../i18n/pt_br_preview_values.dart';
import 'g1_armor_repository.dart';
import 'dart:convert';

import 'package:flutter/services.dart';

/// Datos candidatos G1: identidad y fuentes estáticas, sin disponibilidad runtime.
class G1CatalogData {
  const G1CatalogData({
    required this.items,
    required this.sites,
    required this.coverageById,
  });

  final List<Map<String, dynamic>> items;
  final List<Map<String, dynamic>> sites;
  final Map<String, Map<String, dynamic>> coverageById;

  Map<String, dynamic>? itemById(String id) {
    for (final item in items) {
      if (item['id'] == id) return item;
    }
    return null;
  }

  Map<String, dynamic>? siteById(String id) {
    for (final site in sites) {
      if (site['id'] == id) return site;
    }
    return null;
  }

  static String name(Map<String, dynamic> item, String language) {
    final values = (item['name'] as Map).cast<String, dynamic>();
    if (language == 'pt' || language == 'pt-BR') {
      return PtBrPreviewValues.labels['item:g1/${item['id']}/name']
          ?? values['en'].toString();
    }
    return (values[language] ?? values['en']).toString();
  }
}

class G1CatalogRepository {
  G1CatalogRepository._();

  static Future<G1CatalogData>? _cache;

  static Future<G1CatalogData> load() => _cache ??= _load();

  static Future<G1CatalogData> _load() async {
    final catalog = jsonDecode(
      await rootBundle.loadString('assets/data/g1_catalog_candidates_v2.json'),
    ) as Map<String, dynamic>;
    final sources = jsonDecode(
      await rootBundle.loadString('assets/data/g1_unique_item_sources_v2.json'),
    ) as Map<String, dynamic>;
    final coverage = jsonDecode(
      await rootBundle.loadString(
        'assets/data/unique_item_source_coverage_v2.json',
      ),
    ) as Map<String, dynamic>;
    if (catalog['sourceSnapshot'] != sources['sourceSnapshot']) {
      throw const FormatException('G1 catalog/map snapshot mismatch');
    }
    final armor = await G1ArmorRepository.load();
    for (final row in (catalog['items'] as List).whereType<Map>()) {
      final names = armor.piece(row['id'].toString())?['names'] as Map?;
      if (names != null && row['name'] is Map) {
        final current = row['name'] as Map;
        current['ru'] = names['ru'] ?? current['ru'];
      }
    }
    return G1CatalogData(
      items: (catalog['items'] as List)
          .whereType<Map>()
          .map((row) => row.cast<String, dynamic>())
          .toList(growable: false),
      sites: (sources['sites'] as List)
          .whereType<Map>()
          .map((row) => row.cast<String, dynamic>())
          .toList(growable: false),
      coverageById: {
        for (final row in (coverage['g1'] as List).whereType<Map>())
          row['itemId'].toString(): row.cast<String, dynamic>(),
      },
    );
  }

  static void clearCache() => _cache = null;
}
