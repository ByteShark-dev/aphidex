import 'dart:convert';
import 'dart:io';

import 'package:aphidex/models/creature_combat_context.dart';
import 'package:aphidex/models/enemy.dart';
import 'package:aphidex/services/g2_variant_profile.dart';
import 'package:aphidex/services/weapon_recommendations_v2.dart';
import 'package:aphidex/services/weapon_simulation_recommendations.dart';
import 'package:aphidex/widgets/g2_variant_source_information.dart';
import 'package:aphidex/widgets/weapon_recommendations_section_v2.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('aphidex-variant-test');
    Hive.init(temp.path);
    await Hive.openBox('aphidex');
  });
  tearDownAll(() async {
    await Hive.close();
    await temp.delete(recursive: true);
  });
  final data =
      jsonDecode(
            File(
              'assets/data/weapon_models_v2/g2_variant_profiles.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;
  final profiles = G2VariantProfiles(data);

  test(
    'exact catalog identities resolve without combining or crossing actors',
    () {
      expect(data['build'], '26399478');
      expect(data['snapshot'], '4ebd58b853427e6a11db6077');
      for (final group in ['encounters', 'infusions']) {
        final rows = data[group] as Map;
        expect(rows.length, group == 'encounters' ? 63 : 52);
        for (final key in rows.keys.cast<String>()) {
          final parts = key.split(':');
          final catalog =
              jsonDecode(
                    File(
                      'assets/data/creatures/en/details/${parts.first}.json',
                    ).readAsStringSync(),
                  )
                  as Map;
          final field = group == 'encounters'
              ? 'encounterVariants'
              : 'infusions';
          expect(
            (catalog[field] as List).any((row) => row['id'] == parts.last),
            isTrue,
            reason: key,
          );
        }
      }
      expect(
        profiles
            .resolve(
              'g2_northern_scorpion',
              encounterId: 'g2_wave_scorpion_northern_wave',
            )!
            .health,
        875,
      );
      expect(
        profiles.resolve(
          'g2_orc_weevil',
          encounterId: 'g2_wave_scorpion_northern_wave',
        ),
        isNull,
      );
      expect(
        profiles.resolve(
          'g2_northern_scorpion',
          encounterId: 'g2_wave_scorpion_northern_wave',
          infusionId: 'fresh',
        ),
        isNull,
      );
      expect(
        profiles.resolve('g2_ogrr_toe_biter_leviathan', infusionId: 'fresh'),
        isNull,
      );
      expect(
        profiles.resolve('g2_ogrr_toe_biter_leviathan', infusionId: 'spicy'),
        isNull,
      );
      expect(
        profiles
            .resolve('g2_ogrr_toe_biter_leviathan', infusionId: 'sour')!
            .health,
        3200,
      );
      expect(
        isUnverifiedG2Infusion('g2_ogrr_toe_biter_leviathan', 'fresh'),
        isTrue,
      );
      expect(
        isUnverifiedG2Infusion('g2_ogrr_toe_biter_leviathan', 'sour'),
        isFalse,
      );
    },
  );

  test(
    'LiteData actors and noncombat remain distinct after FName resolution',
    () {
      for (final (id, variant, hp) in [
        ('g2_termite_nymph', 'release_0_6_centipede_termitenymph', 100),
        ('g2_termite_soldier', 'release_0_6_centipede_termitesoldier', 1300),
        ('g2_termite_worker', 'release_0_6_centipede_termiteworker', 800),
      ]) {
        final p = profiles.resolve(id, encounterId: variant)!;
        expect(p.health, hp);
        expect(p.reaction['MaxStunValue'], isNotNull);
        expect(p.data['lineageVerified'], isTrue);
      }
      final nymph = profiles.resolve(
        'g2_termite_nymph',
        encounterId: 'release_0_6_centipede_termitenymph',
      )!;
      final weevil = profiles.resolve(
        'g2_orc_weevil',
        encounterId: 'g2_wave_weevil_orc_wave',
      )!;
      expect(nymph.data['abilities'], isEmpty);
      expect(weevil.data['abilities'], isEmpty);
      expect(weevil.reaction, isEmpty);
      final rows = data['encounters'] as Map;
      expect(
        rows.values.fold<int>(
          0,
          (sum, p) => sum + (p['unresolvedAbilities'] as int),
        ),
        0,
      );
    },
  );

  test('FName resolutions preserve exact references and source provenance', () {
    final supplement =
        jsonDecode(File('tool/g2_fname_resolutions_v1.json').readAsStringSync())
            as Map;
    final records = (supplement['records'] as List).cast<Map>();
    expect(records, hasLength(4));
    expect(supplement['baselineSha256'], data['sourceSha256']);
    expect(supplement['build'], data['build']);
    expect(supplement['snapshot'], data['snapshot']);
    var targets = 0;
    for (final record in records) {
      final original = record['original'] as String;
      final canonical = record['canonical'] as String;
      expect(original, isNot(canonical));
      expect(original.toLowerCase(), canonical.toLowerCase());
      for (final target in record['targets'] as List) {
        targets++;
        final profile = (data[target[0]] as Map)[target[1]] as Map;
        final abilities = (profile['abilities'] as List).cast<Map>();
        final ability = abilities.singleWhere((a) => a['id'] == original);
        expect(ability['attack'], record['attack']);
        final source = ability['attackSource'] as Map;
        expect(source['canonical'], canonical);
        expect(source['original'], original);
        expect(source['rowSha256'], record['rowSha256']);
        expect(source['evidenceSha256'], supplement['evidenceSha256']);
        expect(source['table'], supplement['table']);
      }
    }
    expect(targets, 13);
  });

  test(
    'direct modifiers do not multiply globals, conditions or random perks',
    () {
      const engine = WeaponSimulationEngine();
      final fresh = profiles.resolve(
        'g2_ogre_termite_king',
        infusionId: 'fresh',
      )!;
      final sour = profiles.resolve(
        'g2_ogre_termite_king',
        infusionId: 'sour',
      )!;
      final spicy = profiles.resolve(
        'g2_ogre_termite_king',
        infusionId: 'spicy',
      )!;
      expect(engine.directVariantModifier(fresh, 'fresh'), 0);
      expect(engine.directVariantModifier(fresh, 'sour'), 1.5);
      expect(engine.directVariantModifier(sour, 'spicy'), 1.5);
      expect(engine.directVariantModifier(spicy, 'fresh'), 1.5);
      expect(
        engine.directVariantModifier(sour, 'sour'),
        isNull,
      ); // Etiquetas sin resolver.
      expect(engine.directVariantModifier(fresh, 'unknown'), isNull);
      final duplicate = G2VariantProfile({
        'statuses': [
          {
            'kind': 'DamageReduction',
            'types': ['fresh'],
            'value': .5,
          },
          {
            'kind': 'DamageReduction',
            'types': ['fresh'],
            'value': .8,
          },
        ],
      });
      expect(engine.directVariantModifier(duplicate, 'fresh'), isNull);
      expect(
        fresh.statuses.any(
          (s) => s['origin'] == 'ogreDefault' && (s['types'] as List).isEmpty,
        ),
        isTrue,
      );
    },
  );

  test(
    'only identical actors with matching model parameters reuse timed plans',
    () async {
      for (final (id, variant) in [
        ('g2_northern_scorpion', 'g2_wave_scorpion_northern_wave'),
        ('g2_northern_scorpion_jr', 'g2_wave_scorpion_jr_northern_wave'),
        ('g2_northern_scorpling', 'g2_wave_scorpling_northern_wave'),
      ]) {
        final result = await WeaponSimulationRepository.variant(
          'g2',
          id,
          encounterId: variant,
        );
        final profile = result['sourceVariant'] as G2VariantProfile;
        expect(result['variantModelVerified'], isTrue, reason: id);
        expect(result['modelId'], id);
        expect(result['plans'], isNotEmpty);
        expect(profile.matchesBaseModel({...result, 'hp': -1}), isFalse);
        expect(profile.matchesBaseModel({...result, 'reaction': {}}), isFalse);
        expect(profile.matchesBaseModel({...result, 'abilities': []}), isFalse);
      }
      final named = await WeaponSimulationRepository.variant(
        'g2',
        'g2_orc_wasp',
        encounterId: 'Wasp_Augusta_ORC_A_Named',
      );
      expect(named['variantModelVerified'], isNull);
      expect((named['sourceVariant'] as G2VariantProfile).health, 1375);
      expect(named['plans'], isNull);
      final raid = await WeaponSimulationRepository.variant(
        'g2',
        'g2_orc_wasp',
        encounterId: 'g2_wave_wasp_augusta_orc_wave',
      );
      expect((raid['sourceVariant'] as G2VariantProfile).health, 1075);
      expect(raid['plans'], isNull);
    },
  );

  test('repository never substitutes base or G1 for a variant', () async {
    final result = await WeaponSimulationRepository.variant(
      'g2',
      'g2_orc_weevil',
      encounterId: 'g2_wave_weevil_orc_wave',
    );
    expect((result['sourceVariant'] as G2VariantProfile).health, 45);
    expect(result['plans'], isNull);
    expect(
      (await WeaponSimulationRepository.variant(
        'g1',
        'g1_crow',
        encounterId: 'unknown',
      ))['sourceVariant'],
      isNull,
    );
    expect(
      (await WeaponSimulationRepository.variant(
        'g2',
        'wrong',
        infusionId: 'fresh',
      ))['sourceVariant'],
      isNull,
    );
    final options = WeaponOptions('g2', {}, [], {}, {}, {});
    expect(
      const WeaponSimulationEngine().recommend(
        encounter: result,
        options: options,
        mode: WeaponRecommendationMode.base,
        medium: 'unknown',
      ),
      isEmpty,
    );
  });

  testWidgets('rapid encounter changes discard the previous source context', (
    tester,
  ) async {
    final enemy = Enemy.fromJson(
      jsonDecode(
            File(
              'assets/data/creatures/en/details/g2_orc_wasp.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>,
    );
    final named = enemy.encounterVariants.firstWhere(
      (v) => v.id == 'Wasp_Augusta_ORC_A_Named',
    );
    final raid = enemy.encounterVariants.firstWhere(
      (v) => v.id == 'g2_wave_wasp_augusta_orc_wave',
    );
    Widget screen(EncounterVariant variant, String label) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: WeaponRecommendationsSection(
            enemy: enemy,
            combatContext: CreatureCombatContext(enemy, encounter: variant),
            contextLabel: label,
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await WeaponRecommendationRepository.options('g2');
      await WeaponSimulationRepository.variant(
        'g2',
        enemy.id,
        encounterId: named.id,
      );
      await WeaponSimulationRepository.variant(
        'g2',
        enemy.id,
        encounterId: raid.id,
      );
    });
    await tester.pumpWidget(screen(named, 'named'));
    await tester.tap(find.text('Weapon recommendations'));
    await tester.pumpWidget(screen(raid, 'raid'));
    await tester.pumpWidget(screen(named, 'named'));
    for (
      var i = 0;
      i < 10 && find.text('Verified variant parameters').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('Selected context · named'), findsOneWidget);
    expect(find.textContaining('Selected context · raid'), findsNothing);
    await tester.tap(find.text('Verified variant parameters'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1375.0'), findsOneWidget);
    expect(find.textContaining('1075.0'), findsNothing);
  });

  for (final (locale, title) in [
    (const Locale('en'), 'Verified variant parameters'),
    (const Locale('es'), 'Parámetros verificados de variante'),
    (const Locale('ru'), 'Проверенные параметры варианта'),
    (const Locale('pt', 'BR'), 'Parâmetros verificados da variante'),
  ]) {
    testWidgets('source information follows ${locale.toLanguageTag()}', (
      tester,
    ) async {
      final p = profiles.resolve(
        'g2_northern_scorpion',
        encounterId: 'g2_wave_scorpion_northern_wave',
      )!;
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
            body: SingleChildScrollView(
              child: G2VariantSourceInformation(profile: p),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(find.textContaining('875'), findsOneWidget);
    });
  }
}
