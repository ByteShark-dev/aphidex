import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:aphidex/services/g1_weapon_simulator.dart';
import 'package:aphidex/services/g2_weapon_simulator.dart';
import 'package:aphidex/services/recommendation_model_codec.dart';
import 'package:aphidex/services/weapon_recommendations_v2.dart';
import 'package:aphidex/services/weapon_simulation_recommendations.dart';

Map<String, dynamic> model(String game, String id) {
  final bytes = File('assets/data/weapon_models_v2/$game/$id.axm')
      .readAsBytesSync();
  return decodeRecommendationModel(
    bytes.buffer.asByteData(bytes.offsetInBytes, bytes.lengthInBytes),
  );
}

Map<String, dynamic> constants(String game) => jsonDecode(
  File('assets/data/weapon_models_v2/$game/constants.json').readAsStringSync(),
) as Map<String, dynamic>;
Map<String, dynamic> plan(Map<String, dynamic> p, Map c) => (p['plans'] as List)
    .cast<Map>()
    .firstWhere(
      (r) =>
          r['weapon'] == c['weapon'] &&
          r['ammo'] == c['ammo'] &&
          r['mode'] == c['mode'] &&
          r['route'] == c['route'] &&
          r['flavor'] == c['flavor'],
    )
    .cast<String, dynamic>();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('selected medium resolves only the matching source profile', () async {
    final pending = await WeaponSimulationRepository.encounter(
      'g2',
      'g2_toe_biter',
    );
    expect(pending['contextRequired'], isTrue);
    final surface = await WeaponSimulationRepository.encounter(
      'g2',
      'g2_toe_biter',
      'surface',
    );
    final water = await WeaponSimulationRepository.encounter(
      'g2',
      'g2_toe_biter',
      'underwater',
    );
    expect(surface['modelId'], 'g2_toe_biter@surface');
    expect(water['modelId'], 'g2_toe_biter@underwater');
    expect(surface['medium'], 'surface');
    expect(water['medium'], 'underwater');
    final gap = await WeaponSimulationRepository.encounter(
      'g2',
      'g2_toe_biter_nymph',
      'underwater',
    );
    expect(gap['gaps'], contains('aquatic_speed_not_serialized'));
  });

  test('base and maximum run the selected legal configurations', () {
    final opts = WeaponOptions.fromJson(
      jsonDecode(
        File('assets/data/recommendations_v2/g1/options.json')
            .readAsStringSync(),
      ) as Map<String, dynamic>,
    );
    final subset = WeaponOptions(
      opts.game,
      {'SpearTier3': opts.weapons['SpearTier3']!},
      opts.rolls,
      opts.modeledRolls,
      opts.ammoTiers,
      opts.encounterIds,
    );
    final target = model('g1', 'g1_red_soldier_ant')
      ..['constants'] = constants('g1');
    const engine = WeaponSimulationEngine();
    final base = engine.recommend(
      encounter: target,
      options: subset,
      mode: WeaponRecommendationMode.base,
      medium: 'surface',
    );
    final maximum = engine.recommend(
      encounter: target,
      options: subset,
      mode: WeaponRecommendationMode.maximum,
      medium: 'surface',
    );
    expect(base.single.level, 0);
    expect(maximum.single.level, 9);
    expect(base.single.cases, greaterThan(0));
    expect(maximum.single.cases, greaterThan(0));
  });

  test('G1 V0.5.1 numeric reference cases', () {
    final sim = G1WeaponSimulator(constants('g1'));
    final cases = jsonDecode(
      File('test/fixtures/weapon_g1_numeric.json').readAsStringSync(),
    ) as List;
    final targets = <String, Map<String, dynamic>>{};
    for (final c in cases.cast<Map>()) {
      final p = targets.putIfAbsent(
        c['target'] as String,
        () => model('g1', c['target'] as String),
      );
      final row = plan(p, c);
      final rolls = row['rollSet'] == null
          ? <String, dynamic>{}
          : (p['rollSets'] as List)[row['rollSet'] as int];
      final actual = sim.simulate(
        p,
        {...row, 'rolls': rolls},
        level: c['level'] as int,
        ng: c['ng'] as int,
        healthPolicy: c['health'] as String,
        rolls: List<String>.from(c['rolls'] as List),
      );
      final expected = c['ttk'] as num?;
      expect(
        actual,
        expected == null ? isNull : closeTo(expected.toDouble(), .00001),
        reason: '$c',
      );
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('G2 V10.4 numeric reference cases', () {
    final sim = G2WeaponSimulator(constants('g2'));
    final cases = jsonDecode(
      File('test/fixtures/weapon_g2_numeric.json').readAsStringSync(),
    ) as List;
    final targets = <String, Map<String, dynamic>>{};
    for (final c in cases.cast<Map>()) {
      final p = targets.putIfAbsent(
        c['target'] as String,
        () => model('g2', c['target'] as String),
      );
      final row = plan(p, c);
      final charge = c['mode'] != 'normal' || row['ranged'] == true
          ? null
          : (p['plans'] as List)
                .cast<Map>()
                .where(
                  (r) =>
                      r['weapon'] == c['weapon'] &&
                      r['ammo'] == c['ammo'] &&
                      r['mode'] == 'charged' &&
                      r['route'] == c['route'] &&
                      r['flavor'] == c['flavor'],
                )
                .firstOrNull
                ?.cast<String, dynamic>();
      final actual = sim.simulate(
        p,
        row,
        level: c['level'] as int,
        tier: c['tier'] as int,
        baseRate: (c['base_rate'] as num).toDouble(),
        tierRule: c['tier_rule'] as String,
        order: c['order'] as String,
        projectileScope: c['projectile_scope'] as String,
        scenario: c['scenario'] as String? ?? 'balanced',
        chargePlan: charge,
      );
      final expected = c['ttk'] as num?;
      expect(
        actual,
        expected == null ? isNull : closeTo(expected.toDouble(), .001),
        reason: '$c',
      );
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('arbitrary owned levels and copies use simulation, retaining unsupported effects', () {
    final raw = jsonDecode(
      File('assets/data/recommendations_v2/g1/options.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final opts = WeaponOptions.fromJson(raw);
    final target = model('g1', 'g1_red_soldier_ant')
      ..['constants'] = constants('g1');
    final w = opts.weapons['SpearTier3']!;
    final route = w.routes('surface').first;
    WeaponChoice choice(String id) => WeaponChoice(
      instanceId: id,
      weapon: w.id,
      level: 7,
      tier: w.originalTier,
      flavor: w.flavors(0, 7).first,
      ammo: route['ammo'] as String,
      attackMode: route['attack_mode'] as String,
      attackRoute: route['attack_route'] as String,
    );
    const engine = WeaponSimulationEngine();
    final rows = engine.recommend(
      encounter: target,
      options: opts,
      mode: WeaponRecommendationMode.equipment,
      medium: 'surface',
      profiles: [choice('one'), choice('two')],
    );
    expect(rows.map((r) => r.instanceId), unorderedEquals(['one', 'two']));
    expect(rows.every((r) => r.level == 7 && r.cases > 0), isTrue);
    expect(rows.first.fastest, isNotNull);
    expect(
      engine.recommend(
        encounter: target,
        options: opts,
        mode: WeaponRecommendationMode.base,
        medium: 'underwater',
      ),
      isEmpty,
    );
    final infused = opts.weapons['InfusedSword']!,
        ir = infused.routes('surface').first;
    final unknown = opts.rolls.firstWhere(
      (r) => !opts.modeledRolls.contains(r),
    );
    final unmodeled = WeaponChoice(
      instanceId: 'infused',
      weapon: infused.id,
      level: 15,
      tier: infused.originalTier,
      flavor: infused.flavors(4, 15).first,
      ammo: ir['ammo'] as String,
      attackMode: ir['attack_mode'] as String,
      attackRoute: ir['attack_route'] as String,
      rolls: [unknown, opts.modeledRolls.first],
    );
    final kept = engine
        .recommend(
          encounter: target,
          options: opts,
          mode: WeaponRecommendationMode.equipment,
          medium: 'surface',
          ng: 4,
          profiles: [unmodeled],
        )
        .single;
    expect(kept.instanceId, 'infused');
    expect(kept.group, 'unmodeled');
    expect(kept.cases, 0);
  });

  test('G2 owned tier and forge are evaluated independently', () {
    final opts = WeaponOptions.fromJson(
      jsonDecode(
        File('assets/data/recommendations_v2/g2/options.json')
            .readAsStringSync(),
      ) as Map<String, dynamic>,
    );
    final target = model('g2', 'g2_rust_beetle')
      ..['constants'] = constants('g2');
    final w = opts.weapons['AntClub']!, route = w.routes('surface').first;
    final choice = WeaponChoice(
      instanceId: 'upgraded',
      weapon: w.id,
      level: 4,
      tier: w.tiers.last,
      flavor: w.flavors(0, 4).last,
      ammo: route['ammo'] as String,
      attackMode: route['attack_mode'] as String,
      attackRoute: route['attack_route'] as String,
    );
    final result = const WeaponSimulationEngine()
        .recommend(
          encounter: target,
          options: opts,
          mode: WeaponRecommendationMode.equipment,
          medium: 'surface',
          profiles: [choice],
        )
        .single;
    expect(result.tier, choice.tier);
    expect(result.level, 4);
    expect(result.cases, 16);
    expect(result.fastest, isNotNull);
    final perfectRoute = w
        .routes('surface')
        .firstWhere((r) => r['attack_mode'] == 'perfect');
    final perfect = WeaponChoice(
      instanceId: 'perfect',
      weapon: w.id,
      level: 0,
      tier: w.originalTier,
      flavor: 'base',
      ammo: perfectRoute['ammo'] as String,
      attackMode: 'perfect',
      attackRoute: perfectRoute['attack_route'] as String,
    );
    final conditional = const WeaponSimulationEngine()
        .recommend(
          encounter: target,
          options: opts,
          mode: WeaponRecommendationMode.equipment,
          medium: 'surface',
          profiles: [perfect],
        )
        .single;
    expect(conditional.group, 'conditional');
  });

  test('invalid containers are rejected', () {
    expect(() => decodeRecommendationModel(ByteData(4)), throwsFormatException);
    final bytes = Uint8List.fromList([65, 88, 77, 49, 1, 0, 0, 0, 1, 0, 0, 0]);
    expect(
      () => decodeRecommendationModel(bytes.buffer.asByteData()),
      throwsFormatException,
    );
  });
}
