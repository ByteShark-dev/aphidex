import 'dart:convert';
import 'dart:io';

import 'package:aphidex/data/content_repositories.dart';
import 'package:aphidex/data/effect_catalog.dart';
import 'package:aphidex/data/weapon_presentation.dart';
import 'package:aphidex/i18n/app_localizations.dart';
import 'package:aphidex/models/defense_event.dart';
import 'package:aphidex/models/enemy.dart';
import 'package:aphidex/screens/defense_detail_screen.dart';
import 'package:aphidex/screens/enemy_detail_screen.dart';
import 'package:aphidex/services/defense_loadout_coverage.dart';
import 'package:aphidex/services/weapon_recommendations_v2.dart';
import 'package:aphidex/services/weapon_simulation_recommendations.dart';
import 'package:aphidex/widgets/combat_information.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late DefenseDetail defense;
  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('aphidex-final-qa');
    Hive.init(temp.path);
    await Hive.openBox('aphidex');
    defense = (await DefenseRepository.find(
      'g2_mixr_defenses',
      ptBrPreview: true,
    ))!;
  });
  tearDownAll(() async {
    await Hive.close();
    await temp.delete(recursive: true);
  });

  Widget app(Widget home, Locale locale) => MaterialApp(
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: home,
  );

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    for (var attempt = 0; attempt < 4; attempt++) {
      await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
      await tester.pumpAndSettle();
      if (finder.hitTestable().evaluate().isNotEmpty) {
        await tester.tap(finder);
        await tester.pumpAndSettle();
        return;
      }
    }
    fail('Could not bring the control into the viewport');
  }

  WeaponEstimate estimate(String id) => WeaponEstimate.simulated(
    WeaponChoice(
      instanceId: '',
      weapon: id,
      level: 0,
      tier: 2,
      flavor: 'base',
      ammo: '',
      attackMode: 'normal',
      attackRoute: 'primary',
    ),
    cases: 2,
    wins: 2,
    fastest: 2,
    slowest: 3,
  );

  for (final tablet in [false, true]) {
    testWidgets(
      'real defense scroll storage, expansion and event/mode changes (tablet: $tablet)',
      (tester) async {
        tester.view.physicalSize = tablet
            ? const Size(2000, 1200)
            : const Size(1000, 720);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final bucket = PageStorageBucket();
        final calls = <String>[];
        Future<DefenseCoverageResult> loader({
          required String game,
          required DefensePopulation population,
          required WeaponRecommendationMode mode,
          required List<WeaponChoice> profiles,
          bool Function()? active,
        }) async {
          calls.add('$game:${population.known}:${mode.name}');
          final target = population.counts.keys.first;
          return DefenseCoverageResult(
            [
              DefenseLoadoutChoice(
                estimate('AntClub'),
                {target},
                {'surface'},
                false,
              ),
              DefenseLoadoutChoice(
                estimate('Bow'),
                {target},
                {'surface'},
                true,
              ),
            ],
            population.counts[target]!,
            {},
          );
        }

        await tester.pumpWidget(
          app(
            PageStorage(
              bucket: bucket,
              child: Scaffold(
                body: DefenseDetailScreen(
                  embedded: true,
                  defenseId: defense.id,
                  defenseOverride: defense,
                  enemiesOverride: const [],
                  coverageLoaderOverride: loader,
                  coverageOptionsOverride: WeaponOptions(
                    'g2',
                    {},
                    [],
                    {},
                    {},
                    {},
                  ),
                ),
              ),
            ),
            const Locale('pt', 'BR'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('MIX.R da estufa'), findsOneWidget);
        expect(find.textContaining('Difícil'), findsOneWidget);
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
        await tester.pumpAndSettle();
        final scroll = tester.element(find.byType(CustomScrollView));
        expect(bucket.readState(scroll), isA<double>());
        expect(bucket.readState(scroll), greaterThan(0));
        await tester.ensureVisible(find.text('Equipamento e recompensas'));
        await tester.tap(find.text('Equipamento e recompensas'));
        await tester.pumpAndSettle();
        expect(find.text('Cão de Guarda'), findsOneWidget);
        await tapVisible(tester, find.text('Calcular cobertura'));
        expect(calls, ['g2:72:base']);
        expect(tester.takeException(), isNull);
        final tiles = find.byType(ExpansionTile);
        expect(tiles, findsNWidgets(2));
        final baseKey = tester.widget<ExpansionTile>(tiles.first).key;
        final firstHeader = find
            .descendant(of: tiles.first, matching: find.byType(ListTile))
            .first;
        await tester.ensureVisible(firstHeader);
        await tester.pumpAndSettle();
        await tester.tap(firstHeader);
        await tester.pumpAndSettle();
        expect(find.textContaining('Rota de ataque da fonte'), findsOneWidget);
        tester
            .widget<CustomScrollView>(find.byType(CustomScrollView))
            .controller!
            .jumpTo(0);
        await tester.pumpAndSettle();
        await tester.tap(find.byType(DropdownButtonFormField<int>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('MIX.R do piquenique').last);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Equipamento e recompensas'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(ChoiceChip, 'Equipamento e recompensas'),
        );
        await tester.pumpAndSettle();
        await tapVisible(tester, find.text('Calcular cobertura'));
        expect(calls.last, 'g2:38:base');
        expect(tester.widget<ExpansionTile>(tiles.first).key, isNot(baseKey));
        await tester.ensureVisible(find.text('Máximo NG+0'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ChoiceChip, 'Máximo NG+0'));
        await tester.pumpAndSettle();
        await tapVisible(tester, find.text('Calcular cobertura'));
        expect(calls.last, 'g2:38:maximum');
        final maximumKey = tester.widget<ExpansionTile>(tiles.first).key;
        expect(maximumKey, isNot(baseKey));
        await tester.ensureVisible(firstHeader);
        await tester.pumpAndSettle();
        await tester.tap(firstHeader);
        await tester.pumpAndSettle();
        expect(find.textContaining('Rota de ataque da fonte'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final locale in const [
    Locale('en'),
    Locale('es'),
    Locale('ru'),
    Locale('pt', 'BR'),
  ]) {
    testWidgets(
      'effect labels and combat link use canonical presentation in ${locale.toLanguageTag()}',
      (tester) async {
        final size = switch (locale.languageCode) {
          'ru' => const Size(360, 780),
          'pt' => const Size(390, 844),
          'es' => const Size(768, 1024),
          _ => const Size(1280, 800),
        };
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final json =
            jsonDecode(
                  File(
                    'assets/data/creatures/en/details/g2_red_worker_ant.json',
                  ).readAsStringSync(),
                )
                as Map<String, dynamic>;
        json['resistancesV2'] = [
          {'type': 'chopping', 'bonusPct': 25},
        ];
        json['immunities'] = ['spicy'];
        final enemy = Enemy.fromJson(json);
        await tester.runAsync(() => WeaponSimulationRepository.coverage());
        await tester.pumpWidget(
          app(EnemyDetailScreen(enemy: enemy, initialCombat: true), locale),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        final language = locale.languageCode;
        final profile = language == 'ru'
            ? 'Боевой профиль'
            : language == 'en'
            ? 'Combat profile'
            : 'Perfil de combate';
        final scrollable = find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(
          find.byType(CombatProfileLink),
          450,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump();
        expect(find.text(profile, skipOffstage: false), findsOneWidget);
        for (final id in ['spicy', 'stabbing', 'chopping']) {
          final expected = effectCatalogEntryById(id)!.nameFor(language);
          final label = find.textContaining(expected);
          await tester.scrollUntilVisible(
            label.first,
            450,
            scrollable: scrollable,
          );
          expect(label, findsWidgets);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  test(
    'G2 bomb arrow has a source row but no localized catalog label',
    () async {
      await WeaponRecommendationRepository.options('g2');
      expect(
        WeaponPresentation.item('g2', 'ArrowBomb', 'pt'),
        WeaponPresentation.unknown('pt'),
      );
      expect(WeaponPresentation.item('g1', 'ArrowBomb', 'pt'), 'Flecha Bomba');
    },
  );
}
