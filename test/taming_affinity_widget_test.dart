import 'dart:io';

import 'package:aphidex/data/content_repositories.dart';
import 'package:aphidex/data/enemy_repository.dart';
import 'package:aphidex/models/creature_combat_context.dart';
import 'package:aphidex/models/enemy.dart';
import 'package:aphidex/services/weapon_affinity_recommendations.dart';
import 'package:aphidex/services/weapon_recommendations_v2.dart';
import 'package:aphidex/services/weapon_simulation_recommendations.dart';
import 'package:aphidex/widgets/weapon_recommendations_section_v2.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late Enemy enemy;
  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('aphidex-affinity-widget');
    Hive.init(temp.path);
    await Hive.openBox('aphidex');
    enemy = await EnemyRepository.loadDetail(
      'g2',
      'g2_ogrr_northern_scorpion',
      'en',
    );
    await WeaponRecommendationRepository.options('g2');
    await CombatRecommendationRepository.load();
    for (final id in ['fresh', 'sour', 'spicy']) {
      await WeaponSimulationRepository.variant('g2', enemy.id, infusionId: id);
    }
  });
  tearDownAll(() async {
    await Hive.close();
    await temp.delete(recursive: true);
  });

  test(
    'owned affinity retains the exact saved configuration and rejects incompatible routes',
    () async {
      final options = await WeaponRecommendationRepository.options('g2');
      final catalog = await CombatRecommendationRepository.load();
      final profile = (await WeaponSimulationRepository.variantProfiles())
          .resolve(enemy.id, infusionId: 'fresh')!;
      final base = weaponAffinities(
        profile: profile,
        catalog: catalog,
        options: options,
        medium: 'surface',
        mode: WeaponRecommendationMode.base,
        owned: const [],
      );
      final choice = base.first.choice;
      final owned = WeaponChoice(
        instanceId: 'owned',
        weapon: choice.weapon,
        level: choice.level,
        tier: choice.tier,
        flavor: choice.flavor,
        ammo: choice.ammo,
        attackMode: choice.attackMode,
        attackRoute: choice.attackRoute,
      );
      final results = weaponAffinities(
        profile: profile,
        catalog: catalog,
        options: options,
        medium: 'surface',
        mode: WeaponRecommendationMode.equipment,
        owned: [owned],
      );
      expect(results.single.choice.instanceId, 'owned');
      expect(
        weaponAffinities(
          profile: profile,
          catalog: catalog,
          options: options,
          medium: 'underwater',
          mode: WeaponRecommendationMode.equipment,
          owned: [owned],
        ),
        isEmpty,
      );
    },
  );

  for (final (locale, label) in [
    (const Locale('en'), 'Direct affinity'),
    (const Locale('es'), 'Afinidad directa'),
    (const Locale('ru'), 'Прямая уязвимость'),
    (const Locale('pt', 'BR'), 'Afinidade direta'),
  ]) {
    testWidgets('variant recommendation $locale in portrait and landscape', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Widget app(String infusion) => MaterialApp(
        locale: locale,
        supportedLocales: const [
          Locale('en'),
          Locale('es'),
          Locale('ru'),
          Locale('pt', 'BR'),
        ],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          body: SingleChildScrollView(
            child: WeaponRecommendationsSection(
              enemy: enemy,
              combatContext: CreatureCombatContext(
                enemy,
                infusion: enemy.infusions.singleWhere((i) => i.id == infusion),
              ),
            ),
          ),
        ),
      );
      Future<void> settleData() async {
        for (var i = 0; i < 25 && find.text(label).evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpWidget(app('fresh'));
      await tester.pump();
      final title = find.byType(WeaponRecommendationsSection);
      expect(title, findsOneWidget);
      await tester.tap(find.byType(ListTile).first);
      await settleData();
      expect(find.text(label), findsOneWidget);
      expect(find.byType(ChoiceChip), findsWidgets);
      expect(
        find.textContaining('Entorno de combate sin resolver'),
        findsNothing,
      );
      expect(find.textContaining('No modeled result'), findsNothing);
      tester.view.physicalSize = const Size(1000, 650);
      await tester.pumpWidget(app('sour'));
      await settleData();
      expect(find.text(label), findsOneWidget);
      await tester.pumpWidget(app('spicy'));
      await settleData();
      expect(find.text(label), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
