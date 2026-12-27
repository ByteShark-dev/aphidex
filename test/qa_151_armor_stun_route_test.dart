import 'dart:convert';
import 'dart:io';

import 'package:aphidex/data/g1_armor_repository.dart';
import 'package:aphidex/data/garter_snake_route_repository.dart';
import 'package:aphidex/data/owned_armor_repository.dart';
import 'package:aphidex/models/creature_combat_context.dart';
import 'package:aphidex/models/enemy.dart';
import 'package:aphidex/models/location.dart';
import 'package:aphidex/screens/enemy_detail_screen.dart';
import 'package:aphidex/screens/map_screen.dart';
import 'package:aphidex/services/stun_presentation.dart';
import 'package:aphidex/services/recommendation_model_codec.dart';
import 'package:aphidex/widgets/g1_armor_details.dart';
import 'package:aphidex/widgets/stun_resistance_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

Enemy target(String id, String game) => Enemy.fromJson({
  'id': id,
  'speciesKey': id,
  'name': {'en': 'Target', 'es': 'Objetivo', 'ru': 'Цель'},
  'game': game,
  'tier': 1,
  'danger': 'medium',
  'isBoss': false,
  'order': 1,
  'defaultGold': false,
  'cardNormal': '',
  'cardGold': '',
  'photo': '',
  'weaknesses': [],
  'resistances': [],
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('perfect blocks use ceiling from zero and separate timing', () {
    StunPresentation resolve(num threshold, num contribution) =>
        StunPresentation.resolve(
          reaction: {
            'MaxStunValue': threshold,
            'StunDuration': 3,
            'StunCooldown': 20,
          },
          constants: {'parryStun': contribution},
        );
    expect(resolve(16, 8).blocks, 2);
    expect(resolve(17, 8).blocks, 3);
    expect(resolve(1, 8).blocks, 1);
    expect(resolve(17, 8).duration, 3);
    expect(resolve(17, 8).cooldown, 20);
    expect(resolve(0, 8).availability, StunAvailability.unavailable);
    expect(resolve(16, 0).availability, StunAvailability.noContribution);
    expect(resolve(-1, 8).blocks, isNull);
    expect(resolve(16, double.nan).blocks, isNull);
    expect(
      StunPresentation.resolve(reaction: null, constants: null).blocks,
      isNull,
    );
    expect(
      StunPresentation.resolve(
        reaction: {'MaxStunValue': 100},
        constants: {'parryStun': 5},
        immune: true,
      ).availability,
      StunAvailability.immune,
    );
  });

  test('airborne condition and bonus require explicit evidence', () {
    final reaction = {'MaxStunValue': 100, 'bOnlyStunWhileFlying': true};
    final constants = {'parryStun': 5, 'flyingStun': 50};
    final ground = StunPresentation.resolve(
      reaction: reaction,
      constants: constants,
      canFly: true,
    );
    expect(ground.availability, StunAvailability.airborneOnly);
    expect(ground.blocks, isNull);
    final air = StunPresentation.resolve(
      reaction: reaction,
      constants: constants,
      canFly: true,
      airborne: true,
    );
    expect(air.contribution, 55);
    expect(air.blocks, 2);
    final immuneAir = StunPresentation.resolve(
      reaction: reaction,
      constants: constants,
      canFly: true,
      airborne: true,
      immuneFlying: true,
    );
    expect(immuneAir.contribution, 5);
    expect(immuneAir.blocks, 20);
    expect(
      StunPresentation.resolve(
        reaction: reaction,
        constants: constants,
        airborne: true,
      ).blocks,
      isNull,
    );
    expect(
      StunPresentation.resolve(
        reaction: reaction,
        constants: {'parryStun': 5},
        canFly: true,
        airborne: true,
      ).blocks,
      isNull,
    );
  });

  test(
    'G1 armor projection contains exact identities, effects and unique sets',
    () {
      final json =
          jsonDecode(
                File(
                  'assets/data/g1_armor_protection_v1.json',
                ).readAsStringSync(),
              )
              as Map;
      final catalog = G1ArmorCatalog(json.cast<String, dynamic>());
      expect(catalog.items.length, 93);
      expect(catalog.sets.length, 19);
      final piece = catalog.piece('BossChestBroodmother')!;
      expect((piece['protection'] as Map)['flat'], 20);
      expect((piece['protection'] as Map)['fraction'], .15);
      expect(piece['routes'], ['bulky', 'sleek']);
      for (final row in catalog.items.values.cast<Map>()) {
        for (final effect in [
          ...row['equipped'] as List,
          ...row['hidden'] as List,
        ]) {
          for (final lang in ['en', 'es', 'ru', 'pt']) {
            expect(
              catalog.effectText(effect as String, 'names', lang),
              isNotEmpty,
            );
          }
        }
      }
      for (final set in catalog.sets.cast<List>()) {
        expect(set.toSet().length, set.length);
        expect(set.every(catalog.items.containsKey), isTrue);
      }
    },
  );

  group('personal armor persistence', () {
    late Directory temp;
    setUpAll(() async {
      temp = await Directory.systemTemp.createTemp('aphidex-armor-test');
      Hive.init(temp.path);
      await Hive.openBox('aphidex');
    });
    tearDownAll(() async {
      await Hive.close();
      await temp.delete(recursive: true);
    });
    test(
      'copies retain independent routes and levels through save and duplicate',
      () async {
        const original = OwnedArmorCopy(
          id: 'one',
          itemId: 'ChestAnt',
          equipped: true,
          level: 7,
          route: 'sleek',
        );
        final duplicate = original.duplicate('two').withConfiguration(5, null);
        await OwnedArmorRepository.save('g1', [original, duplicate]);
        final rows = OwnedArmorRepository.load('g1');
        expect(rows.first.level, 7);
        expect(rows.first.route, 'sleek');
        expect(rows.first.withEquipped(false).route, 'sleek');
        expect(rows.last.level, 5);
        expect(rows.last.route, isNull);
        expect(rows.last.equipped, isFalse);
        expect(OwnedArmorRepository.load('g2'), isEmpty);
        final legacy = OwnedArmorCopy.fromJson({
          'id': 'old',
          'itemId': 'ChestAnt',
          'equipped': true,
        });
        expect(legacy.level, 0);
        expect(legacy.route, isNull);
      },
    );
  });

  test('snake uses one open surface spline and no fixed marker', () async {
    final points = await GarterSnakeRouteRepository.load();
    expect(points.length, 665);
    expect(points.first, isNot(points.last));
    expect(
      points.every((p) => p.dx >= 0 && p.dx <= 1 && p.dy >= 0 && p.dy <= 1),
      isTrue,
    );
    expect(canOpenCreatureMap(target('g2_garter_snake', 'g2')), isTrue);
    expect(canOpenCreatureMap(target('g1_garter_snake', 'g1')), isFalse);
    expect(canOpenCreatureMap(target('g2_unlocated', 'g2')), isFalse);
    expect(
      SnakeRoutePainter(points).shouldRepaint(SnakeRoutePainter(points)),
      isFalse,
    );
  });

  testWidgets('route is painted without creating a fixed marker', (
    tester,
  ) async {
    const transform = MapCoordinateTransform(
      worldBounds: Rect.fromLTWH(0, 0, 1, 1),
      sourceTextureSize: Size(100, 100),
      contentPixelBounds: Rect.fromLTWH(0, 0, 100, 100),
    );
    const definition = MapDefinition(
      layer: MapLayer.surface,
      texture: 'assets/g1/ngplus_tinted_toast.png',
      textureSize: Size(100, 100),
      coordinateTransform: transform,
    );
    const points = [Offset(.1, .2), Offset(.5, .6), Offset(.8, .4)];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: buildMapCanvas(
            definition: definition,
            markers: const [],
            route: points,
            onMarkerTap: (_) {},
          ),
        ),
      ),
    );
    await tester.pump();
    final paints = tester.widgetList<CustomPaint>(find.byType(CustomPaint));
    expect(paints.any((p) => p.painter is SnakeRoutePainter), isTrue);
    expect(tester.takeException(), isNull);
  });

  for (final (locale, title) in [
    (const Locale('en'), 'Stun resistance'),
    (const Locale('es'), 'Resistencia al aturdimiento'),
    (const Locale('ru'), 'Сопротивление оглушению'),
    (const Locale('pt', 'BR'), 'Resistência a atordoamento'),
  ]) {
    testWidgets('airborne stun is accessible at compact width in $locale', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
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
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 700),
              textScaler: TextScaler.linear(1.5),
            ),
            child: Scaffold(
              body: SingleChildScrollView(
                child: StunResistancePanel(
                  combat: CreatureCombatContext(target('g1_mosquito', 'g1')),
                  modelLoader: () async {
                    final bytes = File(
                      'assets/data/weapon_models_v2/g1/g1_mosquito.axm',
                    ).readAsBytesSync();
                    final model = decodeRecommendationModel(
                      bytes.buffer.asByteData(
                        bytes.offsetInBytes,
                        bytes.lengthInBytes,
                      ),
                    );
                    model['constants'] = jsonDecode(
                      File(
                        'assets/data/weapon_models_v2/g1/constants.json',
                      ).readAsStringSync(),
                    );
                    return model;
                  },
                ),
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 30 && find.text(title).evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text(title), findsOneWidget);
      expect(find.byType(SwitchListTile), findsOneWidget);
      await tester.tap(find.byType(SwitchListTile));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'G1 armor shows localized base protection and hidden route effects',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: G1ArmorDetails(id: 'BossChestBroodmother', route: 'sleek'),
            ),
          ),
        ),
      );
      for (
        var i = 0;
        i < 30 && find.text('Base protection').evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Base protection'), findsOneWidget);
      expect(find.textContaining('15.00%'), findsOneWidget);
      expect(find.text('Venom Coating'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
