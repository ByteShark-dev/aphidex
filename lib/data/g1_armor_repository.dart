import 'dart:convert';
import 'package:flutter/services.dart';

/// Proyección de campos base y relaciones nativas verificadas.
class G1ArmorCatalog {
  const G1ArmorCatalog(this.data);
  final Map<String, dynamic> data;
  Map get items => data['items'] as Map;
  Map get effects => data['effects'] as Map;
  List get sets => data['sets'] as List;
  Map? piece(String id) => items[id] as Map?;

  String effectText(String id, String field, String language) {
    final values = (effects[id] as Map?)?[field] as Map?;
    if (values == null) return '';
    final key = switch (language.split('-').first) {
      'es' => 'es-MX',
      'pt' => 'pt-BR',
      'ru' => 'ru',
      _ => 'en',
    };
    return (values[key] ?? values['en'] ?? '').toString();
  }
}

class G1ArmorRepository {
  static Future<G1ArmorCatalog>? _cache;
  static Future<G1ArmorCatalog> load() => _cache ??= _load();
  static Future<G1ArmorCatalog> _load() async => G1ArmorCatalog(
    jsonDecode(
          await rootBundle.loadString(
            'assets/data/g1_armor_protection_v1.json',
          ),
        )
        as Map<String, dynamic>,
  );
}
