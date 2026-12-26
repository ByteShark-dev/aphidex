import 'dart:convert';

import 'package:aphidex/data/content_repositories.dart';
import 'package:aphidex/models/location.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('G1 source sites keep approximate coordinates and NG+ variants', () async {
    final data = jsonDecode(
      await rootBundle.loadString('assets/data/g1_unique_item_sources_v2.json'),
    ) as Map<String, dynamic>;
    expect(data['coordinateConfidence'], 'level_relative_approximate');
    expect(data['runtimeAvailability'], 'unknown');
    expect((data['notice'] as String).toLowerCase(), contains('approximate'));
    final sites = (data['sites'] as List).cast<Map<String, dynamic>>();
    expect(sites, hasLength(35));
    final sources = sites.expand((site) => (site['sources'] as List).cast<Map>());
    expect(sources, hasLength(47));
    expect(
      sources
          .map((source) => '${source['itemId']}:${source['locationEvidenceId']}')
          .toSet(),
      hasLength(47),
    );
    for (final site in sites) {
      expect((site['u'] as num).toDouble(), inInclusiveRange(0, 1));
      expect((site['v'] as num).toDouble(), inInclusiveRange(0, 1));
      expect(site['coordinateConfidence'], 'level_relative_approximate');
      expect(site['runtimeAvailability'], 'unknown');
    }
    final ngPairs = sites.where((site) {
      final entries = (site['sources'] as List).cast<Map>();
      return entries.any((row) => row['ngPlusOnly'] == true) &&
          entries.any((row) => row['ngPlusOnly'] == false);
    });
    expect(ngPairs, hasLength(12));
  });

  test('native G1 catalog retains icons and unresolved variants explicitly', () async {
    final data = jsonDecode(
      await rootBundle.loadString('assets/data/g1_catalog_candidates_v2.json'),
    ) as Map<String, dynamic>;
    final items = (data['items'] as List).cast<Map<String, dynamic>>();
    expect(items, hasLength(260));
    expect(items.map((row) => row['nativeId']).toSet(), hasLength(260));
    expect(items.where((row) => row['icon'] != null), hasLength(260));
    expect(
      items.where((row) => row['iconBadge'] == '+').map((row) => row['id']).toSet(),
      {'DivingLantern+', 'Flippers+', 'Torch+'},
    );
    expect(
      items.expand((row) => row['recipeCandidates'] as List),
      hasLength(179),
    );
    expect(items.every((row) => row['runtimeAvailability'] == 'unknown'), isTrue);
  });

  test('G2 fixed sources preserve old markers and expose nine new sources', () async {
    MapRepository.clearCache();
    EquipmentRepository.clearCache();
    final map = await MapRepository.load();
    final equipment = await EquipmentRepository.load();
    expect(map.markers, hasLength(4565));
    final sources = map.markers
        .where((marker) => marker.targetType == MapTargetType.equipment)
        .toList();
    expect(sources, hasLength(22));
    expect(
      sources.where((marker) => marker.type == 'native_static_loot_source'),
      hasLength(9),
    );
    expect(
      sources.where((marker) => marker.type == 'native_static_pickup'),
      hasLength(13),
    );
    final itemsById = {for (final item in equipment.items) item.id: item};
    for (final marker in sources) {
      final item = itemsById[marker.targetId]!;
      expect(item.locations, hasLength(1));
      expect(item.locations.single.id, marker.id);
      expect(item.locations.single.u, closeTo(marker.u, 1e-9));
      expect(item.locations.single.v, closeTo(marker.v, 1e-9));
    }
  });

  test('G1 schematic map loads 35 approximate sites and five visual controls',
      () async {
    MapRepository.clearCache();
    final map = await MapRepository.loadG1();
    expect(map.maps.keys, contains(MapLayer.surface));
    expect(map.markers, hasLength(40));
    expect(
      map.markers.where((marker) => marker.type == 'approximate_native_source'),
      hasLength(35),
    );
    expect(
      map.markers.where((marker) => marker.type == 'static_visual_reference'),
      hasLength(5),
    );
    expect(
      map.markers.map((marker) => marker.id).toSet(),
      hasLength(40),
    );
    expect(
      map.markers.every(
        (marker) => marker.u >= 0 && marker.u <= 1 &&
            marker.v >= 0 && marker.v <= 1,
      ),
      isTrue,
    );
  });

  test('G2 new candidate IDs have official names and verified icon paths', () async {
    final data = jsonDecode(
      await rootBundle.loadString('assets/data/g2/catalog_candidates_v2.json'),
    ) as Map<String, dynamic>;
    final items = (data['items'] as List).cast<Map<String, dynamic>>();
    expect(items, hasLength(36));
    expect(items.map((row) => row['nativeId']).toSet(), hasLength(36));
    expect(items.every((row) => row['runtimeAvailability'] == 'unknown'), isTrue);
    expect(items.every((row) => row['icon'] != null), isTrue);
  });

  test('unique item coverage separates fixed and conditional sources', () async {
    final data = jsonDecode(
      await rootBundle.loadString('assets/data/unique_item_source_coverage_v2.json'),
    ) as Map<String, dynamic>;
    final g1 = (data['g1'] as List).cast<Map<String, dynamic>>();
    final g2 = (data['g2'] as List).cast<Map<String, dynamic>>();
    expect(g1, hasLength(81));
    expect(g2, hasLength(68));
    expect(g1.where((row) => row['status'] == 'native_map_source'), hasLength(40));
    expect(
      g2.fold<int>(
        0,
        (sum, row) => sum + (row['resourceOrConditionalSourceCount'] as int),
      ),
      494,
    );
    expect(
      g2.fold<int>(0, (sum, row) => sum + (row['fixedSourceCount'] as int)),
      22,
    );
    expect(
      [...g1, ...g2].every((row) => row['runtimeAvailability'] == 'unknown'),
      isTrue,
    );
    final exceptions = (data['exceptions'] as List).cast<Map>();
    expect(exceptions, hasLength(4));
    expect(
      exceptions.any(
        (row) => row['itemId'] == 'UniqueSpatula' &&
            row['status'] == 'shop_purchase_no_fixed_pickup',
      ),
      isTrue,
    );
    expect(
      exceptions.any(
        (row) => row['itemId'] == 'BombSourUnique' &&
            row['status'] == 'no_confirmed_acquisition',
      ),
      isTrue,
    );
  });
}
