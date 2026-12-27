import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:aphidex/data/g1_encounter_repository.dart';
import 'package:aphidex/data/content_repositories.dart';
import 'package:aphidex/data/g1_catalog_repository.dart';
import 'package:aphidex/data/enemy_repository.dart';
import 'package:aphidex/screens/g1_equipment_map_screen.dart';
import 'package:aphidex/screens/defense_detail_screen.dart';
import 'package:aphidex/widgets/scheduled_group_timeline.dart';
import 'package:aphidex/models/defense_event.dart';
import 'package:aphidex/data/native_item_repository.dart';
import 'package:aphidex/data/progression_repository.dart';
import 'package:aphidex/models/location.dart';
import 'package:aphidex/widgets/g1_ng_weapon_artwork.dart';
import 'package:aphidex/widgets/native_item_label.dart';
import 'package:aphidex/widgets/subject_v_artwork.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'G1 encounter groups retain every native row and separate special sites',
    () async {
      final data = await G1EncounterRepository.load();
      final markers = data.markers.toList();
      expect(markers.length, 1268);
      expect(
        [...markers, ...data.eventMarkers].map((m) => m.targetId).toSet(),
        G1EncounterData.creatureIds,
      );
      expect(G1EncounterData.creatureIds.length, 71);
      expect(
        markers.every(
          (m) =>
              m.layer == MapLayer.surface &&
              m.u >= 0 &&
              m.u <= 1 &&
              m.v >= 0 &&
              m.v <= 1,
        ),
        isTrue,
      );
      var encounterRows = 0, variants = 0, ngConditions = 0;
      var perches = 0, lairs = 0;
      for (final record in data.records.values) {
        final rows = (record['rows'] as List).cast<Map>();
        if (record['kind'] == 'encounter' || record['kind'] == 'event_context') {
          encounterRows += rows.length;
          variants += rows.where((r) => r['variant'] == true).length;
          ngConditions += rows.where((r) => r['ng'] != null).length;
        } else if (record['kind'] == 'static_bird_perch') {
          perches++;
        } else if (record['kind'] == 'static_interactable_queen_lair') {
          lairs++;
        }
      }
      final defenses = await DefenseRepository.loadG1();
      final eventRows = defenses.variants
          .expand((event) => event.groups)
          .expand((group) => group.creatures)
          .length;
      expect(encounterRows + eventRows, 1513);
      expect(eventRows, 196);
      expect(data.eventMarkers.length, 32);
      expect(variants, 216);
      expect(ngConditions, 32);
      expect(perches, 6);
      expect(lairs, 6);
      expect(markers.where((m) => m.ngPlusExclusive), isNotEmpty);
      expect(
        markers.where((m) => m.targetId == 'g1_infected_ant_queen').length,
        3,
      );
    },
  );

  test(
    'Native item bindings stay within game and all icons are bundled',
    () async {
      final data = await NativeItemRepository.load();
      final g1 = data.item('g1', 'Algae')!;
      final g2 = data.item('g2', 'Algae')!;
      expect(g1['icon'], isNot(g2['icon']));
      expect(data.name(g1, 'es'), 'Algas');
      expect(data.name(g2, 'ru'), isNull);
      expect(data.item('g1', 'not_a_real_item'), isNull);
      final items = (data.raw['items'] as Map).values.cast<Map>();
      for (final path in items.map((v) => v['icon'] as String).toSet()) {
        expect(
          (await rootBundle.load(path)).lengthInBytes,
          greaterThan(0),
          reason: path,
        );
      }
      expect(data.legacyLootId('g1', 'Red Ant Head'), isNotNull);
    },
  );

  test('G1 weapon badges correspond to exact shop unlock rows', () async {
    final progression = await ProgressionRepository.load();
    final offers =
        (progression.raw['progressionG1'] as Map)['shopOffers'] as List;
    for (final entry in g1NgWeaponRecipeLevels.entries) {
      expect(
        offers.cast<Map>().any(
          (o) =>
              o['minNgPlus'] == entry.value &&
              (o['unlockRows'] as List).contains(entry.key),
        ),
        isTrue,
        reason: entry.key,
      );
    }
    expect(g1NgWeaponRecipeLevels.containsKey('Sword'), isFalse);
  });

  test('Measure encounter projection and bounded thumbnail decoding', () async {
    final raw = await rootBundle.loadString(
      'assets/data/g1_encounter_centers_v1.json',
    );
    final timer = Stopwatch()..start();
    final data = G1EncounterData(jsonDecode(raw) as List);
    final markers = data.markers.toList();
    timer.stop();
    final projectionMs = timer.elapsedMilliseconds;
    expect(markers.length, 1268);
    final items = await NativeItemRepository.load();
    final paths = (items.raw['items'] as Map).values
        .cast<Map>()
        .map((v) => v['icon'] as String)
        .toSet()
        .take(20);
    timer
      ..reset()
      ..start();
    for (final path in paths) {
      final bytes = await rootBundle.load(path);
      final codec = await ui.instantiateImageCodec(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        targetWidth: 64,
        targetHeight: 64,
      );
      final frame = await codec.getNextFrame();
      expect(frame.image.width, lessThanOrEqualTo(64));
      expect(frame.image.height, lessThanOrEqualTo(64));
      frame.image.dispose();
      codec.dispose();
    }
    timer.stop();
    debugPrint(
      'QA performance: G1 projection ${projectionMs}ms, '
      '20 thumbnails at 64px ${timer.elapsedMilliseconds}ms',
    );
  });

  testWidgets('Subject V and NG badges mark only supported identities', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              SubjectVArtwork(
                game: 'g2',
                id: 'SwordAntRedUnique',
                child: Text('Unique'),
              ),
              SubjectVArtwork(
                game: 'g2',
                id: 'SwordToenail',
                child: Text('Base'),
              ),
              SubjectVArtwork(
                game: 'g1',
                id: 'SwordAntRedUnique',
                child: Text('Other game'),
              ),
              G1NgWeaponArtwork(id: 'KatanaSour', child: Text('Recipe')),
              G1NgWeaponArtwork(id: 'Sword', child: Text('Normal')),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNWidgets(2));
    expect(subjectVEquipmentIds.length, 14);
    expect(subjectVEquipmentIds.contains('SwordToenail'), isFalse);
    expect(subjectVEquipmentIds.contains('SwordToenailUnique'), isTrue);
  });

  testWidgets('A verified G1 creature opens its own encounter map', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await MapRepository.loadG1();
      await G1CatalogRepository.load();
      await ProgressionRepository.load();
      await G1EncounterRepository.load();
      await EnemyRepository.loadGame('g1', 'en');
    });
    await tester.pumpWidget(
      const MaterialApp(home: G1MapScreen(initialCreatureId: 'g1_crow')),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.byKey(const ValueKey('map-interactive-viewer')),
      findsOneWidget,
    );
    expect(find.textContaining('Possible NG+ sources'), findsNothing);
  });

  testWidgets('Defense opens the requested variant by identity', (
    tester,
  ) async {
    late DefenseDetail defense;
    await tester.runAsync(() async {
      defense = (await DefenseRepository.find('g2_mixr_defenses'))!;
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DefenseDetailScreen(
            embedded: true,
            defenseId: defense.id,
            defenseOverride: defense,
            enemiesOverride: const [],
            initialVariantId: 'mixr_picnic',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final selector = tester.widget<DropdownButtonFormField<int>>(
      find.byType(DropdownButtonFormField<int>),
    );
    expect(selector.initialValue, 1);
    expect(find.text('MIX.R Picnic'), findsOneWidget);

  });

  testWidgets(
    'Subject V wave artwork is scoped to the masked stranger defense',
    (tester) async {
      const groups = [
        ScheduledGroup(sourceIndex: 0, displayOrdinal: 1, creatures: []),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ScheduledGroupTimeline(
              storageScope: 'g2_masked_stranger_orc_waves:variant',
              groups: groups,
              selected: 0,
              language: 'es',
              onSelected: (_) {},
              childrenFor: (_) => const [],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SubjectVWave), findsOneWidget);
      expect(find.text('Oleada 1'), findsWidgets);
    },
  );

  testWidgets('Native labels render localized names and retain fallback', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              NativeItemLabel(
                game: 'g1',
                language: 'es',
                itemId: 'Algae',
                fallback: 'fallback',
              ),
              NativeItemLabel(
                game: 'g2',
                language: 'ru',
                itemId: 'Algae',
                fallback: 'Водоросли',
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Algas'), findsOneWidget);
    expect(find.text('Водоросли'), findsOneWidget);
  });
}
