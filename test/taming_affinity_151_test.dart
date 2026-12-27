import 'dart:io';

import 'package:aphidex/data/content_repositories.dart';
import 'package:aphidex/data/g2_taming_repository.dart';
import 'package:aphidex/models/location.dart';
import 'package:aphidex/screens/map_screen.dart';
import 'package:aphidex/services/weapon_affinity_recommendations.dart';
import 'package:aphidex/services/weapon_recommendations_v2.dart';
import 'package:aphidex/services/weapon_simulation_recommendations.dart';
import 'package:aphidex/widgets/g2_taming_guide.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'six native recipes, 40 distinct egg locations and exact loot source',
    () async {
      final data = await G2TamingRepository.load();
      expect(data.raw['records'], hasLength(6));
      final markers = data.markers.toList();
      expect(markers, hasLength(40));
      expect(markers.map((m) => m.id).toSet(), hasLength(40));
      for (final r in (data.raw['records'] as List).cast<Map>()) {
        final id = r['creatureId'] as String;
        final request = MapOpenRequest(
          target: MapTarget(MapTargetType.egg, id),
          filter: MapFilter(type: MapTargetType.egg, targetId: id),
          focus: const MapFocus(preferredLayer: MapLayer.surface),
        );
        expect(
          visibleMapMarkersForRequest(markers, request),
          hasLength(
            ((r['acquisition'] as Map)['points'] as List? ?? const []).length,
          ),
        );
      }
      expect(markers.every((m) => m.targetType == MapTargetType.egg), isTrue);
      final counts = <String, int>{};
      for (final m in markers) {
        counts.update(m.targetId, (n) => n + 1, ifAbsent: () => 1);
      }
      expect(counts, {
        'g2_buggy_red_soldier_ant': 20,
        'g2_buggy_orb_weaver': 6,
        'g2_buggy_ladybug': 6,
        'g2_buggy_black_soldier_ant': 4,
        'g2_buggy_potato_beetle': 4,
      });
      final toe = data.recipe('g2_buggy_toe_biter')!;
      expect(
        toe['acquisition'],
        containsPair('creatureId', 'g2_papa_toe_biter'),
      );
      expect(toe['acquisition'], containsPair('quantity', 4));
      expect(toe['acquisition'], containsPair('chancePct', 100));
      final lady = data.recipe('g2_buggy_ladybug')!;
      expect((lady['ingredients'] as List).map((i) => i['count']), [
        3,
        2,
        3,
        1,
      ]);
      for (final r in (data.raw['records'] as List).cast<Map>()) {
        expect((r['unlock'] as Map)['cost'], greaterThan(0));
        for (final id in [
          r['eggId'],
          ...((r['unlock'] as Map)['chipItemIds'] as List),
          ...((r['ingredients'] as List).map((i) => i['itemId'])),
        ]) {
          expect(
            File(data.item(id as String)['icon'] as String).existsSync(),
            isTrue,
          );
          for (final lang in ['en', 'es', 'ru', 'pt']) {
            expect(data.name(id, lang), isNotEmpty);
          }
        }
      }
    },
  );

  test('verified variants use direct affinity without a timed model', () async {
    final options = await WeaponRecommendationRepository.options('g2');
    final catalog = await CombatRecommendationRepository.load();
    final profiles = await WeaponSimulationRepository.variantProfiles();
    for (final infusion in ['fresh', 'sour', 'spicy']) {
      final profile = profiles.resolve(
        'g2_ogrr_northern_scorpion',
        infusionId: infusion,
      )!;
      final variant = await WeaponSimulationRepository.variant(
        'g2',
        'g2_ogrr_northern_scorpion',
        infusionId: infusion,
      );
      expect(variant['variantModelVerified'], isNot(true));
      expect(variant['affinityMedium'], 'surface');
      for (final mode in WeaponRecommendationMode.values) {
        final result = weaponAffinities(
          profile: profile,
          catalog: catalog,
          options: options,
          medium: 'surface',
          mode: mode,
          owned: const [],
        );
        if (mode == WeaponRecommendationMode.equipment) {
          expect(result, isEmpty);
          continue;
        }
        expect(result, isNotEmpty, reason: '$infusion $mode');
        expect(
          result.every((r) => r.modifier > 0 && r.type != infusion),
          isTrue,
        );
      }
    }
    final fresh = profiles.resolve(
      'g2_ogrr_northern_scorpion',
      infusionId: 'fresh',
    )!;
    final result = weaponAffinities(
      profile: fresh,
      catalog: catalog,
      options: options,
      medium: 'surface',
      mode: WeaponRecommendationMode.base,
      owned: const [],
    );
    expect(result.any((r) => r.type == 'sour'), isTrue);
    expect(result.any((r) => r.type == 'fresh'), isFalse);
    expect(
      weaponAffinities(
        profile: fresh,
        catalog: catalog,
        options: options,
        medium: 'unknown',
        mode: WeaponRecommendationMode.base,
        owned: const [],
      ),
      isEmpty,
    );
    final underwaterVariant = await WeaponSimulationRepository.variant(
      'g2',
      'g2_ogre_diving_bell_spider',
      infusionId: 'fresh',
    );
    expect(underwaterVariant['affinityMedium'], 'underwater');
    final underwater = await WeaponSimulationRepository.encounter(
      'g2',
      'g2_ogre_diving_bell_spider',
    );
    expect(underwater['medium'], 'underwater');
  });

  for (final locale in [
    const Locale('en'),
    const Locale('es'),
    const Locale('ru'),
    const Locale('pt', 'BR'),
  ]) {
    for (final size in [const Size(390, 844), const Size(1000, 650)]) {
      testWidgets('taming guide renders $locale $size', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.runAsync(() async {
          await G2TamingRepository.load();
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
            home: const Scaffold(
              body: SingleChildScrollView(
                child: G2TamingSection(creatureId: 'g2_buggy_toe_biter'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(Image), findsWidgets);
        expect(find.byType(OutlinedButton), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
