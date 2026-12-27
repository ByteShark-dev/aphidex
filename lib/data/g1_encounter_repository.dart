import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/location.dart';

/// Static level-relative encounter centers. Conditions remain separate per row.
class G1EncounterData {
  G1EncounterData(List<dynamic> raw, [Map<String, dynamic>? overlay])
    : records = {
        for (final row in raw.cast<Map<String, dynamic>>())
          row['id'] as String: row,
      } {
    if (overlay == null) return;
    for (final id in (overlay['replacedCenters'] as List).cast<String>()) {
      records.remove(id);
    }
    for (final row
        in (overlay['records'] as List).cast<Map<String, dynamic>>()) {
      records[row['id'] as String] = row;
    }
    for (final entry in (overlay['ngBounds'] as Map).entries) {
      final rows = records[entry.key]!['rows'] as List;
      (rows.single as Map)['ng'] = entry.value;
    }
    // Coincident centers share a map point while retaining every source row
    // and its conditions. Event contexts remain a separate layer.
    final centers = <(String, String, num, num), String>{};
    for (final id in records.keys.toList()) {
      final row = records[id]!;
      final key = (
        row['target'] as String,
        row['kind'] as String,
        row['u'] as num,
        row['v'] as num,
      );
      final firstId = centers.putIfAbsent(key, () => id);
      if (firstId == id) continue;
      final first = records[firstId]!;
      final previous = (first['rows'] as List).cast<Map>();
      final incoming = (row['rows'] as List).cast<Map>();
      first['rows'] = [
        for (final r in previous)
          {...r, 'sourceCenterId': r['sourceCenterId'] ?? firstId},
        for (final r in incoming)
          {...r, 'sourceCenterId': r['sourceCenterId'] ?? id},
      ];
      records.remove(id);
    }
  }

  final Map<String, Map<String, dynamic>> records;

  Iterable<LocationRecord> get markers => records.values
      .where((row) => row['kind'] != 'event_context')
      .map(_marker);

  Iterable<LocationRecord> get eventMarkers => records.values
      .where((row) => row['kind'] == 'event_context')
      .map(_marker);

  LocationRecord _marker(Map<String, dynamic> row) {
    final spawns = (row['rows'] as List).cast<Map>();
    bool possibleNg(Map spawn) {
      final ng = spawn['ng'] as Map?;
      return ng != null &&
          (ng['maxNgPlus'] == null || (ng['maxNgPlus'] as int) >= 1);
    }

    bool exclusiveNg(Map spawn) =>
        ((spawn['ng'] as Map?)?['minNgPlus'] as int? ?? 0) > 0;
    final hasNg = spawns.any(possibleNg);
    final exclusive = spawns.isNotEmpty && spawns.every(exclusiveNg);
    final minimum = exclusive
        ? spawns
              .map((s) => (s['ng'] as Map)['minNgPlus'] as int)
              .reduce((a, b) => a < b ? a : b)
        : null;
    final mixed =
        hasNg &&
        (spawns.any((s) => !possibleNg(s)) ||
            (spawns.any(exclusiveNg) && !exclusive));
    return LocationRecord(
      id: row['id'] as String,
      targetType: MapTargetType.creature,
      targetId: row['target'] as String,
      layer: MapLayer.surface,
      u: (row['u'] as num).toDouble(),
      v: (row['v'] as num).toDouble(),
      type: row['kind'] as String,
      ngPlusMin: minimum,
      ngPlusExclusive: exclusive,
      ngPlusConditional: hasNg,
      ngPlusMixed: mixed,
      conditional: (row['rows'] as List).any(
        (r) =>
            (r['condition'] as Object?) != null &&
                r['condition'].toString() != '{}' ||
            r['variant'] == true,
      ),
    );
  }

  bool hasCreature(String id) => creatureIds.contains(id);

  static const creatureIds = <String>{
    'g1_antlion',
    'g1_aphid',
    'g1_arc_r',
    'g1_assistant_manager',
    'g1_bee',
    'g1_black_ant_queen',
    'g1_black_ox_beetle',
    'g1_black_soldier_ant',
    'g1_black_widow',
    'g1_black_widowling',
    'g1_black_worker_ant',
    'g1_bombardier_beetle',
    'g1_crow',
    'g1_director_schmector',
    'g1_diving_bell_spider',
    'g1_dust_mite',
    'g1_fire_ant_queen',
    'g1_fire_soldier_ant',
    'g1_fire_worker_ant',
    'g1_firefly',
    'g1_gnat',
    'g1_green_shield_bug',
    'g1_grub',
    'g1_hedge_broodmother',
    'g1_infected_ant',
    'g1_infected_ant_queen',
    'g1_infected_broodmother',
    'g1_infected_gnat',
    'g1_infected_ladybug',
    'g1_infected_larva',
    'g1_infected_mite',
    'g1_infected_soldier_ant',
    'g1_infected_weevil',
    'g1_infected_wolf_spider',
    'g1_koi_fish',
    'g1_ladybird',
    'g1_ladybird_larva',
    'g1_ladybug',
    'g1_larva',
    'g1_lawn_mite',
    'g1_mant',
    'g1_mantis',
    'g1_meaty_gnat',
    'g1_mosquito',
    'g1_moth',
    'g1_orb_weaver',
    'g1_orb_weaver_jr',
    'g1_red_ant_queen',
    'g1_red_soldier_ant',
    'g1_red_worker_ant',
    'g1_roly_poly',
    'g1_ruz_t',
    'g1_scarab',
    'g1_sickly_roly_poly',
    'g1_spiderling',
    'g1_spiny_water_flea',
    'g1_stinkbug',
    'g1_tadpole',
    'g1_tayz_t',
    'g1_termite_king',
    'g1_termite_soldier',
    'g1_termite_worker',
    'g1_tick',
    'g1_tiger_mosquito',
    'g1_wasp',
    'g1_wasp_drone',
    'g1_wasp_queen',
    'g1_water_boatman',
    'g1_water_flea',
    'g1_weevil',
    'g1_wolf_spider',
  };
}

class G1EncounterRepository {
  static Future<G1EncounterData>? _cache;
  static Future<G1EncounterData> load() => _cache ??= _load();
  static Future<G1EncounterData> _load() async {
    final data = await Future.wait([
      rootBundle.loadString('assets/data/g1_encounter_centers_v1.json'),
      rootBundle.loadString(
        'assets/data/g1_encounter_waypoint_overlay_v4.json',
      ),
    ]);
    return G1EncounterData(
      jsonDecode(data[0]) as List<dynamic>,
      jsonDecode(data[1]) as Map<String, dynamic>,
    );
  }
}
