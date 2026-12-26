import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:aphidex/data/progression_repository.dart';
import 'package:aphidex/widgets/progression_sections.dart';

void main() {
  final raw =
      jsonDecode(File('assets/data/progression_v1.json').readAsStringSync())
          as Map<String, dynamic>;
  final data = ProgressionData(raw);

  test(
    'projection accounts for all source rows and excludes hidden recipes',
    () {
      final games = raw['recipes'] as Map;
      final ids = <String>{};
      var count = 0;
      for (final game in games.values.cast<Map>()) {
        for (final rows in game.values.cast<List>()) {
          for (final row in rows.cast<Map>()) {
            expect(ids.add(row['id'] as String), isTrue);
            expect(row['visibility'], isNot('ERecipeVisibility::Hidden'));
            count++;
          }
        }
      }
      for (final row in (raw['excludedRecipes'] as List).cast<Map>()) {
        expect(ids.add(row['recipeId'] as String), isTrue);
        expect(
          row['outputResolution'] != 'native_row' ||
              row['cutFlag'] == true ||
              row['itemCutFlag'] == true ||
              row['hideInCraftingMenu'] == true ||
              row['visibility'] == 'ERecipeVisibility::Hidden',
          isTrue,
        );
      }
      expect(count + (raw['excludedRecipes'] as List).length, 782);
      expect(raw['sourceRecipeCount'], 782);
    },
  );

  test(
    'native alternatives remain separate and shop requirements are retained',
    () {
      final rows = data.recipes('g1', 'grounded1:item:Canteen');
      final methods = (rows.single['methods'] as List).cast<Map>();
      expect(
        methods.map((m) => m['method']),
        containsAll(['analyze_resource', 'brainpower']),
      );
      expect(
        methods.where((m) => m['method'] == 'analyze_resource'),
        hasLength(2),
      );
      final shop = (raw['recipes'] as Map).values
          .cast<Map>()
          .expand((g) => g.values.cast<List>())
          .expand((r) => r.cast<Map>())
          .expand((r) => (r['methods'] as List).cast<Map>())
          .firstWhere(
            (m) =>
                m['method'] == 'technology_shop' &&
                (m['requiredNewGamePlusTier'] as num? ?? 0) > 0,
          );
      expect(shop['cost'], isNotNull);
      final chipShop = (raw['recipes'] as Map).values
          .cast<Map>()
          .expand((g) => g.values.cast<List>())
          .expand((r) => r.cast<Map>())
          .expand((r) => (r['methods'] as List).cast<Map>())
          .firstWhere(
            (m) =>
                m['method'] == 'technology_shop' &&
                (m['chipItemIds'] as List? ?? const []).isNotEmpty,
          );
      expect(chipShop['chipItemIds'], isNotEmpty);
      expect(data.recipes('g2', 'grounded1:item:Canteen'), isEmpty);
    },
  );

  test('G2 physical acquisition and notes remain distinct', () {
    final self = data.recipes('g2', 'grounded2:item:AccessorySnake').single;
    expect(
      (self['methods'] as List).cast<Map>().map((m) => m['method']),
      contains('pickup_self_unlock'),
    );
    final note = data.recipes('g2', 'grounded2:item:BossKeyTarantula').single;
    final methods = (note['methods'] as List).cast<Map>();
    expect(
      methods.any(
        (m) =>
            m['method'] == 'pickup_other_item_or_note' &&
            m['sourceItemId'] == 'grounded2:item:RecipeTerrarium',
      ),
      isTrue,
    );
    final locations = data.locations('g2', 'grounded2:item:AccessorySnake');
    expect(locations.any((l) => l['targetId'] == 'AccessorySnake'), isTrue);
    expect((raw['progressionG1'] as Map)['visualAssetSha256'], isNotNull);
  });

  test('NG bounds and mixed sites never imply exclusive creature spawns', () {
    expect(
      ProgressionData.applies({'minNgPlus': 2, 'maxNgPlusRaw': -1}, 1),
      isFalse,
    );
    expect(
      ProgressionData.applies({'minNgPlus': 2, 'maxNgPlusRaw': -1}, 6),
      isTrue,
    );
    expect(
      ProgressionData.applies({'minNgPlus': 2, 'maxNgPlusRaw': 3}, 4),
      isFalse,
    );
    expect(ProgressionData.applies({'minNgPlus': null}, 6), isFalse);
    expect((raw['lootG1'] as Map).length, 44);
    expect(
      (raw['lootG1'] as Map).values.cast<List>().fold<int>(
        0,
        (n, r) => n + r.length,
      ),
      137,
    );
    final site = (raw['siteConditionsG1'] as Map).keys.first as String;
    final condition = data.site(site).single;
    final item = condition['itemId'].toString().split(':').last;
    expect(
      data.exclusiveSite(site, [
        {'itemId': item},
      ]),
      isTrue,
    );
    expect(
      data.exclusiveSite(site, [
        {'itemId': item},
        {'itemId': 'base'},
      ]),
      isFalse,
    );
    expect(
      data.exclusiveSite('unknown', [
        {'itemId': item},
      ]),
      isFalse,
    );
    expect((raw['progressionG1'] as Map)['visualColor'], '#CA5AFF');
  });

  testWidgets('unlock section renders localized alternatives separately', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await ProgressionRepository.load();
    });
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: RecipeUnlockSection(
              game: 'g1',
              itemId: 'grounded1:item:Canteen',
              language: 'es',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Cómo desbloquear la receta'), findsOneWidget);
    expect(find.textContaining('Analizar'), findsNWidgets(2));
    expect(find.textContaining('Investigación'), findsOneWidget);
  });
}
