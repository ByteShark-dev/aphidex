import 'dart:convert';
import 'dart:io';

import 'package:aphidex/data/search_text.dart';
import 'package:aphidex/i18n/app_localizations.dart';
import 'package:aphidex/models/creature_combat_context.dart';
import 'package:aphidex/models/enemy.dart';
import 'package:aphidex/models/game_pick.dart';
import 'package:aphidex/models/combat_recommendation.dart';
import 'package:aphidex/models/equipment.dart';
import 'package:aphidex/services/recommendation_engine.dart';
import 'package:aphidex/services/damage_calculation_engine.dart';
import 'package:aphidex/widgets/game_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Enemy loadEnemy(String id) => Enemy.fromJson(
  jsonDecode(
        File('assets/data/creatures/en/details/$id.json').readAsStringSync(),
      )
      as Map<String, dynamic>,
);

void main() {
  test('search ignores accents, case and identifier separators', () {
    expect(matchesSearch('avispa', ['Avispa C.R.O.']), isTrue);
    expect(matchesSearch('acido', ['Ácido']), isTrue);
    expect(matchesSearch('еж', ['Ёж']), isTrue);
    expect(matchesSearch('orc wasp', ['g2_orc_wasp']), isTrue);
    expect(matchesSearch('spicy', ['Fresh']), isFalse);
  });

  test('wasp encounter and base restore their own health and identity', () {
    final enemy = loadEnemy('g2_orc_wasp');
    final base = CreatureCombatContext(enemy);
    final named = CreatureCombatContext(
      enemy,
      encounter: enemy.encounterVariants.first,
    );
    final raid = CreatureCombatContext(
      enemy,
      encounter: enemy.encounterVariants.last,
    );
    expect(base.health?.value, 1075);
    expect(named.health?.value, 1375);
    expect(raid.health?.value, 1075);
    expect({base.identity, named.identity, raid.identity}, hasLength(3));
    expect(CreatureCombatContext(enemy).health?.value, 1075);
  });

  test('termite infusions resolve separate weaknesses and resistance', () {
    final enemy = loadEnemy('g2_ogre_termite_king');
    const thresholds = EffectivenessThresholds(
      excellent: 1.5,
      strong: 1.15,
      neutral: .85,
      weak: .5,
    );
    const damage = DamageCalculationEngine(thresholds);
    for (final (id, weak, resisted) in [
      ('fresh', 'sour', 'fresh'),
      ('sour', 'spicy', 'sour'),
      ('spicy', 'fresh', 'spicy'),
      ('fresh', 'sour', 'fresh'),
    ]) {
      final infusion = enemy.infusions.firstWhere((value) => value.id == id);
      final context = CreatureCombatContext(enemy, infusion: infusion);
      expect(
        context.elementalWeaknesses.any(
          (v) => v.type == weak && v.bonusPct == 50,
        ),
        isTrue,
      );
      expect(context.isImmune(resisted), isTrue);
      final result = damage.calculate(
        enemy: enemy,
        context: context,
        baseDamage: 100,
        element: resisted,
      );
      expect(result.generalDamage, 0);
      final advantage = damage.calculate(
        enemy: enemy,
        context: context,
        baseDamage: 100,
        element: weak,
      );
      expect(advantage.generalDamage, greaterThan(100));
    }
  });

  test('recommendation reasons use the same infusion as damage', () {
    final enemy = loadEnemy('g2_ogre_termite_king');
    final weapon = EquipmentItem.fromJson({
      'id': 'test_weapon',
      'domain': 'weapon',
      'name': {'en': 'Test'},
      'icon': '',
      'normalizedType': 'weapon',
      'normalizedSubtype': 'spear',
      'classificationSource': 'test',
      'classificationFallbackUsed': false,
      'acquisition': {'status': 'unresolved_acquisition'},
    });
    const profile = CombatWeaponProfile(
      id: 'test_weapon',
      tier: 1,
      shieldCompatible: false,
      attacks: [
        CombatAttackProfile(
          base: CombatDamageState(damage: 100, element: 'fresh'),
          charged: CombatDamageState(),
          perfect: CombatDamageState(),
        ),
      ],
    );
    const thresholds = EffectivenessThresholds(
      excellent: 1.5,
      strong: 1.15,
      neutral: .85,
      weak: .5,
    );
    final engine = RecommendationEngine(
      combat: const CombatRecommendationCatalog(
        qaStatus: 'PASS',
        maxEnhancementLevel: 3,
        thresholds: thresholds,
        weapons: [profile],
        shields: [],
        projectiles: [],
      ),
      equipment: EquipmentCatalog(items: [weapon], armorSets: const []),
    );
    final fresh = enemy.infusions.firstWhere((value) => value.id == 'fresh');
    final sour = enemy.infusions.firstWhere((value) => value.id == 'sour');
    final blocked = engine.recommend(enemy, infusion: fresh).single;
    expect(blocked.damage.generalDamage, 0);
    expect(
      blocked.reasons.any(
        (r) =>
            r.kind == RecommendationReasonKind.resistance && r.value == 'fresh',
      ),
      isTrue,
    );
    expect(
      blocked.reasons.any(
        (r) =>
            r.kind == RecommendationReasonKind.weakness && r.value == 'fresh',
      ),
      isFalse,
    );
    final changed = engine.recommend(enemy, infusion: sour).single;
    expect(changed.damage.generalDamage, greaterThan(0));
    expect(
      engine.recommend(enemy, infusion: fresh).single.damage.generalDamage,
      0,
    );
  });

  for (final locale in const [
    Locale('es'),
    Locale('en'),
    Locale('ru'),
    Locale('pt', 'BR'),
  ]) {
    testWidgets(
      'game selector exposes current selection and changes scope ${locale.languageCode}',
      (tester) async {
        GamePick? picked;
        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: GameSelector(
                selected: GamePick.g1,
                onSelected: (value) => picked = value,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(GameSelector));
        await tester.pumpAndSettle();
        expect(find.byType(GameSelectionSheet), findsOneWidget);
        await tester.tap(find.text('Grounded 2'));
        await tester.pumpAndSettle();
        expect(picked, GamePick.g2);
      },
    );
  }
}
