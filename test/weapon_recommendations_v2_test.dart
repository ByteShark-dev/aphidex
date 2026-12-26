import 'package:flutter_test/flutter_test.dart';

import 'package:aphidex/services/weapon_recommendations_v2.dart';

WeaponOptions options() => WeaponOptions.fromJson({
  'game': 'g1',
  'roll_pool': ['a', 'b', 'c'],
  'modeled_roll_pool': ['a', 'b'],
  'ammo_tiers': {'arrow': 2},
  'weapons': [
    {
      'id': 'spear',
      'original_tier': 2,
      'valid_tiers': [2],
      'infused': false,
      'level_paths_by_ng': {
        '0': {
          '0': ['base'],
          '9': ['fire'],
        },
      },
      'routes_by_medium': {
        'surface': [
          {'ammo': '', 'attack_mode': 'normal', 'attack_route': 'hit'},
          {'ammo': '', 'attack_mode': 'perfect', 'attack_route': 'perfectHit'},
        ],
        'underwater': [],
      },
    },
    {
      'id': 'infused',
      'original_tier': 4,
      'valid_tiers': [4],
      'infused': true,
      'level_paths_by_ng': {
        '4': {
          '0': ['base'],
          '15': ['fire'],
        },
      },
      'routes_by_medium': {
        'surface': [
          {'ammo': '', 'attack_mode': 'normal', 'attack_route': 'hit'},
        ],
        'underwater': [],
      },
    },
  ],
});

WeaponChoice choice(
  String id, {
  String weapon = 'spear',
  int level = 0,
  int tier = 2,
  String flavor = 'base',
  List<String> rolls = const [],
}) => WeaponChoice(
  instanceId: id,
  weapon: weapon,
  level: level,
  tier: tier,
  flavor: flavor,
  ammo: '',
  attackMode: 'normal',
  attackRoute: 'hit',
  rolls: rolls,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const engine = WeaponRecommendationEngine();
  final data = <String, dynamic>{
    'medium': 'surface',
    '0:base': [
      [0, 0, 2, 'base', 0, 0, 2, 2, 5.0, 7.0],
    ],
    '0:maximum': [
      [0, 9, 2, 'fire', 0, 0, 2, 1, 3.0, 4.0],
    ],
    '4:owned': [
      [
        1,
        15,
        4,
        'fire',
        0,
        0,
        2,
        2,
        2.0,
        3.0,
        ['a', 'b'],
      ],
    ],
  };

  test(
    'base and maximum keep different levels and preserve sensitivity counts',
    () {
      final base = engine.recommend(
        encounter: data,
        options: options(),
        mode: WeaponRecommendationMode.base,
        medium: 'surface',
      );
      final max = engine.recommend(
        encounter: data,
        options: options(),
        mode: WeaponRecommendationMode.maximum,
        medium: 'surface',
      );
      expect(base.single.level, 0);
      expect(base.single.robust, isTrue);
      expect(max.single.level, 9);
      expect(max.single.robust, isFalse);
      expect(max.single.fastest, 3);
    },
  );

  test('owned copies remain independent and do not require a winning rank', () {
    final rows = engine.recommend(
      encounter: data,
      options: options(),
      mode: WeaponRecommendationMode.equipment,
      medium: 'surface',
      profiles: [choice('first'), choice('second')],
    );
    expect(rows.map((r) => r.instanceId), unorderedEquals(['first', 'second']));
    expect(
      engine.recommend(
        encounter: data,
        options: options(),
        mode: WeaponRecommendationMode.equipment,
        medium: 'surface',
      ),
      isEmpty,
    );
  });

  test(
    'legal unmodeled rolls remain selectable but cannot produce a score',
    () {
      final valid = choice(
        'a',
        weapon: 'infused',
        level: 15,
        tier: 4,
        flavor: 'fire',
        rolls: ['a', 'c'],
      );
      expect(options().valid(valid, 4, 'surface'), isTrue);
      expect(options().valid(valid, 3, 'surface'), isFalse);
      expect(
        engine.recommend(
          encounter: data,
          options: options(),
          ng: 4,
          mode: WeaponRecommendationMode.equipment,
          medium: 'surface',
          profiles: [valid],
        ),
        isEmpty,
      );
      final modeled = choice(
        'b',
        weapon: 'infused',
        level: 15,
        tier: 4,
        flavor: 'fire',
        rolls: ['b', 'a'],
      );
      expect(
        engine
            .recommend(
              encounter: data,
              options: options(),
              ng: 4,
              mode: WeaponRecommendationMode.equipment,
              medium: 'surface',
              profiles: [modeled],
            )
            .single
            .instanceId,
        'b',
      );
    },
  );

  test(
    'medium, perfect charge and invalid progression do not silently transfer',
    () {
      expect(
        engine.recommend(
          encounter: data,
          options: options(),
          mode: WeaponRecommendationMode.base,
          medium: 'underwater',
        ),
        isEmpty,
      );
      expect(options().valid(choice('a'), 0, 'underwater'), isFalse);
      expect(
        options().valid(
          choice(
            'a',
            weapon: 'infused',
            tier: 4,
            level: 15,
            flavor: 'fire',
            rolls: ['a', 'a'],
          ),
          4,
          'surface',
        ),
        isFalse,
      );
      final conditional = {
        'medium': 'surface',
        '0:base': [
          [0, 0, 2, 'base', 1, 1, 1, 1, 2.0, 2.0],
        ],
      };
      expect(
        engine.recommend(
          encounter: conditional,
          options: options(),
          mode: WeaponRecommendationMode.base,
          medium: 'surface',
        ),
        isEmpty,
      );
      expect(
        engine.recommend(
          encounter: conditional,
          options: options(),
          mode: WeaponRecommendationMode.base,
          medium: 'surface',
          perfect: true,
        ),
        hasLength(1),
      );
    },
  );

  test(
    'bundled G1 and G2 data load and resolve representative estimates',
    () async {
      for (final pair in [('g1', 'g1_wolf_spider'), ('g2', 'g2_mosquito')]) {
        final catalog = await WeaponRecommendationRepository.options(pair.$1);
        final encounter = await WeaponRecommendationRepository.encounter(
          pair.$1,
          pair.$2,
        );
        expect(catalog.weapons.length, pair.$1 == 'g1' ? 74 : 58);
        expect(encounter['medium'], 'surface');
        expect(
          engine.recommend(
            encounter: encounter,
            options: catalog,
            mode: WeaponRecommendationMode.base,
            medium: 'surface',
          ),
          isNotEmpty,
        );
      }
    },
  );

  test(
    'uncovered encounters remain unavailable without loading missing assets',
    () async {
      final missing = await WeaponRecommendationRepository.encounter(
        'g2',
        'uncovered',
      );
      expect(missing['medium'], 'unknown');
      expect(
        (await WeaponRecommendationRepository.options('g2')).encounterIds,
        isNot(contains('uncovered')),
      );
    },
  );
  test('infused grades are relative to robust unrolled maximums', () {
    final reference = <String, dynamic>{
      'medium': 'surface',
      '4:maximum': [
        [0, 9, 2, 'fire', 0, 0, 2, 2, 10.0, 10.0],
        [1, 15, 4, 'fire', 0, 0, 2, 2, 12.0, 12.5],
      ],
    };
    expect(
      engine.infusedGrade(
        encounter: reference,
        options: options(),
        weapon: 'infused',
        medium: 'surface',
      ),
      'A',
    );
    expect(
      engine.infusedGrade(
        encounter: reference,
        options: options(),
        weapon: 'spear',
        medium: 'surface',
      ),
      isNull,
    );
  });
}
