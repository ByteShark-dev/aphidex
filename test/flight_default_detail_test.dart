import 'dart:io';

import 'package:aphidex/data/enemy_repository.dart';
import 'package:aphidex/i18n/app_localizations.dart';
import 'package:aphidex/models/creature_combat_context.dart';
import 'package:aphidex/models/enemy.dart';
import 'package:aphidex/screens/enemy_detail_screen.dart';
import 'package:aphidex/services/stun_presentation.dart';
import 'package:aphidex/services/weapon_simulation_recommendations.dart';
import 'package:aphidex/widgets/stun_resistance_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  final enemies = <String, Enemy>{};
  final models = <String, Map<String, dynamic>>{};
  final constants = <String, Map<String, dynamic>>{};

  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('aphidex-flight');
    Hive.init(temp.path);
    await Hive.openBox('aphidex');
    for (final game in ['g1', 'g2']) {
      constants[game] = await WeaponSimulationRepository.constants(game);
    }
    for (final (game, id) in [
      ('g1', 'g1_mosquito'),
      ('g1', 'g1_red_worker_ant'),
      ('g2', 'g2_bee'),
      ('g2', 'g2_red_worker_ant'),
      ('g2', 'g2_ogre_diving_bell_spider'),
      ('g2', 'g2_ogrr_tiger_mosquito'),
    ]) {
      enemies[id] = await EnemyRepository.loadDetail(game, id, 'en');
      models[id] = await WeaponSimulationRepository.encounter(game, id);
    }
    final id = 'g2_ogrr_tiger_mosquito';
    models['$id:fresh'] = await WeaponSimulationRepository.variant(
      'g2',
      id,
      infusionId: 'fresh',
    );
    models['$id:spicy'] = await WeaponSimulationRepository.variant(
      'g2',
      id,
      infusionId: 'spicy',
    );
  });

  tearDownAll(() async {
    await Hive.close();
    await temp.delete(recursive: true);
  });

  Widget app(Widget child) => MaterialApp(
    locale: const Locale('en'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );

  Future<void> waitForPanel(WidgetTester tester) async {
    for (
      var i = 0;
      i < 200 && find.text('Stun resistance').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Stun resistance'), findsOneWidget);
  }

  testWidgets(
    'flying G1/G2 defaults drive the stun calculation and can be toggled',
    (tester) async {
      for (final id in ['g1_mosquito', 'g2_bee']) {
        await tester.pumpWidget(
          app(
            StunResistancePanel(
              key: ValueKey(id),
              combat: CreatureCombatContext(enemies[id]!),
            ),
          ),
        );
        await waitForPanel(tester);
        final toggle = find.byType(SwitchListTile);
        expect(tester.widget<SwitchListTile>(toggle).value, isTrue, reason: id);
        final model = models[id]!;
        final result = StunPresentation.resolve(
          reaction: model['reaction'] as Map?,
          constants: constants[enemies[id]!.game],
          canFly: true,
          airborne: true,
          immuneFlying: model['immuneFlyingStun'] == true,
        );
        expect(result.contribution, isNotNull);
        final points = result.contribution!;
        final formatted = points == points.roundToDouble()
            ? points.toInt().toString()
            : points.toString();
        expect(find.textContaining('($formatted points each)'), findsOneWidget);
        await tester.tap(toggle);
        await tester.pump();
        expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
        final ground = StunPresentation.resolve(
          reaction: model['reaction'] as Map?,
          constants: constants[enemies[id]!.game],
          canFly: true,
          airborne: false,
          immuneFlying: model['immuneFlyingStun'] == true,
        );
        if (ground.contribution != null) {
          final points = ground.contribution!;
          final formatted = points == points.roundToDouble()
              ? points.toInt().toString()
              : points.toString();
          expect(
            find.textContaining('($formatted points each)'),
            findsOneWidget,
          );
        }
        await tester.tap(toggle);
        await tester.pump();
        expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      }
    },
  );

  testWidgets(
    'ground and underwater creatures do not gain an airborne switch',
    (tester) async {
      for (final id in [
        'g1_red_worker_ant',
        'g2_red_worker_ant',
        'g2_ogre_diving_bell_spider',
      ]) {
        await tester.pumpWidget(
          app(
            StunResistancePanel(
              key: ValueKey(id),
              combat: CreatureCombatContext(enemies[id]!),
            ),
          ),
        );
        await waitForPanel(tester);
        expect(find.byType(SwitchListTile), findsNothing, reason: id);
      }
    },
  );

  testWidgets(
    'changing variant or creature resets default without leaking selection',
    (tester) async {
      final enemy = enemies['g2_ogrr_tiger_mosquito']!;
      for (final infusion in ['fresh', 'spicy']) {
        await tester.pumpWidget(
          app(
            StunResistancePanel(
              combat: CreatureCombatContext(
                enemy,
                infusion: enemy.infusions.singleWhere((i) => i.id == infusion),
              ),
            ),
          ),
        );
        await waitForPanel(tester);
        final toggle = find.byType(SwitchListTile);
        expect(
          tester.widget<SwitchListTile>(toggle).value,
          isTrue,
          reason: infusion,
        );
        await tester.tap(toggle);
        await tester.pump();
        expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      }
      await tester.pumpWidget(
        app(
          StunResistancePanel(
            combat: CreatureCombatContext(enemies['g2_red_worker_ant']!),
          ),
        ),
      );
      await waitForPanel(tester);
      expect(find.byType(SwitchListTile), findsNothing);
    },
  );

  testWidgets('detail navigation preserves a manual flight selection', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: EnemyDetailScreen(
          enemy: enemies['g1_mosquito'],
          initialCombat: true,
        ),
      ),
    );
    await waitForPanel(tester);
    final toggle = find.byType(SwitchListTile);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pump();
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    await tester.tap(find.text('Summary').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Combat').first);
    await waitForPanel(tester);
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
  });

  testWidgets('detail keeps each infusion flight choice independently', (
    tester,
  ) async {
    final enemy = enemies['g2_ogrr_tiger_mosquito']!;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: EnemyDetailScreen(enemy: enemy, initialInfusionId: 'fresh'),
      ),
    );
    await waitForPanel(tester);
    final toggle = find.byType(SwitchListTile);
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pump();
    Future<void> select(String id) async {
      final controller = tester
          .widget<ListView>(find.byType(ListView))
          .controller!;
      controller.jumpTo(0);
      await tester.pump();
      final label = enemy.infusions
          .singleWhere((i) => i.id == id)
          .name
          .resolve('en');
      final chip = find.widgetWithText(ChoiceChip, label);
      expect(chip, findsOneWidget);
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)),
      );
      await tester.pump();
      await tester.scrollUntilVisible(
        find.text('Stun resistance'),
        500,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await waitForPanel(tester);
    }

    await select('spicy');
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    await select('fresh');
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
  });
}
