import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aphidex/models/defense_event.dart';
import 'package:aphidex/screens/defense_detail_screen.dart';
import 'package:aphidex/services/defense_loadout_coverage.dart';
import 'package:aphidex/services/weapon_recommendations_v2.dart';
import 'package:aphidex/widgets/defense_loadout_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

DefensePopulation population(
  String game,
  Map<String, int> counts, {
  int? total,
}) => DefensePopulation.fromSources(
  game: game,
  attackers: [
    for (final e in counts.entries)
      DefenseAttacker(technicalId: e.key, publicId: e.key, count: e.value),
  ],
  groups: const [],
  declared: total,
);

WeaponEstimate estimate(
  String weapon, {
  String route = 'primary',
  String group = 'simulated',
  int cases = 2,
  int wins = 2,
}) => WeaponEstimate.simulated(
  WeaponChoice(
    instanceId: '',
    weapon: weapon,
    level: 0,
    tier: 1,
    flavor: 'base',
    ammo: '',
    attackMode: 'normal',
    attackRoute: route,
  ),
  cases: cases,
  wins: wins,
  fastest: 1,
  slowest: 2,
  group: group,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('aphidex-defense-test');
    Hive.init(temp.path);
    await Hive.openBox('aphidex');
  });
  tearDownAll(() async {
    await Hive.close();
    await temp.delete(recursive: true);
  });

  test('does not double count scheduled groups or cross games', () {
    final p = DefensePopulation.fromSources(
      game: 'g2',
      declared: 10,
      attackers: const [
        DefenseAttacker(technicalId: 'a', publicId: 'g2_a', count: 4),
        DefenseAttacker(technicalId: 'b', publicId: null, count: 2),
        DefenseAttacker(technicalId: 'c', publicId: 'g1_c', count: 2),
      ],
      groups: const [
        ScheduledGroup(
          sourceIndex: 0,
          displayOrdinal: 1,
          compositionStatus: 'partial_source_anchors',
          creatures: [
            ScheduledCreature(technicalId: 'a', publicId: 'g2_a', count: 3),
          ],
        ),
      ],
    );
    expect(p.counts, {'g2_a': 4});
    expect(p.known, 4);
    expect(p.partial, isTrue);
    expect(p.consistent, isTrue);
    expect(population('g2', {'g2_a': 5}, total: 4).consistent, isFalse);
    final fallback = DefensePopulation.fromSources(
      game: 'g2',
      attackers: const [],
      groups: const [
        ScheduledGroup(
          sourceIndex: 0,
          displayOrdinal: 1,
          creatures: [
            ScheduledCreature(technicalId: 'a', publicId: 'g2_a', count: 3),
          ],
        ),
      ],
    );
    expect(fallback.known, 3);
    expect(fallback.partial, isTrue);
  });

  test('real G2 events preserve identified totals and partial schedules', () {
    final raw =
        jsonDecode(File('assets/data/g2/defenses.json').readAsStringSync())
            as Map;
    final events = (raw['entries'] as List)
        .cast<Map>()
        .map((e) => DefenseDetail.fromJson(e.cast<String, dynamic>()))
        .toList();
    final expected = {
      'mixr_greenhouse': 72,
      'mixr_picnic': 38,
      'mixr_resting': 61,
      'ice_sickles': 31,
    };
    for (final event in events) {
      for (final variant in event.variants) {
        final p = DefensePopulation.fromSources(
          game: 'g2',
          attackers: variant.attackers,
          groups: variant.groups,
          declared: variant.totalCreatures,
        );
        expect(p.known, expected[variant.id]);
        expect(p.consistent, isTrue);
        if (variant.id != 'ice_sickles') expect(p.partial, isTrue);
      }
    }
    expect(events.expand((e) => e.variants).length, expected.length);
  });

  test(
    'selects up to three distinct weapons using exact configurations and known counts',
    () {
      final a = estimate('a');
      final b = estimate('b');
      final c = estimate('c');
      final bad = estimate('bad', group: 'conditional');
      final incomplete = estimate('incomplete', wins: 1);
      final result = selectDefenseLoadout(
        population('g2', {
          'g2_x': 5,
          'g2_y': 3,
          'g2_z': 2,
          'g2_missing': 4,
        }, total: 20),
        [
          DefenseTargetResults('g2_x', 'surface', [a, bad, incomplete], {}),
          DefenseTargetResults('g2_y', 'underwater', [b], {}),
          DefenseTargetResults('g2_z', 'surface', [c], {}),
        ],
      );
      expect(result.choices.map((c) => c.estimate.weapon), ['a', 'b', 'c']);
      expect(result.covered, 10);
      expect(result.unmodeled, {'g2_missing'});
      expect(result.choices[1].media, {'underwater'});
      expect(
        selectDefenseLoadout(population('g2', {'g2_x': 5}, total: 4), [
          DefenseTargetResults('g2_x', 'surface', [a], {}),
        ]).choices,
        isEmpty,
      );
    },
  );

  test('keeps a verified ranged alternative without inflating coverage', () {
    final melee = estimate('melee');
    final ranged = estimate('ranged');
    final result = selectDefenseLoadout(
      population('g1', {'g1_x': 8}, total: 8),
      [
        DefenseTargetResults(
          'g1_x',
          'surface',
          [melee, ranged],
          {
            defenseConfigurationKey(melee): false,
            defenseConfigurationKey(ranged): true,
          },
        ),
      ],
    );
    expect(result.choices.map((c) => c.estimate.weapon), ['melee', 'ranged']);
    expect(result.covered, 8);
  });

  test(
    'actual G1 and G2 models are used without inventing missing targets',
    () async {
      for (final (game, id) in [
        ('g1', 'g1_red_soldier_ant'),
        ('g2', 'g2_rust_beetle'),
      ]) {
        final result = await loadDefenseCoverage(
          game: game,
          population: population(game, {id: 2, '${game}_unknown': 1}, total: 4),
          mode: WeaponRecommendationMode.base,
          profiles: const [],
        );
        expect(result.choices, isNotEmpty, reason: game);
        expect(result.covered, 2, reason: game);
        expect(result.unmodeled, {'${game}_unknown'});
        final r = result.choices.first.estimate;
        final owned = WeaponChoice(
          instanceId: 'copy',
          weapon: r.weapon,
          level: r.level,
          tier: r.tier,
          flavor: r.flavor,
          ammo: r.ammo,
          attackMode: r.attackMode,
          attackRoute: r.attackRoute,
          rolls: r.rolls,
        );
        final personal = await loadDefenseCoverage(
          game: game,
          population: population(game, {id: 2}, total: 2),
          mode: WeaponRecommendationMode.equipment,
          profiles: [owned],
        );
        expect(personal.choices.single.estimate.instanceId, 'copy');
      }
      final cancelled = await loadDefenseCoverage(
        game: 'g2',
        population: population('g2', {'g2_northern_scorpion': 2}, total: 2),
        mode: WeaponRecommendationMode.base,
        profiles: const [],
        active: () => false,
      );
      expect(cancelled.choices, isEmpty);
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );

  test(
    'real Ice Sickles event produces bounded coverage from the engine',
    () async {
      final raw =
          jsonDecode(File('assets/data/g2/defenses.json').readAsStringSync())
              as Map;
      final events = (raw['entries'] as List).cast<Map>().map(
        (e) => DefenseDetail.fromJson(e.cast<String, dynamic>()),
      );
      final variant = events
          .expand((e) => e.variants)
          .singleWhere((v) => v.id == 'ice_sickles');
      final source = DefensePopulation.fromSources(
        game: 'g2',
        attackers: variant.attackers,
        groups: variant.groups,
        declared: variant.totalCreatures,
      );
      final result = await loadDefenseCoverage(
        game: 'g2',
        population: source,
        mode: WeaponRecommendationMode.maximum,
        profiles: const [],
      );
      expect(result.choices, isNotEmpty);
      expect(result.choices.length, inInclusiveRange(1, 3));
      expect(result.covered, inInclusiveRange(1, source.known));
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );

  for (final (locale, title, button) in [
    (const Locale('es'), 'Cobertura de armas', 'Calcular cobertura'),
    (const Locale('en'), 'Weapon coverage', 'Calculate coverage'),
    (const Locale('ru'), 'Покрытие оружием', 'Рассчитать покрытие'),
    (const Locale('pt', 'BR'), 'Cobertura de armas', 'Calcular cobertura'),
  ]) {
    testWidgets('compact accessible coverage in ${locale.toLanguageTag()}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(340, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          theme: ThemeData(
            brightness:
                locale.languageCode == 'es' || locale.languageCode == 'ru'
                ? Brightness.dark
                : Brightness.light,
          ),
          supportedLocales: const [
            Locale('en'),
            Locale('es'),
            Locale('ru'),
            Locale('pt', 'BR'),
          ],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              child: DefenseLoadoutSection(
                eventId: 'one',
                displayOptions: fakeOptions,
                game: 'g2',
                declared: 5,
                attackers: const [
                  DefenseAttacker(technicalId: 'a', publicId: 'g2_a', count: 3),
                ],
                groups: const [],
                names: const {'g2_a': 'A'},
                loader:
                    ({
                      required game,
                      required population,
                      required mode,
                      required profiles,
                      active,
                    }) async => DefenseCoverageResult(
                      [
                        DefenseLoadoutChoice(
                          estimate('a'),
                          {'g2_a'},
                          {'surface'},
                          false,
                        ),
                      ],
                      3,
                      {},
                    ),
              ),
            ),
          ),
        ),
      );
      expect(find.text(title), findsOneWidget);
      await tester.ensureVisible(find.text(button));
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      expect(find.textContaining('3/3'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('G1 without structured quantities shows no recommendation', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: DefenseLoadoutSection(
            eventId: 'g1_mixr_defenses',
            game: 'g1',
            attackers: [],
            groups: [],
            declared: null,
          ),
        ),
      ),
    );
    expect(
      find.text('No verified attacker quantities are available for coverage.'),
      findsOneWidget,
    );
    expect(find.text('Calculate coverage'), findsNothing);
  });

  testWidgets('defense detail changes coverage with the selected event', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final raw =
        jsonDecode(File('assets/data/g2/defenses.json').readAsStringSync())
            as Map;
    final defense = (raw['entries'] as List)
        .cast<Map>()
        .map((e) => DefenseDetail.fromJson(e.cast<String, dynamic>()))
        .singleWhere((e) => e.id == 'g2_mixr_defenses');
    await tester.pumpWidget(
      MaterialApp(
        home: DefenseDetailScreen(
          defenseId: defense.id,
          defenseOverride: defense,
          enemiesOverride: const [],
        ),
      ),
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Equipment and rewards'));
    await tester.tap(find.text('Equipment and rewards'));
    await tester.pump();
    expect(find.text('Weapon coverage'), findsOneWidget);
    expect(find.textContaining('72 / 72'), findsOneWidget);
    final picnic = defense.variants.singleWhere((v) => v.id == 'mixr_picnic');
    final selector = find.byType(DropdownButtonFormField<int>);
    await tester.ensureVisible(selector);
    await tester.pump();
    await tester.tap(selector);
    await tester.pumpAndSettle();
    await tester.tap(find.text(picnic.name.resolve('en')).last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Equipment and rewards'));
    await tester.tap(find.text('Equipment and rewards'));
    await tester.pump();
    expect(find.textContaining('38 / 38'), findsOneWidget);
    expect(find.textContaining('72 / 72'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'owned mode passes the saved copies to the existing engine adapter',
    (tester) async {
      final copy = const WeaponChoice(
        instanceId: 'owned-1',
        weapon: 'weapon',
        level: 1,
        tier: 1,
        flavor: 'base',
        ammo: '',
        attackMode: 'normal',
        attackRoute: 'primary',
      );
      await tester.runAsync(
        () => WeaponRecommendationRepository.save('g2', [copy]),
      );
      addTearDown(() => WeaponRecommendationRepository.save('g2', []));
      WeaponRecommendationMode? receivedMode;
      List<WeaponChoice>? receivedProfiles;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: DefenseLoadoutSection(
                eventId: 'test',
                game: 'g2',
                declared: 2,
                displayOptions: fakeOptions,
                attackers: const [
                  DefenseAttacker(technicalId: 'a', publicId: 'g2_a', count: 2),
                ],
                groups: const [],
                loader:
                    ({
                      required game,
                      required population,
                      required mode,
                      required profiles,
                      active,
                    }) async {
                      receivedMode = mode;
                      receivedProfiles = profiles;
                      return const DefenseCoverageResult([], 0, {'g2_a'});
                    },
              ),
            ),
          ),
        ),
      );
      await tester.ensureVisible(find.text('My equipment'));
      await tester.tap(find.text('My equipment'));
      await tester.pump();
      await tester.ensureVisible(find.text('Calculate coverage'));
      await tester.tap(find.text('Calculate coverage'));
      await tester.pumpAndSettle();
      expect(receivedMode, WeaponRecommendationMode.equipment);
      expect(receivedProfiles!.single.instanceId, 'owned-1');
    },
  );

  testWidgets('late event results cannot replace the new selection', (
    tester,
  ) async {
    final first = Completer<DefenseCoverageResult>();
    final second = Completer<DefenseCoverageResult>();
    Future<DefenseCoverageResult> loader({
      required String game,
      required DefensePopulation population,
      required WeaponRecommendationMode mode,
      required List<WeaponChoice> profiles,
      bool Function()? active,
    }) {
      checks.add(active!);
      return checks.length == 1 ? first.future : second.future;
    }

    Widget screen(String id) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: DefenseLoadoutSection(
            eventId: id,
            displayOptions: fakeOptions,
            game: 'g2',
            declared: 2,
            attackers: const [
              DefenseAttacker(technicalId: 'a', publicId: 'g2_a', count: 2),
            ],
            groups: const [],
            loader: loader,
          ),
        ),
      ),
    );
    await tester.pumpWidget(screen('first'));
    await tester.tap(find.text('Calculate coverage'));
    await tester.pump();
    await tester.pump();
    expect(checks, hasLength(1));
    await tester.pumpWidget(screen('second'));
    expect(checks.first(), isFalse);
    await tester.tap(find.text('Calculate coverage'));
    await tester.pump();
    await tester.pump();
    expect(checks, hasLength(2));
    first.complete(const DefenseCoverageResult([], 1, {}));
    second.complete(const DefenseCoverageResult([], 0, {'g2_a'}));
    await tester.pumpAndSettle();
    expect(
      find.text('No valid weapon profiles for this event and selection.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}

final checks = <bool Function()>[];
final fakeOptions = WeaponOptions('g2', {}, [], {}, {}, {});
