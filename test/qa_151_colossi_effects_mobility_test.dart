import 'dart:convert';
import 'dart:io';

import 'package:aphidex/data/creature_kill_tracking.dart';
import 'package:aphidex/data/content_repositories.dart';
import 'package:aphidex/models/enemy.dart';
import 'package:aphidex/models/location.dart';
import 'package:aphidex/screens/enemy_detail_screen.dart';
import 'package:aphidex/services/creature_mobility.dart';
import 'package:aphidex/widgets/g2_attack_effect_details.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> detail(String id, [String lang = 'en']) =>
    jsonDecode(
          File(
            'assets/data/creatures/$lang/details/$id.json',
          ).readAsStringSync(),
        )
        as Map<String, dynamic>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'G1 movement uses only resolved modes and matching references',
    () async {
      final raw =
          jsonDecode(File('assets/data/g1_mobility_v1.json').readAsStringSync())
              as Map;
      expect(raw['profiles'], hasLength(69));
      expect(raw['references']['fly'], 2500);
      expect(raw['references']['flySprint'], 800);
      final id = (raw['profiles'] as Map).keys.first as String;
      final modes = await CreatureMobility.g1(id);
      expect(modes, isNotEmpty);
      expect(
        modes.map((m) => m.mode.name).toSet(),
        (raw['profiles'][id] as Map).keys.toSet(),
      );
      expect(await CreatureMobility.g1('missing'), isEmpty);
    },
  );

  test('G2 effect links match exact attack and effect in every locale', () {
    final data =
        jsonDecode(
              File(
                'assets/data/g2_attack_effect_presentation_v1.json',
              ).readAsStringSync(),
            )
            as Map;
    var count = 0, numeric = 0;
    for (final enemy in data.entries) {
      for (final lang in ['en', 'es', 'ru']) {
        final attacks = (detail(enemy.key as String, lang)['attacks'] as List)
            .cast<Map>();
        for (final attack in (enemy.value as Map).entries) {
          final match = attacks.singleWhere(
            (a) => a['technicalId'] == attack.key,
          );
          for (final effect in (attack.value as Map).entries) {
            expect(match['statusEffects'], contains(effect.key));
            if (lang == 'en') {
              count++;
              if ((effect.value as Map)['value'] is num) numeric++;
            }
          }
        }
      }
    }
    expect(count, 114);
    expect(numeric, 103);
    final periodic = data.values
        .expand((e) => (e as Map).values)
        .expand((e) => (e as Map).values)
        .cast<Map>()
        .where((e) => e['kind'] == 'healthPeriodic');
    expect(periodic, hasLength(2));
    expect(
      periodic.every((e) => e['interval'] == 0.1 && e['duration'] == 20),
      isTrue,
    );
  });

  test('Colossi have contextual map areas and no duel tracking', () async {
    final map = await MapRepository.load();
    final perches = map.markers.where((m) => m.targetId == 'g2_crow');
    expect(perches, hasLength(13));
    expect(
      perches.every(
        (m) => m.type == 'static_bird_perch' && m.layer == MapLayer.surface,
      ),
      isTrue,
    );
    for (final id in [
      'g2_koi_sunny',
      'g2_koi_calico',
      'g2_koi_oriole',
      'g2_koi_dagon',
    ]) {
      final enemy = Enemy.fromJson(detail(id));
      expect(canOpenCreatureMap(enemy), isTrue);
      expect(
        enemy.locations.single.layer,
        id == 'g2_koi_dagon' ? MapLayer.abyss : MapLayer.surface,
      );
      expect(CreatureKillTracking.supportsEnemy(enemy), isFalse);
    }
    expect(canOpenCreatureMap(Enemy.fromJson(detail('g2_crow'))), isTrue);
    for (final id in g1NonDuelIds) {
      final enemy = Enemy.fromJson(detail(id));
      expect(enemy.isKillable, isFalse, reason: id);
      expect(enemy.hideHealth, isTrue, reason: id);
      expect(CreatureKillTracking.supportsEnemy(enemy), isFalse);
    }
  });

  for (final (locale, buildup) in [
    (const Locale('en'), 'Venom buildup'),
    (const Locale('es'), 'Acumulación de veneno'),
    (const Locale('ru'), 'Накопление яда'),
    (const Locale('pt', 'BR'), 'Acúmulo de veneno'),
  ]) {
    testWidgets(
      'Effect presentation uses localized units and hides unverified values $locale',
      (tester) async {
        final data =
            jsonDecode(
                  File(
                    'assets/data/g2_attack_effect_presentation_v1.json',
                  ).readAsStringSync(),
                )
                as Map;
        String? enemyId, attackId;
        for (final e in data.entries) {
          for (final a in (e.value as Map).entries) {
            if ((a.value as Map).values.any(
              (v) => (v as Map)['kind'] == 'buildupVenom',
            )) {
              enemyId = e.key as String;
              attackId = a.key as String;
              break;
            }
          }
          if (enemyId != null) break;
        }
        final ids = (data[enemyId] as Map)[attackId] as Map;
        final id =
            ids.entries
                    .firstWhere(
                      (e) => (e.value as Map)['kind'] == 'buildupVenom',
                    )
                    .key
                as String;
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
              body: G2AttackEffectDetails(
                enemyId: enemyId!,
                attack: EnemyAttack(
                  name: const LocalizedText(en: 'Attack'),
                  technicalId: attackId,
                  statusEffects: [id, 'VenomLarge'],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(buildup), findsOneWidget);
        expect(find.textContaining('VenomLarge'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
