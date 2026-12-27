import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';

/// Datos de presentación derivados de los calendarios verificados.
class DefensePresentation {
  DefensePresentation(
    this.summaries, {
    this.coaltanaChargeSeconds,
    this.javaCableHits,
  });
  final int? coaltanaChargeSeconds;
  final int? javaCableHits;
  final Map<String, dynamic> summaries;
  static Future<DefensePresentation>? _future;

  static Future<DefensePresentation> load() => _future ??= () async {
    final json =
        jsonDecode(
              await rootBundle.loadString(
                'assets/data/defense_presentation_v1.json',
              ),
            )
            as Map<String, dynamic>;
    return DefensePresentation(
      json['summaries'] as Map<String, dynamic>,
      coaltanaChargeSeconds: json['coaltanaChargeSeconds'] as int?,
      javaCableHits: json['javaCableHits'] as int?,
    );
  }();

  Map? summary(String id) => summaries[id] as Map?;

  static void prepareG1Index(List<Map<String, dynamic>> rows) {
    final mixr = rows
        .whereType<Map>()
        .where((row) => row['id'] == 'g1_mixr_defenses')
        .firstOrNull;
    if (mixr == null) return;
    mixr['entityType'] = 'defense';
    mixr['hideHealth'] = true;
    if (!rows.whereType<Map>().any(
      (row) => row['id'] == 'g1_super_mixr_defenses',
    )) {
      rows.add(<String, dynamic>{
        ...mixr,
        'id': 'g1_super_mixr_defenses',
        'speciesKey': 'super_mixr_defenses',
        'favoriteKey': 'super_mixr_defenses',
        'name': 'SUPER MIX.R',
      });
    }
    for (final row in rows.whereType<Map>()) {
      if (row['id'] == 'g1_spicy_coaltana_event' ||
          row['id'] == 'g1_javamatic_cable_defense') {
        row['entityType'] = 'defense';
        row['hideHealth'] = true;
      }
    }
  }

  /// Presión estimada del calendario. No representa una dificultad oficial.
  static String estimate({
    required int tier,
    required num weightedTotal,
    required num weightedPeak60s,
  }) {
    final score =
        12 * tier +
        7 * log(1 + weightedTotal / 10) / ln2 +
        10 * log(1 + weightedPeak60s / 5) / ln2;
    return score < 60
        ? 'easy'
        : score < 78
        ? 'medium'
        : score < 94
        ? 'hard'
        : 'very_hard';
  }

  static String time(num seconds) {
    final s = seconds.round();
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }
}
