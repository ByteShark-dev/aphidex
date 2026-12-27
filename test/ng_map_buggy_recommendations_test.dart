import 'dart:io';

import 'package:aphidex/data/content_repositories.dart';
import 'package:aphidex/data/enemy_repository.dart';
import 'package:aphidex/i18n/app_localizations.dart';
import 'package:aphidex/models/creature_combat_context.dart';
import 'package:aphidex/models/enemy.dart';
import 'package:aphidex/models/location.dart';
import 'package:aphidex/screens/map_screen.dart';
import 'package:aphidex/services/weapon_simulation_recommendations.dart';
import 'package:aphidex/services/weapon_recommendations_v2.dart';
import 'package:aphidex/widgets/weapon_recommendations_section_v2.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

const definition = MapDefinition(
  layer: MapLayer.surface,
  texture: 'assets/g2/map/surface.webp',
  textureSize: Size(1000, 1000),
  coordinateTransform: MapCoordinateTransform(
    worldBounds: Rect.fromLTWH(0, 0, 1, 1),
    sourceTextureSize: Size(1000, 1000),
    contentPixelBounds: Rect.fromLTWH(0, 0, 1000, 1000),
  ),
);
const ng = LocationRecord(
  id: 'ng',
  targetType: MapTargetType.creature,
  targetId: 'ant',
  layer: MapLayer.surface,
  u: .12,
  v: .12,
  type: 'spawn',
  conditional: false,
  ngPlusMin: 2,
  ngPlusExclusive: true,
);
const normal = LocationRecord(
  id: 'normal',
  targetType: MapTargetType.creature,
  targetId: 'ant',
  layer: MapLayer.surface,
  u: .12,
  v: .12,
  type: 'spawn',
  conditional: false,
);
const conditional = LocationRecord(
  id: 'conditional',
  targetType: MapTargetType.creature,
  targetId: 'ant',
  layer: MapLayer.surface,
  u: .12,
  v: .12,
  type: 'spawn',
  conditional: true,
  ngPlusConditional: true,
);
const purple = Color(0xffca5aff);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget app(Widget child, [Locale locale = const Locale('en')]) => MaterialApp(
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: Scaffold(body: child),
  );

  testWidgets(
    'exclusive map markers are purple at every zoom; mixed stays distinct',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 400);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      Future<TransformationController> show(
        List<LocationRecord> markers,
      ) async {
        await tester.pumpWidget(
          app(
            buildMapCanvasForTesting(
              definition: definition,
              markers: markers,
              focusResults: false,
              onMarkerTap: (_) {},
            ),
          ),
        );
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        return tester
            .widget<InteractiveViewer>(
              find.byKey(const ValueKey('map-interactive-viewer')),
            )
            .transformationController!;
      }

      Future<void> zoom(
        TransformationController controller,
        double scale,
      ) async {
        controller.value = Matrix4.diagonal3Values(scale, scale, 1);
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      var controller = await show([ng, ng]);
      final cluster = find.byKey(const ValueKey('map-cluster-marker'));
      Color? clusterColor() => tester
          .widgetList<Container>(
            find.descendant(of: cluster, matching: find.byType(Container)),
          )
          .map((c) => c.decoration)
          .whereType<BoxDecoration>()
          .first
          .color;
      expect(cluster, findsOneWidget);
      expect(clusterColor(), purple);

      controller = await show([ng, normal]);
      expect(clusterColor(), isNot(purple));
      controller = await show([conditional]);
      expect(clusterColor(), isNot(purple));

      controller = await show([ng]);
      await zoom(controller, 1.2);
      final pointer = find.byKey(const ValueKey('map-pointer-marker'));
      expect(pointer, findsOneWidget);
      final decoration =
          tester
                  .widget<DecoratedBox>(
                    find
                        .descendant(
                          of: pointer,
                          matching: find.byType(DecoratedBox),
                        )
                        .first,
                  )
                  .decoration
              as BoxDecoration;
      expect(decoration.color, purple);
      await zoom(controller, 2.8);
      final card = find.byKey(const ValueKey('map-mini-card-marker'));
      expect(card, findsOneWidget);
      final pin = tester.widget<Icon>(
        find.descendant(of: card, matching: find.byIcon(Icons.location_on)),
      );
      expect(pin.color, purple);
    },
  );

  late Directory temp;
  late Enemy buggy;
  late Enemy spider;
  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('aphidex-ng-buggy');
    Hive.init(temp.path);
    await Hive.openBox('aphidex');
    buggy = await EnemyRepository.loadDetail(
      'g2',
      'g2_buggy_red_soldier_ant',
      'en',
    );
    spider = await EnemyRepository.loadDetail(
      'g2',
      'g2_ogre_diving_bell_spider',
      'en',
    );
    await WeaponSimulationRepository.variant(
      'g2',
      spider.id,
      infusionId: 'fresh',
    );
    await CombatRecommendationRepository.load();
    await WeaponRecommendationRepository.options('g2');
  });
  tearDownAll(() async {
    await Hive.close();
    await temp.delete(recursive: true);
  });

  testWidgets('tamed buggy has no weapon recommendations', (tester) async {
    await tester.pumpWidget(
      app(WeaponRecommendationsSection(enemy: buggy, contextLabel: '')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Weapon recommendations'), findsNothing);
    expect(find.textContaining('Selected context'), findsNothing);
  });

  for (final (locale, notice) in [
    (const Locale('en'), 'Underwater combat'),
    (const Locale('es'), 'Combate submarino'),
    (const Locale('ru'), 'Подводный бой'),
    (const Locale('pt', 'BR'), 'Combate subaquático'),
  ]) {
    testWidgets('underwater affinity explains limited weapons in $locale', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(
          SingleChildScrollView(
            child: WeaponRecommendationsSection(
              enemy: spider,
              combatContext: CreatureCombatContext(
                spider,
                infusion: spider.infusions.singleWhere((i) => i.id == 'fresh'),
              ),
              contextLabel: '',
            ),
          ),
          locale,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byType(ListTile),
        findsOneWidget,
        reason:
            'killable=${spider.isKillable}, hidden=${spider.hideHealth}, '
            'kind=${spider.entryKind}, buggy=${spider.buggyProfile}',
      );
      await tester.tap(find.byType(ListTile).first);
      for (var i = 0; i < 200 && find.text(notice).evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text(notice), findsOneWidget);
      final limited = switch (locale.languageCode) {
        'es' => 'Hay menos opciones de armas bajo el agua.',
        'ru' => 'Под водой выбор оружия ограничен.',
        'pt' => 'As opções de armas são limitadas debaixo d’água.',
        _ => 'Weapon choices are limited underwater.',
      };
      expect(find.text(limited), findsOneWidget);
      expect(find.textContaining('Selected context · '), findsNothing);
    });
  }
}
