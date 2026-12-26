import 'dart:convert';
import 'dart:io';

import 'package:aphidex/data/content_repositories.dart';
import 'package:aphidex/data/creature_effect_relations.dart';
import 'package:aphidex/models/equipment.dart';
import 'package:aphidex/widgets/armor_comparison_section.dart';
import 'package:aphidex/widgets/creature_effect_relations_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('creature effect rows retain scope, origin and conditions', () {
    final raw =
        jsonDecode(
              File(
                'assets/data/creature_effect_relations_v1.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    final index = CreatureEffectRelations(
      (raw['effects'] as Map).cast<String, dynamic>(),
    );
    final stabbing = index.forEffect('stabbing');
    expect(
      stabbing.any(
        (r) =>
            r.creatureId == 'g2_orc_wasp' &&
            r.scope == 'encounter' &&
            r.variantId == 'Wasp_Augusta_ORC_A_Named',
      ),
      isTrue,
    );
    expect(
      stabbing.any((r) => r.origin == 'catalog' && r.game == 'g1'),
      isTrue,
    );
    final fresh = index.forEffect('fresh');
    expect(fresh.any((r) => r.origin == 'native_affinity'), isTrue);
    expect(
      fresh.any(
        (r) =>
            r.creatureId == 'g2_ogrr_toe_biter_leviathan' &&
            r.scope == 'infusion' &&
            r.variantId == 'fresh',
      ),
      isFalse,
    );
    expect(index.forEffect('not-a-real-effect'), isEmpty);
    for (final rows in (raw['effects'] as Map).values) {
      for (final r in (rows as List).cast<List>().map(
        CreatureEffectRelation.fromRow,
      )) {
        expect(r.creatureId, anyOf(startsWith('g1_'), startsWith('g2_')));
        expect(['base', 'encounter', 'infusion'], contains(r.scope));
        expect(r.scope == 'base', r.variantId.isEmpty);
        expect(['weakness', 'resistance', 'immunity'], contains(r.kind));
      }
    }
  });

  test('only native base armor fields allow comparison', () {
    final raw =
        jsonDecode(File('assets/data/g2/equipment.json').readAsStringSync())
            as Map;
    final items = (raw['items'] as List)
        .cast<Map>()
        .map((r) => EquipmentItem.fromJson(r.cast<String, dynamic>()))
        .toList();
    final comparable = items
        .map(ArmorProtectionSnapshot.fromItem)
        .whereType<ArmorProtectionSnapshot>()
        .toList();
    expect(comparable, hasLength(103));
    final centipede = comparable.firstWhere(
      (v) => v.item.id == 'HeadCentipede',
    );
    expect(centipede.flat, 8.5);
    expect(centipede.fraction, .035);
    final mite = ArmorProtectionSnapshot.fromItem(
      items.firstWhere((v) => v.id == 'HeadMite'),
    )!;
    expect(mite.flat, 3);
    expect(mite.fraction, .04);
  });

  testWidgets('creature relations load on demand at a compact width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      await CreatureEffectRelationsRepository.forDisplay('burning', 'en');
    });
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CreatureEffectRelationsSection(effectId: 'burning'),
          ),
        ),
      ),
    );
    expect(find.text('Creature relations'), findsOneWidget);
    expect(find.text('Grounded'), findsNothing);
    await tester.tap(find.text('Creature relations'));
    for (var i = 0; i < 10 && find.text('Grounded').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Grounded'), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Grounded'));
    await tester.tap(find.text('Grounded'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Bombardier Beetle'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (width, locale, title, brightness) in [
    (340.0, const Locale('es'), 'Comparar armaduras', Brightness.dark),
    (800.0, const Locale('pt', 'BR'), 'Comparar armaduras', Brightness.light),
    (340.0, const Locale('ru'), 'Сравнить броню', Brightness.light),
    (800.0, const Locale('en'), 'Compare armor', Brightness.dark),
  ]) {
    testWidgets(
      'armor comparison adapts at $width for ${locale.toLanguageTag()}',
      (tester) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.runAsync(() async {
          await EquipmentRepository.load(
            ptBrPreview: locale.languageCode == 'pt',
          );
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
            theme: ThemeData(brightness: brightness),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: const Scaffold(
              body: SingleChildScrollView(
                child: ArmorComparisonSection(
                  game: 'g2',
                  initialItemId: 'HeadCentipede',
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text(title));
        for (
          var i = 0;
          i < 10 &&
              find.byType(DropdownButtonFormField<String>).evaluate().length <
                  2;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(DropdownButtonFormField<String>), findsNWidgets(2));
        expect(tester.takeException(), isNull);
      },
    );
  }
}
