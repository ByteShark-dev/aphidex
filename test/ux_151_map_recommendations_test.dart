import 'dart:io';

import 'package:aphidex/data/g1_encounter_repository.dart';
import 'package:aphidex/data/weapon_presentation.dart';
import 'package:aphidex/data/enemy_repository.dart';
import 'package:aphidex/i18n/app_localizations.dart';
import 'package:aphidex/models/enemy.dart';
import 'package:aphidex/models/location.dart';
import 'package:aphidex/services/weapon_recommendations_v2.dart';
import 'package:aphidex/widgets/map_ng_badge.dart';
import 'package:aphidex/widgets/weapon_recommendations_section_v2.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const normal = LocationRecord(
    id: 'normal',
    targetType: MapTargetType.creature,
    targetId: 'ant',
    layer: MapLayer.surface,
    u: .2,
    v: .3,
    type: 'spawn',
    conditional: false,
  );
  const exclusive = LocationRecord(
    id: 'ng',
    targetType: MapTargetType.equipment,
    targetId: 'weapon',
    layer: MapLayer.surface,
    u: .2,
    v: .3,
    type: 'pickup',
    conditional: false,
    ngPlusMin: 2,
    ngPlusExclusive: true,
  );
  const conditional = LocationRecord(
    id: 'conditional',
    targetType: MapTargetType.creature,
    targetId: 'ant',
    layer: MapLayer.surface,
    u: .2,
    v: .3,
    type: 'spawn',
    conditional: true,
    ngPlusConditional: true,
  );

  test('NG+ clusters distinguish exclusive, mixed and unknown conditions', () {
    expect(mapNgState([normal]), MapNgState.none);
    expect(mapNgState([exclusive]), MapNgState.exclusive);
    expect(mapNgState([exclusive, normal]), MapNgState.mixed);
    expect(mapNgState([conditional]), MapNgState.conditional);
    expect(mapNgState([conditional, normal]), MapNgState.mixed);
  });

  test(
    'native G1 spawn conditions use verified minima only',
    () async {
      final data = await G1EncounterRepository.load();
      final markers = data.markers.toList();
      expect(markers.where((m) => m.hasNgCondition), isNotEmpty);
      expect(markers.where((m) => !m.hasNgCondition), isNotEmpty);
      expect(markers.any((m) => m.ngPlusExclusive && m.ngPlusMin != null), isTrue);
      for (final marker in markers.where((m) => m.hasNgCondition)) {
        final rows = (data.records[marker.id]!['rows'] as List).cast<Map>();
        expect(rows.any((r) => r['ng'] != null), isTrue);
        if (marker.ngPlusExclusive) {
          expect(rows.every((r) => ((r['ng'] as Map?)?['minNgPlus'] as int? ?? 0) > 0), isTrue);
        }
      }
    },
  );

  for (final locale in [
    const Locale('en'),
    const Locale('es'),
    const Locale('ru'),
    const Locale('pt', 'BR'),
  ]) {
    testWidgets('NG+ badges remain distinct and accessible in $locale', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const Scaffold(
            body: Row(
              children: [
                MapNgBadge(state: MapNgState.exclusive, minimum: 2),
                MapNgBadge(state: MapNgState.mixed),
                MapNgBadge(state: MapNgState.conditional),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('NG+2'), findsOneWidget);
      expect(find.text('NG+'), findsNWidgets(2));
      expect(find.byType(Image), findsNWidgets(3));
      final semantics = tester.ensureSemantics();
      await tester.pump();
      expect(
        find.bySemanticsLabel(switch (locale.languageCode) {
          'es' => 'Incluye fuentes NG+',
          'ru' => 'Есть источники NG+',
          'pt' => 'Inclui fontes NG+',
          _ => 'Includes NG+ sources',
        }),
        findsOneWidget,
      );
      semantics.dispose();
    });
  }

  late Directory temp;
  late Enemy g1;
  late Enemy g2;
  final optionsByGame = <String, WeaponOptions>{};
  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('aphidex-ux-151');
    Hive.init(temp.path);
    await Hive.openBox('aphidex');
    for (final game in ['g1', 'g2']) {
      optionsByGame[game] = await WeaponRecommendationRepository.options(game);
    }
    g1 = await EnemyRepository.loadDetail('g1', 'g1_red_worker_ant', 'en');
    g2 = await EnemyRepository.loadDetail('g2', 'g2_red_worker_ant', 'en');
  });
  tearDownAll(() async {
    await Hive.close();
    await temp.delete(recursive: true);
  });

  testWidgets(
    'real G1 and G2 recommendations support locale and orientation changes',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      for (final game in ['g1', 'g2']) {
        Widget app(Locale locale) => MaterialApp(
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: SingleChildScrollView(
              child: WeaponRecommendationsSection(
                enemy: game == 'g1' ? g1 : g2,
              ),
            ),
          ),
        );
        tester.view.physicalSize = const Size(400, 900);
        await tester.pumpWidget(app(const Locale('en')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Weapon recommendations').first);
        // Timed simulations run in a separate isolate.
        for (var i = 0; i < 600; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          if (find.text('Top').evaluate().isNotEmpty) break;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)),
          );
        }
        expect(find.text('Top'), findsOneWidget);
        final options = optionsByGame[game]!;
        final weaponIcons = options.weapons.keys
            .map((id) => WeaponPresentation.icon(game, id))
            .whereType<String>()
            .toSet();
        final renderedAssets = tester.widgetList<Image>(find.byType(Image)).map(
          (image) {
            final provider = image.image;
            if (provider is AssetImage) return provider.assetName;
            if (provider is ResizeImage &&
                provider.imageProvider is AssetImage) {
              return (provider.imageProvider as AssetImage).assetName;
            }
            return '';
          },
        );
        expect(renderedAssets.any(weaponIcons.contains), isTrue);
        expect(find.byType(DropdownButton<int>), findsWidgets);
        expect(find.byType(ChoiceChip), findsWidgets);
        final tiers = find.byType(ChoiceChip).last;
        await tester.ensureVisible(tiers);
        await tester.tap(tiers);
        await tester.pumpAndSettle();
        for (final locale in [
          const Locale('en'),
          const Locale('es'),
          const Locale('ru'),
          const Locale('pt', 'BR'),
        ]) {
          for (final size in [const Size(400, 900), const Size(900, 400)]) {
            tester.view.physicalSize = size;
            await tester.pumpWidget(app(locale));
            await tester.pumpAndSettle();
            final top = switch (locale.languageCode) {
              'es' => 'Principales',
              'ru' => 'Лучшие',
              'pt' => 'Principais',
              _ => 'Top',
            };
            expect(find.text(top), findsOneWidget);
            expect(find.byType(Image), findsWidgets);
            expect(tester.takeException(), isNull);
          }
        }
        expect(find.byType(InkWell), findsWidgets);
        final details = find
            .byWidgetPredicate(
              (widget) =>
                  widget is Semantics &&
                  (widget.properties.label?.contains(
                        'Detalhes da estimativa',
                      ) ??
                      false),
            )
            .first;
        await tester.ensureVisible(details);
        await tester.tap(details);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.byType(Image), findsWidgets);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
