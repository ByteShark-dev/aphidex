import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/location.dart';

/// Static level-relative encounter centers. Conditions remain separate per row.
class G1EncounterData {
  G1EncounterData(List<dynamic> raw)
    : records = {
        for (final row in raw.cast<Map<String, dynamic>>())
          row['id'] as String: row,
      };

  final Map<String, Map<String, dynamic>> records;

  Iterable<LocationRecord> get markers => records.values.map((row) {
    final spawns = (row['rows'] as List).cast<Map>();
    final hasNg = spawns.any((spawn) => spawn['ng'] != null);
    // Only a row without an NG+ condition establishes a mixed center.
    // The comparison semantics do not establish a minimum.
    final mixed = hasNg && spawns.any((spawn) => spawn['ng'] == null);
    return LocationRecord(
      id: row['id'] as String,
      targetType: MapTargetType.creature,
      targetId: row['target'] as String,
      layer: MapLayer.surface,
      u: (row['u'] as num).toDouble(),
      v: (row['v'] as num).toDouble(),
      type: row['kind'] as String,
      ngPlusConditional: hasNg,
      ngPlusMixed: mixed,
      conditional: (row['rows'] as List).any(
        (r) =>
            (r['condition'] as Object?) != null &&
                r['condition'].toString() != '{}' ||
            r['variant'] == true,
      ),
    );
  });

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
  static Future<G1EncounterData> _load() async => G1EncounterData(
    jsonDecode(
          await rootBundle.loadString(
            'assets/data/g1_encounter_centers_v1.json',
          ),
        )
        as List<dynamic>,
  );
}
