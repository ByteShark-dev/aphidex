import 'dart:convert';

import 'package:aphidex/data/content_repositories.dart';
import 'package:aphidex/data/g2_taming_repository.dart';
import 'package:aphidex/models/location.dart';
import 'package:aphidex/screens/map_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'surface references and all 40 egg points use the cropped transform',
    () async {
      final map = await MapRepository.load();
      final transform = map.maps[MapLayer.surface]!.coordinateTransform;
      final rawMap =
          jsonDecode(await rootBundle.loadString('assets/data/g2/map.json'))
              as Map;
      final references = (rawMap['markers'] as List).cast<Map>().where(
        (p) => p['map'] == 'surface' && p['world'] != null,
      );
      expect(references, hasLength(4397));
      void check(Map p) {
        final world = p['world'] as Map;
        final normalized = transform.worldToNormalized(
          Offset(
            (world['x'] as num).toDouble(),
            (world['y'] as num).toDouble(),
          ),
        );
        expect(
          normalized.dx,
          closeTo((p['u'] as num).toDouble(), 1e-6),
          reason: '${p['guid'] ?? p['id']} u',
        );
        expect(
          normalized.dy,
          closeTo((p['v'] as num).toDouble(), 1e-6),
          reason: '${p['guid'] ?? p['id']} v',
        );
        expect(MapCoordinateTransform.isRepresentable(normalized), isTrue);
      }

      for (final p in references) {
        check(p);
      }
      final data = await G2TamingRepository.load();
      final records = (data.raw['records'] as List).cast<Map>();
      expect(records, hasLength(6));
      final points = [
        for (final record in records)
          ...((record['acquisition'] as Map)['points'] as List? ?? const [])
              .cast<Map>(),
      ];
      expect(points, hasLength(40));
      expect(points.map((p) => p['guid']).toSet(), hasLength(40));
      for (final point in points) {
        expect(point['map'], 'surface');
        check(point);
      }
      final markers = data.markers.toList();
      expect(markers, hasLength(40));
      for (final record in records) {
        final id = record['creatureId'] as String;
        final expected =
            ((record['acquisition'] as Map)['points'] as List? ?? const [])
                .length;
        final request = MapOpenRequest(
          target: MapTarget(MapTargetType.egg, id),
          filter: MapFilter(type: MapTargetType.egg, targetId: id),
          focus: const MapFocus(preferredLayer: MapLayer.surface),
        );
        expect(
          visibleMapMarkersForRequest(markers, request),
          hasLength(expected),
          reason: id,
        );
      }
      final toe = data.recipe('g2_buggy_toe_biter')!['acquisition'] as Map;
      expect(toe['creatureId'], 'g2_papa_toe_biter');
      expect(toe['quantity'], 4);
      expect(toe['chancePct'], 100);
      expect(toe['points'], isNull);
    },
  );
}
