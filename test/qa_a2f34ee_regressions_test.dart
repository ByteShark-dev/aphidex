import 'dart:convert';
import 'dart:io';

import 'package:aphidex/controllers/combat_recommendation_preferences_controller.dart';
import 'package:aphidex/controllers/game_selection_controller.dart';
import 'package:aphidex/data/content_repositories.dart';
import 'package:aphidex/data/enemy_variants.dart';
import 'package:aphidex/data/weapon_presentation.dart';
import 'package:aphidex/i18n/app_localizations.dart';
import 'package:aphidex/models/enemy.dart';
import 'package:aphidex/models/enemy_index_entry.dart';
import 'package:aphidex/models/game_pick.dart';
import 'package:aphidex/models/location.dart';
import 'package:aphidex/screens/map_game_scope_screen.dart';
import 'package:aphidex/screens/enemy_list_screen.dart';
import 'package:aphidex/screens/map_screen.dart';
import 'package:aphidex/services/weapon_recommendations_v2.dart';
import 'package:aphidex/widgets/overflow_marquee_text.dart';
import 'package:aphidex/widgets/weapon_recommendations_section_v2.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late MapCatalog catalog;
  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('aphidex-qa-regressions');
    Hive.init(temp.path);
    await Hive.openBox('aphidex');
    await WeaponRecommendationRepository.options('g1');
    await WeaponRecommendationRepository.options('g2');
    catalog = await MapRepository.load();
  });
  tearDownAll(() async {
    await Hive.close();
    await temp.delete(recursive: true);
  });

  Future<void> pumpFrames(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Widget app(Widget home, String language, {bool dark = false}) => MaterialApp(
    locale: language == 'pt' ? const Locale('pt', 'BR') : Locale(language),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    theme: dark ? ThemeData.dark() : ThemeData.light(),
    home: home,
  );

  test('exact ammunition and configuration labels retain source IDs', () {
    for (final game in ['g1', 'g2']) {
      for (final language in ['en', 'es', 'ru', 'pt']) {
        for (final id in ['ArrowSpicy', 'ArrowSour']) {
          final label = WeaponPresentation.item(game, id, language);
          expect(label, isNot(contains(id)));
          expect(label, isNot(WeaponPresentation.unknown(language)));
        }
        expect(
          WeaponPresentation.upgrade('WeaponUpgrade.SpicyChop', language),
          isNot(contains('WeaponUpgrade')),
        );
        expect(
          WeaponPresentation.upgrade('WeaponUpgrade.Default', language),
          isNot(contains('Default')),
        );
        expect(WeaponPresentation.mode('charged', language), isNot('charged'));
        expect(WeaponPresentation.route('primary', language), isNot('primary'));
        expect(
          WeaponPresentation.roll('Tier1Unverified', language, ordinal: 4),
          contains('#4'),
        );
        expect(
          WeaponPresentation.item(game, 'MissingAmmo', language),
          WeaponPresentation.unknown(language),
        );
      }
    }
    expect(
      WeaponPresentation.item('g1', 'ArrowSplinterPoison', 'pt'),
      'Flecha Supervenenosa',
    );
  });

  for (final (language, width, surface, abyss, name) in [
    ('ru', 360.0, 'Поверхность', 'Бездна', 'Рыжий муравей-солдат'),
    (
      'pt',
      390.0,
      'Superfície',
      'Abismo',
      'Formiga-soldado-vermelha de nome comprido',
    ),
    (
      'es',
      768.0,
      'Superficie',
      'Abismo',
      'Hormiga soldado roja de nombre largo',
    ),
    ('en', 1280.0, 'Surface', 'Abyss', 'Red soldier ant with a long name'),
  ]) {
    testWidgets('map counts and stable names at $width in $language', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final marker = catalog.markers.firstWhere(
        (m) =>
            m.targetType == MapTargetType.creature &&
            m.layer == MapLayer.surface,
      );
      final request = MapOpenRequest(
        target: MapTarget(marker.targetType, marker.targetId),
        filter: MapFilter(type: marker.targetType, targetId: marker.targetId),
        focus: const MapFocus(preferredLayer: MapLayer.surface),
      );
      final visible = visibleMapMarkersForRequest(catalog.markers, request);
      final surfaceCount = visible
          .where((m) => m.layer == MapLayer.surface)
          .length;
      final abyssCount = visible.where((m) => m.layer == MapLayer.abyss).length;
      expect(surfaceCount, greaterThan(0));
      await tester.pumpWidget(
        app(
          Scaffold(
            body: Column(
              children: [
                OverflowMarqueeText(name),
                Expanded(
                  child: MapScreen(
                    request: request,
                    active: false,
                    catalogOverride: catalog,
                  ),
                ),
              ],
            ),
          ),
          language,
        ),
      );
      await pumpFrames(tester);
      expect(find.text('$surface ($surfaceCount)'), findsOneWidget);
      expect(find.text('$abyss ($abyssCount)'), findsOneWidget);
      final text = tester.widget<Text>(find.text(name));
      expect(text.maxLines, 2);
      expect(text.softWrap, isTrue);
      expect(text.semanticsLabel, name);
      expect(find.byType(SingleChildScrollView), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (language, width, name) in [
    ('ru', 360.0, 'Рыжий муравей-солдат'),
    ('pt', 390.0, 'Formiga-soldado-vermelha de nome comprido'),
  ]) {
    testWidgets('creature tile keeps the full name at $width', (tester) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final entry = EnemyIndexEntry(
        id: 'g1_red_soldier_ant',
        speciesKey: 'red_soldier_ant',
        name: name,
        order: 1,
        game: 'g1',
        tier: 1,
        danger: 'low',
        isBoss: false,
        weaknesses: [],
        resistances: [],
        defaultGold: false,
        cardNormal: '',
        cardGold: '',
      );
      await tester.pumpWidget(
        app(
          Scaffold(
            body: EnemyTile(
              entry: ResolvedEnemyEntry(
                entry: EnemyIndexListEntry(
                  speciesKey: 'red_soldier_ant',
                  variants: [entry],
                ),
                activeEnemy: entry,
              ),
              favIds: const {},
              cardProgressByKey: const {},
              selected: false,
              onTap: () {},
              onToggleFavorite: () {},
              onToggleCardProgress: () {},
            ),
          ),
          language,
        ),
      );
      await pumpFrames(tester);
      final label = tester.widget<Text>(find.text(name));
      expect(label.maxLines, 2);
      expect(label.semanticsLabel, name);
      expect(tester.takeException(), isNull);
    });
  }

  for (final dark in [false, true]) {
    testWidgets('map world selector respects tablet inset, dark=$dark', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(2000, 1200);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 32);
      tester.view.viewPadding = const FakeViewPadding(top: 32);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      GameSelectionController.instance.syncFromApp(GamePick.all);
      await tester.pumpWidget(
        app(
          const Scaffold(body: MapGameScopeScreen(active: false)),
          'pt',
          dark: dark,
        ),
      );
      await pumpFrames(tester);
      final selector = find.byType(SegmentedButton<GamePick>);
      expect(tester.getTopLeft(selector).dy, greaterThanOrEqualTo(32));
      await tester.tap(find.text('Grounded 2').first);
      await pumpFrames(tester);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('equipment uses persisted limit and explains empty inventory', (
    tester,
  ) async {
    final preferences = CombatRecommendationPreferencesController.instance
      ..load();
    preferences.weaponRecommendationCount.value = 3;
    final json =
        jsonDecode(
              File(
                'assets/data/creatures/en/details/g1_red_soldier_ant.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    json['id'] = 'g1_no_model_qa_fixture';
    final enemy = Enemy.fromJson(json);
    await tester.pumpWidget(
      app(
        Scaffold(
          body: SingleChildScrollView(
            child: WeaponRecommendationsSection(enemy: enemy),
          ),
        ),
        'en',
      ),
    );
    await pumpFrames(tester);
    await tester.tap(find.text('Weapon recommendations'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.text('My equipment'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(
      find.text(
        'No saved weapons yet. Add a weapon to see your equipment results.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Showing up to 3 weapons'), findsOneWidget);
    await tester.ensureVisible(find.text('Add owned weapon'));
    await tester.tap(find.text('Add owned weapon'));
    await pumpFrames(tester);
    expect(find.text('Owned configuration'), findsOneWidget);
    expect(find.textContaining('WeaponUpgrade.'), findsNothing);
    expect(find.textContaining('AntClub'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    preferences.weaponRecommendationCount.value = 5;
  });
}
