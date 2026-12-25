import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('King Dozer keeps separate eye and tongue identities', () {
    final shared = (jsonDecode(File('assets/data/enemies_g2.json').readAsStringSync())
            as List)
        .cast<Map<String, dynamic>>()
        .singleWhere((entry) => entry['id'] == 'g2_king_dozer');
    final technical = ((jsonDecode(
      File('assets/data/g2/creatures.json').readAsStringSync(),
    ) as Map<String, dynamic>)['creatures'] as List)
        .cast<Map<String, dynamic>>()
        .singleWhere((entry) => entry['publicId'] == 'g2_king_dozer');
    final sharedParts = (shared['weakPoints'] as List)
        .cast<Map<String, dynamic>>()
        .map((point) => point['part'])
        .toList();
    expect(sharedParts, ['eyes', 'tongue']);
    final points = (technical['weakPoints'] as List).cast<Map<String, dynamic>>();
    expect(points.map((point) => point['part']), ['eyes', 'tongue']);
    expect(points[0]['sourceComponents'], ['WeakpointLeftEye', 'WeakpointRightEye']);
    expect(points[0]['damageMultiplier'], 1.5);
    expect(points[1]['sourceComponents'], ['WeakpointTongue']);
    expect(points[1]['damageMultiplier'], 1.0);
  });
}
