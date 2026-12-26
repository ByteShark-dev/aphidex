import 'dart:io';

import 'package:hive/hive.dart';
import 'package:aphidex/data/content_repositories.dart';
import 'package:aphidex/data/defense_presentation.dart';
import 'package:aphidex/data/enemy_repository.dart';
import 'package:aphidex/data/g1_catalog_repository.dart';
import 'package:aphidex/data/g1_weapon_details.dart';
import 'package:aphidex/data/weapon_presentation.dart';
import 'package:aphidex/screens/defense_detail_screen.dart';
import 'package:aphidex/widgets/g1_weapon_attack_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory storage;
  setUpAll(() async {
    storage = await Directory.systemTemp.createTemp('aphidex-defense-handoff');
    Hive.init(storage.path);
    await Hive.openBox('aphidex');
  });
  tearDownAll(() async {
    await Hive.close();
    await storage.delete(recursive: true);
  });

  test(
    'G1 defense identities and scheduled estimates remain separate',
    () async {
      final index = await EnemyRepository.loadGame('g1', 'es');
      expect(
        index.where((e) => e.id == 'g1_super_mixr_defenses'),
        hasLength(1),
      );
      for (final id in [
        'g1_mixr_defenses',
        'g1_super_mixr_defenses',
        'g1_javamatic_cable_defense',
        'g1_spicy_coaltana_event',
      ]) {
        expect(index.singleWhere((e) => e.id == id).entryKind.name, 'defense');
      }
      expect(
        (await DefenseRepository.find('g1_mixr_defenses'))!.variants,
        hasLength(5),
      );
      expect(
        (await DefenseRepository.find('g1_super_mixr_defenses'))!.variants,
        hasLength(3),
      );
      expect(
        (await DefenseRepository.find(
          'g1_spicy_coaltana_event',
        ))!.variants.single.rewards.recipes.single.id,
        'KatanaSpicy',
      );
      final presentation = await DefensePresentation.load();
      expect(presentation.summaries, hasLength(14));
      for (final summary in presentation.summaries.values.cast<Map>()) {
        for (final scenario in (summary['scenarios'] as List).cast<Map>()) {
          expect(
            DefensePresentation.estimate(
              tier: scenario['maxKnownScheduledTier'] as int,
              weightedTotal: scenario['weightedTotal'] as num,
              weightedPeak60s: scenario['weightedPeak60s'] as num,
            ),
            scenario['estimatedDifficulty'],
          );
        }
      }
      expect(
        (presentation.summary('g1_javamatic')!['scenarios'] as List).map(
          (s) => s['configuredCount'],
        ),
        [55, 97, 104, 168],
      );
    },
  );

  test(
    'verified G1 weapons are searchable and profiles keep ammunition identity',
    () async {
      final details = await G1WeaponDetails.load();
      final catalog = await G1CatalogRepository.load();
      expect(details.weapons, hasLength(74));
      expect(
        details.weapons.values.cast<Map>().fold<int>(
          0,
          (count, w) => count + (w['profiles'] as List).length,
        ),
        322,
      );
      for (final id in details.weapons.keys) {
        expect(catalog.itemById(id)?['category'], 'weapon', reason: id);
      }
      final bow = details.weapon('Bow')!['profiles'] as List;
      expect(bow.any((p) => p['ammoId'] == 'ArrowPoison'), isTrue);
      expect(details.weapon('not_verified'), isNull);
    },
  );

  test(
    'G2 catalog and recommender use exact native names in supported locales',
    () async {
      final catalog = await EquipmentRepository.load();
      final bow = catalog.items.singleWhere((item) => item.id == 'BowCricket');
      expect(bow.name.resolve('es'), 'Arco de laúd de grillo');
      expect(bow.name.resolve('en'), 'Cricket Lute Bow');
      expect(
        WeaponPresentation.item('g2', 'BowSpiderOrbUnique', 'es'),
        'Aguijonazo',
      );
      expect(
        WeaponPresentation.preferredWeaponName('g1', 'BowCricket', 'es'),
        isNull,
      );
      expect(
        WeaponPresentation.preferredWeaponName('g2', 'BowCricket', 'ru'),
        isNull,
      );
    },
  );

  testWidgets('JavaMatic player selection updates the schedule summary', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await DefensePresentation.load();
      await DefenseRepository.loadG1();
      await EnemyRepository.loadGame('g1', 'en');
    });
    await tester.pumpWidget(
      const MaterialApp(
        home: DefenseDetailScreen(defenseId: 'g1_javamatic_cable_defense'),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Configured attackers · 55'), findsOneWidget);
    await tester.ensureVisible(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('4').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Configured attackers · 168'), findsOneWidget);
    expect(find.textContaining('Three cables · 50 hits each'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final locale in [
    const Locale('en'),
    const Locale('es'),
    const Locale('ru'),
    const Locale('pt', 'BR'),
  ]) {
    testWidgets('G1 attack profiles and defense selection render in $locale', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await DefensePresentation.load();
        await DefenseRepository.loadG1();
        await EnemyRepository.loadGame('g1', locale.languageCode);
        await G1WeaponDetails.load();
      });
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          supportedLocales: const [
            Locale('en'),
            Locale('es'),
            Locale('ru'),
            Locale('pt', 'BR'),
          ],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: const DefenseDetailScreen(defenseId: 'g1_mixr_defenses'),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byType(DropdownButtonFormField<int>), findsOneWidget);
      expect(find.textContaining('MIX.R'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          supportedLocales: const [
            Locale('en'),
            Locale('es'),
            Locale('ru'),
            Locale('pt', 'BR'),
          ],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: G1WeaponAttackSection(
              id: 'AntClub',
              language: locale.languageCode,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ExpansionTile).first);
      await tester.pumpAndSettle();
      expect(find.byType(Card), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    });
  }
}
