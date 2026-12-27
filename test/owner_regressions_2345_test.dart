import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aphidex/data/content_repositories.dart';
import 'package:aphidex/data/enemy_repository.dart';
import 'package:aphidex/data/g1_encounter_repository.dart';
import 'package:aphidex/i18n/app_localizations.dart';
import 'package:aphidex/models/location.dart';
import 'package:aphidex/screens/enemy_detail_screen.dart';
import 'package:aphidex/screens/map_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

const irgo = 'g2_ogre_diving_bell_spider';
const photo = 'assets/g2/creatures/photos/owner_irgo_diving_bell_20261226.jpg';

class _RouteRecorder extends NavigatorObserver {
  Route<dynamic>? pushed;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushed = route;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;

  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('aphidex-owner-2345');
    Hive.init(temp.path);
    await Hive.openBox('aphidex');
  });
  tearDownAll(() async {
    await Hive.close();
    await temp.delete(recursive: true);
  });

  test(
    'v4 replaces only matched centers and retains every reference',
    () async {
      final overlay =
          jsonDecode(
                await rootBundle.loadString(
                  'assets/data/g1_encounter_waypoint_overlay_v4.json',
                ),
              )
              as Map;
      final data = await G1EncounterRepository.load();
      final records = (overlay['records'] as List).cast<Map>();
      final rows = [
        for (final r in records) ...(r['rows'] as List).cast<Map>(),
      ];
      expect(records, hasLength(96));
      expect(records.map((r) => r['target']).toSet(), hasLength(20));
      expect(rows, hasLength(106));
      expect(rows.map((r) => r['sourceRowId']).toSet(), hasLength(106));
      expect(
        records
            .where((r) => r['kind'] == 'event_context')
            .expand((r) => r['rows'] as List),
        hasLength(39),
      );
      expect(
        (overlay['replacedCenters'] as List).every(
          (id) => !data.records.containsKey(id),
        ),
        isTrue,
      );
      final ants = data.markers.where((r) => r.targetId == 'g1_red_worker_ant');
      expect(ants.where((r) => r.id.startsWith('wp_')), hasLength(20));
      expect(ants.where((r) => !r.id.startsWith('wp_')), hasLength(11));
      expect(
        ants
            .expand((r) => data.records[r.id]!['rows'] as List)
            .where((r) => (r as Map).containsKey('sourceRowId')),
        hasLength(21),
      );
      expect(data.eventMarkers.every((r) => r.type == 'event_context'), isTrue);
      expect(data.markers.every((r) => r.type != 'event_context'), isTrue);
      final points = data.records.values
          .map((r) => (r['target'], r['kind'], r['u'], r['v']))
          .toList();
      expect(points.toSet(), hasLength(points.length));
      final base =
          jsonDecode(
                await rootBundle.loadString(
                  'assets/data/g1_encounter_centers_v1.json',
                ),
              )
              as List;
      final allRows = data.records.values.fold<int>(
        0,
        (count, r) => count + (r['rows'] as List).length,
      );
      expect(
        allRows,
        base.fold<int>(0, (count, r) => count + (r['rows'] as List).length) + 1,
      );
    },
  );

  test(
    'NG+ bounds remain per spawn and upper bounds are not exclusive',
    () async {
      final data = await G1EncounterRepository.load();
      final rows = data.records.values
          .expand((r) => (r['rows'] as List).cast<Map>())
          .where((r) => r['ng'] != null)
          .toList();
      final bounds = rows.map((r) => r['ng'] as Map).toList();
      expect(bounds, hasLength(32));
      expect(bounds.where((n) => n['minNgPlus'] != null), hasLength(29));
      expect(
        bounds.where((n) => n['minNgPlus'] == null && n['maxNgPlus'] != null),
        hasLength(3),
      );
      final maxOnly = [...data.markers, ...data.eventMarkers].where(
        (m) => (data.records[m.id]!['rows'] as List).every(
          (r) =>
              (r as Map)['ng'] is Map && (r['ng'] as Map)['minNgPlus'] == null,
        ),
      );
      expect(maxOnly, isNotEmpty);
      expect(
        maxOnly.every((m) => !m.ngPlusExclusive && m.ngPlusMin == null),
        isTrue,
      );
      expect(
        maxOnly
            .where(
              (m) => (data.records[m.id]!['rows'] as List).every(
                (r) => (r['ng'] as Map)['maxNgPlus'] == 0,
              ),
            )
            .every((m) => !m.hasNgCondition),
        isTrue,
      );
    },
  );

  test('I.R.G.O. exact surface marker and owner photo', () async {
    final catalog = await MapRepository.load();
    final request = MapOpenRequest(
      target: const MapTarget(MapTargetType.creature, irgo),
      filter: const MapFilter(
        type: MapTargetType.creature,
        targetId: irgo,
        markerId: 'spawn_irgo_diving_bell_static',
      ),
      focus: const MapFocus(preferredLayer: MapLayer.surface),
    );
    final markers = visibleMapMarkersForRequest(catalog.markers, request);
    expect(markers, hasLength(1));
    final marker = markers.single;
    expect(marker.layer, MapLayer.surface);
    expect(marker.u, closeTo(.8716858437225636, 1e-10));
    expect(marker.v, closeTo(.31774725752930266, 1e-10));
    expect(marker.worldPosition!.dx, closeTo(-28800.74, .001));
    final bytes = await rootBundle.load(photo);
    expect(bytes.lengthInBytes, 271882);
    final codec = await ui.instantiateImageCodec(bytes.buffer.asUint8List());
    final frame = await codec.getNextFrame();
    expect((frame.image.width, frame.image.height), (1920, 1080));
    frame.image.dispose();
    codec.dispose();
  });

  for (final locale in [
    const Locale('en'),
    const Locale('es'),
    const Locale('ru'),
    const Locale('pt', 'BR'),
  ]) {
    test('I.R.G.O. localized detail and map link in $locale', () async {
      final enemy = await EnemyRepository.loadDetail(
        'g2',
        irgo,
        locale.languageCode,
      );
      expect(enemy.photo, photo);
      expect(enemy.locations.single.id, 'spawn_irgo_diving_bell_static');
      expect(enemy.locations.single.layer, MapLayer.surface);
      expect(canOpenCreatureMap(enemy), isTrue);
      expect(enemy.description!.resolve(locale.languageCode), isNotEmpty);
      expect(
        enemy.appearanceCondition!.resolve(locale.languageCode),
        isNotEmpty,
      );
      expect(
        enemy.description!.resolve(locale.languageCode),
        isNot(contains('flavor')),
      );
    });
  }

  testWidgets('I.R.G.O. owner capture and attribution render in the detail', (
    tester,
  ) async {
    final enemy = await tester.runAsync(
      () => EnemyRepository.loadDetail('g2', irgo, 'es'),
    );
    final routes = _RouteRecorder();
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [routes],
        locale: const Locale('es'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: EnemyDetailScreen(enemy: enemy!),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Captura del propietario'), findsWidgets);
    final photos = find.byWidgetPredicate((widget) {
      if (widget is! Image) return false;
      final provider = widget.image;
      return provider is ResizeImage &&
          provider.imageProvider is AssetImage &&
          (provider.imageProvider as AssetImage).assetName == photo;
    });
    expect(photos, findsWidgets);
    final location = find.text('Ubicación').first;
    await tester.ensureVisible(location);
    await tester.tap(location);
    await tester.pump();
    final openMap = find.text('Abrir mapa');
    await tester.ensureVisible(openMap);
    await tester.tap(openMap);
    final route = routes.pushed! as MaterialPageRoute<dynamic>;
    final map = route.builder(tester.element(openMap)) as MapScreen;
    expect(map.request!.filter.markerId, 'spawn_irgo_diving_bell_static');
    expect(map.request!.focus.preferredLayer, MapLayer.surface);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
