import 'dart:io';

import 'package:aphidex/data/weapon_route_eligibility.dart';
import 'package:aphidex/models/defense_event.dart';
import 'package:aphidex/services/defense_loadout_coverage.dart';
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
  late WeaponOptions options;
  late Map<String, dynamic> ant;
  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('aphidex-ammo-test');
    Hive.init(temp.path);
    await Hive.openBox('aphidex');
    options = await WeaponRecommendationRepository.options('g2');
    ant = await WeaponSimulationRepository.encounter('g2', 'g2_red_worker_ant');
  });
  tearDownAll(() async {
    await Hive.close();
    await temp.delete(recursive: true);
  });

  WeaponChoice choice(String ammo) => WeaponChoice(
    instanceId: 'owned-bow',
    weapon: 'Bow',
    level: 0,
    tier: 1,
    flavor: 'base',
    ammo: ammo,
    attackMode: 'normal',
    attackRoute: 'projectile',
  );

  List<WeaponEstimate> rank(
    WeaponRecommendationMode mode, [
    List<WeaponChoice> profiles = const [],
  ]) => simulateWeaponRecommendations((
    encounter: ant,
    options: options,
    mode: mode,
    medium: 'surface',
    ng: 0,
    profiles: profiles,
    perfect: false,
  ));

  test(
    'projection preserves native options and only excludes exact G2 IDs',
    () async {
      final projected = practicalWeaponOptions(options);
      expect(
        projected.weaponList.map((w) => w.id),
        options.weaponList.map((w) => w.id),
      );
      expect(practicalWeaponOptions(projected).game, 'g2');
      for (final id in g2AmmoEvidenceGaps.keys) {
        expect(isPracticalWeaponRoute('g2', id), isFalse);
        expect(isPracticalWeaponRoute('g1', id), isTrue);
      }
      expect(isPracticalWeaponRoute('g2', ''), isTrue);
      expect(isPracticalWeaponRoute('g2', 'ArrowSour'), isTrue);
      for (final w in options.weaponList) {
        for (final medium in ['surface', 'underwater']) {
          final original = w.routes(medium);
          expect(projected.weapons[w.id]!.routes(medium), [
            for (final r in original)
              if (!g2AmmoEvidenceGaps.containsKey(r['ammo'])) r,
          ]);
        }
      }
      expect(
        options.weapons['Bow']!
            .routes('surface')
            .any((r) => r['ammo'] == 'ArrowBomb'),
        isTrue,
      );
      expect(projected.valid(choice('ArrowBomb'), 0, 'surface'), isFalse);
    },
  );

  test(
    'red worker ant ranks valid alternatives in base, maximum and owned modes',
    () {
      final raw = const WeaponSimulationEngine().recommend(
        encounter: ant,
        options: options,
        mode: WeaponRecommendationMode.base,
        medium: 'surface',
      );
      expect(raw, isNotEmpty);
      expect(raw.singleWhere((r) => r.weapon == 'Bow').ammo, 'ArrowBomb');
      for (final mode in [
        WeaponRecommendationMode.base,
        WeaponRecommendationMode.maximum,
      ]) {
        final results = rank(mode);
        expect(results, isNotEmpty);
        expect(
          results.every((r) => !g2AmmoEvidenceGaps.containsKey(r.ammo)),
          isTrue,
        );
        expect(results.any((r) => r.weapon == 'Bow'), isTrue);
      }
      final owned = rank(WeaponRecommendationMode.equipment, [
        choice('ArrowBomb'),
      ]);
      expect(owned, isEmpty);
      final valid = rank(WeaponRecommendationMode.equipment, [choice('Arrow')]);
      expect(valid, isNotEmpty);
      expect(valid.single.instanceId, 'owned-bow');
    },
  );

  test('defense coverage uses the same practical route selection', () async {
    final population = DefensePopulation.fromSources(
      game: 'g2',
      attackers: const [
        DefenseAttacker(
          technicalId: 'ant',
          publicId: 'g2_red_worker_ant',
          count: 3,
        ),
      ],
      groups: const [],
      declared: 3,
    );
    final result = await loadDefenseCoverage(
      game: 'g2',
      population: population,
      mode: WeaponRecommendationMode.base,
      profiles: const [],
    );
    expect(result.choices, isNotEmpty);
    expect(
      result.choices.every(
        (c) => !g2AmmoEvidenceGaps.containsKey(c.estimate.ammo),
      ),
      isTrue,
    );
    expect(result.covered, greaterThan(0));
  });

  testWidgets(
    'an existing excluded route remains saved until explicitly edited',
    (tester) async {
      await tester.runAsync(
        () => WeaponRecommendationRepository.save('g2', [choice('ArrowBomb')]),
      );
      try {
        await tester.runAsync(
          () => WeaponRecommendationRepository.options('g2'),
        );
        await tester.pumpWidget(
          const MaterialApp(home: OwnedWeaponLibraryScreen()),
        );
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sprig Bow'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(ListTile).last);
        await tester.pumpAndSettle();
        expect(find.text('Select an attack route'), findsOneWidget);
        final save = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Save'),
        );
        expect(save.onPressed, isNull);
        expect(
          WeaponRecommendationRepository.profiles('g2').single.ammo,
          'ArrowBomb',
        );
        expect(tester.takeException(), isNull);
      } finally {
        await tester.runAsync(
          () => WeaponRecommendationRepository.save('g2', []),
        );
      }
    },
  );

  for (final locale in const [
    Locale('en'),
    Locale('es'),
    Locale('ru'),
    Locale('pt', 'BR'),
  ]) {
    testWidgets(
      'inventory route editor and notice in ${locale.toLanguageTag()}',
      (tester) async {
        await tester.runAsync(
          () => WeaponRecommendationRepository.options('g2'),
        );
        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            supportedLocales: const [
              Locale('en'),
              Locale('es'),
              Locale('ru'),
              Locale('pt', 'BR'),
            ],
            home: const OwnedWeaponLibraryScreen(
              initialGame: 'g2',
              initialWeapon: 'Bow',
            ),
          ),
        );
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pumpAndSettle();
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pumpAndSettle();
        final notice = g2PracticalAmmoNotice(locale.languageCode);
        expect(find.text(notice), findsOneWidget);
        final dropdowns = tester.widgetList<DropdownButton<String>>(
          find.byType(DropdownButton<String>),
        );
        final routeDropdown = dropdowns.firstWhere(
          (d) =>
              d.items?.any(
                (item) => item.value?.contains('|normal|') == true,
              ) ==
              true,
        );
        expect(routeDropdown.items, isNotEmpty);
        expect(
          routeDropdown.items!.every(
            (item) =>
                !g2AmmoEvidenceGaps.containsKey(item.value!.split('|').first),
          ),
          isTrue,
        );
        expect(
          routeDropdown.items!.any((item) => item.value!.startsWith('Arrow|')),
          isTrue,
        );
      },
    );
  }
}
