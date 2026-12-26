import 'dart:convert';

import 'package:flutter/services.dart';

import 'pt_br_preview_values.dart';

/// Local preview support. The locale controller does not expose pt-BR until
/// linguistic and runtime gates are accepted.
class PtBrOverlay {
  PtBrOverlay._(this.data);

  final Map<String, dynamic> data;
  static Future<PtBrOverlay>? _cache;

  static Future<PtBrOverlay> load() => _cache ??= _load();

  static Future<PtBrOverlay> _load() async {
    final raw = await rootBundle.loadString('assets/data/pt_br_preview.json');
    final data = jsonDecode(raw) as Map<String, dynamic>;
    if (data['schema'] != 1 || data['locale'] != 'pt-BR') {
      throw const FormatException('Invalid pt-BR overlay');
    }
    return PtBrOverlay._(data);
  }

  static bool isPreview(String language) =>
      language == 'pt' || language == 'pt-BR' || language == 'pt_BR';

  static String format(String key, [Map<String, Object> values = const {}]) {
    var text = PtBrPreviewValues.messages[key] ?? key;
    for (final entry in values.entries) {
      text = text.replaceAll('{${entry.key}}', entry.value.toString());
    }
    return text;
  }

  static String surfacePresentation(
    String path,
    String language,
    String en,
    String fallback,
  ) => isPreview(language)
      ? PtBrPreviewValues.inlineBySurface['$path|$en'] ?? fallback
      : fallback;

  static String template(String key, Map<String, Object> values) {
    final singular = values['count'] == 1 || values['sites'] == 1;
    var text =
        (singular ? PtBrPreviewValues.templateOne[key] : null) ??
        PtBrPreviewValues.templates[key] ??
        key;
    for (final entry in values.entries) {
      text = text.replaceAll('\$${entry.key}', entry.value.toString());
    }
    return text;
  }

  /// Applies only display fields whose original text still matches. IDs,
  /// numbers, coordinates and all other source fields retain their types.
  Map<String, dynamic> applyRows(
    Map<String, dynamic> document,
    List<dynamic> rows, {
    bool localizedMaps = false,
  }) {
    for (final raw in rows) {
      final row = raw as Map<String, dynamic>;
      final path = row['path'] as List<dynamic>;
      if (path.isEmpty) throw const FormatException('Empty overlay path');
      dynamic parent = document;
      for (final part in path.take(path.length - 1)) {
        parent = parent[part];
      }
      final last = path.last;
      final original = parent[last];
      if (last == 'en' && parent is Map && parent['en'] == row['source']) {
        parent['pt-BR'] = row['text'];
      } else if (original is Map && original['en'] == row['source']) {
        original['pt-BR'] = row['text'];
      } else if (original == row['source']) {
        parent[last] = localizedMaps
            ? {'en': original, 'pt-BR': row['text']}
            : row['text'];
      } else if (last == 'en' &&
          parent is Map &&
          parent['en'] == row['source']) {
        parent['pt-BR'] = row['text'];
      } else {
        throw StateError('pt-BR overlay source mismatch at $path');
      }
    }
    return document;
  }

  Map<String, dynamic> creature(String id, Map<String, dynamic> document) {
    final rows = (data['creatures'] as Map)[id] as List?;
    if (rows == null) throw StateError('Missing pt-BR creature: $id');
    // nameEn is a display string consumed by EncounterVariant, not a
    // LocalizedText field. Other display fields accept localized maps.
    for (final raw in rows) {
      final row = raw as Map<String, dynamic>;
      final path = row['path'] as List<dynamic>;
      if (path.last == 'nameEn') {
        dynamic parent = document;
        for (final part in path.take(path.length - 1)) {
          parent = parent[part];
        }
        if (parent[path.last] != row['source']) {
          throw StateError('pt-BR overlay source mismatch at $path');
        }
        parent[path.last] = row['text'];
      } else if (path.last == 'en') {
        applyRows(document, [raw]);
      } else {
        applyRows(document, [raw], localizedMaps: true);
      }
    }
    return document;
  }

  Map<String, dynamic> indexEntry(Map<String, dynamic> document) {
    final id = document['id'] as String;
    final rows = (data['creatures'] as Map)[id] as List?;
    if (rows == null) throw StateError('Missing pt-BR index entry: $id');
    final name = rows.cast<Map>().singleWhere(
      (row) => (row['path'] as List).length == 1 && row['path'][0] == 'name',
    );
    if (document['name'] != name['source']) {
      throw StateError('pt-BR index source mismatch: $id');
    }
    document['name'] = name['text'];
    return document;
  }

  Map<String, dynamic> shared(String kind, Map<String, dynamic> document) {
    final rows = (data['shared'] as Map)[kind] as List?;
    if (rows == null) throw StateError('Missing pt-BR catalog: $kind');
    return applyRows(document, rows);
  }

  String label(String key, String fallback) =>
      (data['labels'] as Map)[key] as String? ?? fallback;
}
