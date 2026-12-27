import 'dart:convert';
import 'dart:io';

import 'package:aphidex/data/content_repositories.dart';
import 'package:aphidex/models/enemy.dart';
import 'package:aphidex/screens/defense_detail_screen.dart';
import 'package:aphidex/services/creature_mobility.dart';
import 'package:aphidex/services/g1_attack_presentation.dart';
import 'package:aphidex/services/recommendation_model_codec.dart';
import 'package:aphidex/widgets/creature_mobility_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> jsonFile(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final raw = jsonFile('assets/data/g1_defenses_v1.json');
  final defense = DefenseRepository.parseG1(raw);

  test('G1 schedules preserve identities, conditions and source times', () {
    expect(defense.variants, hasLength(10));
    expect(defense.variants.expand((v) => v.groups), hasLength(89));
    final encounters = defense.variants
        .expand((v) => v.groups)
        .expand((g) => g.encounters);
    expect(encounters, hasLength(179));
    final rows = encounters.expand((e) => e.creatures).toList();
    expect(rows, hasLength(196));
    expect(rows.map((r) => r.technicalId).toSet(), hasLength(196));
    expect(
      rows.every(
        (r) =>
            r.publicId != null &&
            r.count > 0 &&
            r.conditions.startActivated != null,
      ),
      isTrue,
    );
    expect(
      rows.where((r) => r.conditions.minimumPlayers != null),
      hasLength(49),
    );
    final java = defense.variants.singleWhere((v) => v.id == 'g1_javamatic');
    expect(java.groups, hasLength(13));
    expect(java.groups.expand((g) => g.encounters).length, 70);
    expect(java.groups.expand((g) => g.creatures).length, 79);
    expect(java.health, isNull);
    final red = defense.variants.singleWhere((v) => v.id == 'g1_red_anthill');
    expect(red.health, 350);
    expect(red.hits, 18);
    expect(red.science, 2500);
    expect(red.groups.first.timeSeconds, 5);
    expect(red.activation?['operator'], 'atLeast');
    expect(red.activation?['value'], 2);
  });

  test(
    'event rows are absent from natural centers; previous markers remain',
    () {
      final ids = defense.variants
          .expand((v) => v.groups)
          .expand((g) => g.creatures)
          .map((r) => r.technicalId)
          .toSet();
      final centers =
          jsonDecode(
                File(
                  'assets/data/g1_encounter_centers_v1.json',
                ).readAsStringSync(),
              )
              as List;
      expect(centers.where((r) => ids.contains(r['id'])), isEmpty);
      expect(centers, hasLength(1268));
      final markers =
          (jsonFile('assets/data/g1_map_v2.json')['markers'] as List)
              .cast<Map>();
      expect(markers, hasLength(45));
      final events = markers.where((m) => m['targetType'] == 'defense');
      expect(events, hasLength(10));
      expect(
        events.map((m) => m['targetId']).toSet(),
        defense.variants.map((v) => v.id).toSet(),
      );
      expect(
        markers.where((m) => m['targetType'] == 'equipment'),
        hasLength(35),
      );
      expect(events.map((m) => m['id']), contains('BP_DefensePointEarlyGrass'));
    },
  );

  test('mobility compares matching modes and handles unknown values', () {
    expect(CreatureMobility.classify(35, 100), MobilityLevel.verySlow);
    expect(CreatureMobility.classify(65, 100), MobilityLevel.slow);
    expect(CreatureMobility.classify(110, 100), MobilityLevel.medium);
    expect(CreatureMobility.classify(140, 100), MobilityLevel.fast);
    expect(CreatureMobility.classify(180, 100), MobilityLevel.veryFast);
    expect(CreatureMobility.classify(181, 100), MobilityLevel.extremelyFast);
    expect(CreatureMobility.classify(null, 100), isNull);
    expect(CreatureMobility.classify(0, 100), isNull);
    expect(CreatureMobility.classify(double.nan, 100), isNull);
    final modes = CreatureMobility.g2(
      {'MaxSprintSpeed': 600, 'MaxSwimSpeed': 330, 'MaxFlySpeed': 2750},
      {'bCanWalk': true, 'bCanSwim': true, 'bCanFly': true},
      {'MaxSprintSpeed': 600, 'MaxSwimSpeed': 330},
    );
    expect(modes.map((m) => m.mode), [
      MobilityMode.ground,
      MobilityMode.water,
      MobilityMode.flight,
    ]);
    expect(modes.last.level, MobilityLevel.medium);
    expect(
      CreatureMobility.g2({'MaxFlySpeed': 2750}, {'bCanWalk': true}, {}),
      isEmpty,
    );
  });

  test('curated attack links resolve to native multi-hit profiles', () {
    final links = jsonFile('assets/data/g1_attack_presentation_links_v1.json');
    var count = 0;
    for (final entry in links.entries) {
      final bytes = File(
        'assets/data/weapon_models_v2/g1/${entry.key}.axm',
      ).readAsBytesSync();
      final model = decodeRecommendationModel(
        bytes.buffer.asByteData(bytes.offsetInBytes, bytes.lengthInBytes),
      );
      final attacks = {
        for (final a in (model['attacks'] as List).cast<Map>()) a['id']: a,
      };
      for (final link in (entry.value as Map).entries) {
        expect(
          attacks.containsKey(link.key),
          isTrue,
          reason: '${entry.key}/${link.key}',
        );
        expect(attacks[link.key]!['hit'], isNotEmpty);
        expect((attacks[link.key]!['hit'] as List).length, greaterThan(1));
        expect(
          (link.value as Map).keys,
          containsAll(['en', 'es', 'ru', 'pt-BR']),
        );
        count++;
      }
    }
    expect(count, 22);
    const p = G1AttackPresentation({'en': 'Combo'}, [0.2, 0.5]);
    expect(
      G1AttackPresentation.match([p], const LocalizedText(en: 'Combo'), 'en'),
      p,
    );
    expect(
      G1AttackPresentation.match(
        [p, p],
        const LocalizedText(en: 'Combo'),
        'en',
      ),
      isNull,
    );
  });

  testWidgets(
    'G1 defense selector shows scheduled encounters without invented totals',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: DefenseDetailScreen(
            defenseId: 'g1_defenses',
            defenseOverride: defense,
            enemiesOverride: const [],
            initialVariantId: 'g1_red_anthill',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('350'), findsOneWidget);
      expect(find.textContaining('2500'), findsOneWidget);
      expect(find.textContaining('/ 0'), findsNothing);
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Groups'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Groups'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Scheduled time'), findsWidgets);
      // The source flag is retained in data but is not a player-facing label.
      expect(find.textContaining('Starts activated'), findsNothing);
      expect(find.text('Equipment'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final (locale, label) in [
    (const Locale('en'), 'Very slow'),
    (const Locale('es'), 'Muy lento'),
    (const Locale('ru'), 'Очень медленный'),
    (const Locale('pt', 'BR'), 'Muito lento'),
  ]) {
    testWidgets('mobility icon has a localized label in $locale', (
      tester,
    ) async {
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
            body: MobilityLabel(
              mobility: CreatureMobility(
                MobilityMode.ground,
                MobilityLevel.verySlow,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text(label), findsOneWidget);
      final image = tester.widget<Image>(find.byType(Image));
      expect(image.width, 40);
      expect(tester.takeException(), isNull);
    });
  }
}
