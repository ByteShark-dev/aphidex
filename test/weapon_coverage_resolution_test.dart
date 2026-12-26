import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:aphidex/services/weapon_simulation_recommendations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final manifest =
      jsonDecode(
            File(
              'assets/data/weapon_models_v2/coverage.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;
  final resolution = manifest['coverageResolution'] as Map;

  test('native evidence remains conditional and preserves source values', () {
    final native = resolution['g1Native'] as Map;
    expect(native.keys.toSet(), {
      'BossIBMBombGlove',
      'InfusedBombGlove',
      'StaffAntQueen',
      'StaffMint',
      'StaffSpicy',
    });
    expect((native['StaffSpicy'] as Map)['chargedDamage'], 235);
    expect((native['StaffMint'] as Map)['loops'], isTrue);
    for (final value in native.values.cast<Map>()) {
      expect(value['classification'], 'conditional_native_hit');
      expect(value['normalDamage'], greaterThan(0));
      expect(value['missing'], isNotEmpty);
      expect(value['segmentHitOffsets'], isNotEmpty);
    }
  });

  test('consumables and utility never become reusable timed profiles', () {
    final special = resolution['g2Special'] as Map;
    for (final id in ['BombGas', 'BombSour', 'BombSourUnique']) {
      expect((special[id] as Map)['classification'], 'consumable');
    }
    expect((special['PaintGun'] as Map)['classification'], 'utility');
    expect(
      (special['RomanCandle'] as Map)['classification'],
      'cadence_pending',
    );
    expect((special['RomanCandle'] as Map)['missing'], isNotEmpty);
    expect(
      (manifest['g2'] as Map)['weaponGaps'].keys,
      containsAll(special.keys),
    );
  });

  test('every unresolved identity has explicit evidence requirements', () {
    for (final game in ['g1', 'g2']) {
      final gaps = (manifest[game] as Map)['gaps'] as Map;
      final details = resolution['${game}Gaps'] as Map;
      expect(details.keys.toSet(), gaps.keys.toSet());
      for (final id in gaps.keys) {
        expect((details[id] as Map)['reasons'], gaps[id]);
        expect((details[id] as Map)['required'], isNotEmpty);
      }
      expect(
        (resolution['${game}Variants'] as Map).keys.toSet(),
        ((manifest[game] as Map)['unresolvedVariants'] as Map).keys.toSet(),
      );
    }
  });

  test(
    'noncombat and unresolved variants do not fall back to a combat model',
    () async {
      final dummy = await WeaponSimulationRepository.encounter('g1', 'g1_crow');
      expect(dummy['plans'], isNull);
      expect(
        (dummy['coverageDetails'] as Map)['reasons'],
        contains('dummy_without_combat_profile'),
      );
      final variant = await WeaponSimulationRepository.encounter(
        'g2',
        'g2_ogrr_wolf_spider',
      );
      expect(variant['variantDetails'], isNotNull);
      final unknown = await WeaponSimulationRepository.encounter(
        'g2',
        'g2_ogrr_wolf_spider@fresh',
      );
      expect(unknown['plans'], isNull);
    },
  );
}
