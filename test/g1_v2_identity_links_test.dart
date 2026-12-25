import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('G1 V2 identity links preserve every editorial entry', () {
    final app = (jsonDecode(File('assets/data/enemies_g1.json').readAsStringSync())
            as List)
        .cast<Map<String, dynamic>>();
    final document = (jsonDecode(
      File('assets/data/g1_v2_identity_links.json').readAsStringSync(),
    ) as Map<String, dynamic>);
    final links = (document['links'] as List).cast<Map<String, dynamic>>();
    expect(links.map((entry) => entry['appId']).toSet(),
        app.map((entry) => entry['id']).toSet());
    expect(links.length, 80);
    final nativeIds = links.map((entry) => entry['nativeId']).whereType<String>();
    expect(nativeIds.length, 74);
    expect(nativeIds.toSet().length, 74);
    expect(links.where((entry) => entry['status'] == 'editorial_no_native_card').length, 6);
    expect(
      links.where((entry) => entry['status'] == 'verified_card_identity_no_combat_profile').length,
      5,
    );
    final ladybug = links.singleWhere((entry) => entry['appId'] == 'g1_ladybug');
    final ladybird = links.singleWhere((entry) => entry['appId'] == 'g1_ladybird');
    expect(ladybug['nativeId'], 'Ladybug');
    expect(ladybird['nativeId'], 'LadybugUpperyard');
  });
}
