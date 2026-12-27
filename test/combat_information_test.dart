import 'dart:convert';
import 'dart:io';

import 'package:aphidex/models/enemy.dart';
import 'package:aphidex/services/recommendation_model_codec.dart';
import 'package:aphidex/widgets/combat_information.dart';
import 'package:aphidex/widgets/global_damage_reduction.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Axl catalog reduction is separate without modifying resistance data',
    () {
      final catalog =
          jsonDecode(File('assets/data/enemies_g2.json').readAsStringSync())
              as List;
      final axl = catalog.cast<Map>().firstWhere((e) => e['id'] == 'g2_axl');
      final bonuses = (axl['resistancesV2'] as List)
          .cast<Map>()
          .map((row) => BonusInfo.fromJson(row.cast<String, dynamic>()))
          .toList();
      expect(globalDamageReduction(bonuses)?.bonusPct, 75);
      expect(
        specificResistances(bonuses).map((b) => b.type),
        containsAll(['fresh', 'stabbing', 'venom', 'explosive', 'water']),
      );
      expect(specificResistances(bonuses).any((b) => b.type == 'all'), isFalse);
      expect(bonuses.any((b) => b.type == 'all'), isTrue);
      expect(
        globalDamageReduction(const [BonusInfo(type: 'all', bonusPct: 0)]),
        isNull,
      );
      expect(
        globalDamageReduction(const [
          BonusInfo(type: 'all', bonusPct: 25),
        ])?.bonusPct,
        25,
      );
    },
  );

  test('V2 examples retain separate game and creature conditions', () {
    Map<String, dynamic> profile(String game, String id) {
      final bytes = File(
        'assets/data/weapon_models_v2/$game/$id.axm',
      ).readAsBytesSync();
      return decodeRecommendationModel(
        bytes.buffer.asByteData(bytes.offsetInBytes, bytes.lengthInBytes),
      );
    }

    final g1 = profile('g1', 'g1_mosquito');
    final g2 = profile('g2', 'g2_tiger_mosquito');
    final termite = profile('g2', 'g2_termite_soldier');
    expect((g1['reaction'] as Map)['bOnlyStunWhileFlying'], isTrue);
    expect((g2['reaction'] as Map)['bOnlyStunWhileFlying'], isTrue);
    expect(g1.containsKey('guardDuration'), isFalse);
    expect(termite['guardDuration'], greaterThan(0));
    expect(termite['guardCooldown'], greaterThan(0));
    expect((termite['reaction'] as Map)['MaxPoise'], isNotNull);
  });

  for (final brightness in Brightness.values) {
    for (final (language, title, value) in [
      ('es', '¡Enemigo resistente!', 'Reducción global del daño · -75%'),
      ('en', 'Resistant enemy', 'Global damage reduction · -75%'),
      ('ru', 'Устойчивый противник', 'Общее снижение урона · -75%'),
    ]) {
      testWidgets('notice $language $brightness fits small screens', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              brightness: brightness,
              colorScheme: ColorScheme.fromSeed(
                seedColor: Colors.green,
                brightness: brightness,
              ),
            ),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 640),
                textScaler: TextScaler.linear(1.5),
              ),
              child: Scaffold(
                body: SingleChildScrollView(
                  child: Center(
                    child: SizedBox(
                      width: 300,
                      child: GlobalDamageReductionNotice(
                        bonus: const BonusInfo(type: 'all', bonusPct: 75),
                        language: language,
                        condition: 'Phase 2',
                        healthThreshold: 40,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(find.text(title), findsOneWidget);
        expect(find.text(value), findsOneWidget);
        expect(find.text('Phase 2'), findsOneWidget);
        expect(find.textContaining('40%'), findsOneWidget);
        expect(tester.takeException(), isNull);
        semantics.dispose();
      });
    }
  }

  testWidgets('combat information switches games and localizes explanations', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('es'),
        supportedLocales: const [Locale('es'), Locale('en'), Locale('ru')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: const Scaffold(
          body: SingleChildScrollView(child: CombatInformationSection()),
        ),
      ),
    );
    expect(find.text('Información de combate'), findsOneWidget);
    expect(find.text('Guardia enemiga'), findsOneWidget);
    await tester.tap(find.text('Grounded 1'));
    await tester.pump();
    expect(
      find.textContaining('Hay perfiles individuales de aturdimiento'),
      findsOneWidget,
    );
    expect(find.textContaining('G1 V2'), findsNothing);
    expect(find.text('Mosquito'), findsOneWidget);
  });
}
