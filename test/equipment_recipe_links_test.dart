import 'dart:convert';
import 'dart:io';

import 'package:aphidex/models/equipment.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'recipe relationships use exact ingredient IDs and deduplicate targets',
    () {
      final json =
          jsonDecode(File('assets/data/g2/equipment.json').readAsStringSync())
              as Map;
      final catalog = EquipmentCatalog(
        items: (json['items'] as List)
            .cast<Map>()
            .map((item) => EquipmentItem.fromJson(item.cast<String, dynamic>()))
            .toList(),
        armorSets: const [],
      );
      final users = catalog.recipeUsers('SwordAntRed');
      expect(users.map((item) => item.id), ['SwordAntRedUnique']);
      expect(catalog.recipeUsers('swordantred'), isEmpty);
      expect(catalog.recipeUsers('SwordAnt'), isEmpty);
      expect(catalog.recipeUsers('unknown'), isEmpty);
    },
  );
}
