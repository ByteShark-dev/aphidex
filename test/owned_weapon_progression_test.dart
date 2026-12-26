import 'dart:io';

import 'package:aphidex/services/weapon_recommendations_v2.dart';
import 'package:aphidex/widgets/weapon_recommendations_section_v2.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  late Directory directory;
  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('aphidex_progression_');
    Hive.init(directory.path);
    await Hive.openBox('aphidex');
  });
  tearDownAll(() async {
    await Hive.box('aphidex').close();
    await directory.delete(recursive: true);
  });

  test('stored copies survive progression checks and duplication', () async {
    final options = await WeaponRecommendationRepository.options('g1');
    final weapon = options.weapons['InfusedAxe']!;
    final route = weapon.routes('surface').first;
    final copy = WeaponChoice(
      instanceId: 'persisted',
      weapon: weapon.id,
      level: 0,
      tier: 4,
      flavor: 'base',
      ammo: route['ammo'] as String,
      attackMode: route['attack_mode'] as String,
      attackRoute: route['attack_route'] as String,
      rolls: options.rolls.take(2).toList(),
      equipped: true,
    );
    final duplicate = WeaponChoice.fromJson({
      ...copy.toJson(),
      'id': 'duplicate',
    });
    await WeaponRecommendationRepository.save('g1', [copy, duplicate]);
    final stored = WeaponRecommendationRepository.profiles('g1');
    expect(options.canEdit(stored.first, 0), isFalse);
    expect(options.canEdit(stored.first, 4), isTrue);
    expect(
      WeaponRecommendationRepository.profiles('g1').map((c) => c.toJson()),
      [copy.toJson(), duplicate.toJson()],
    );
  });

  testWidgets('NG+4 copy cannot be overwritten from NG+0', (tester) async {
    await tester.runAsync(() => WeaponRecommendationRepository.save('g1', []));
    final options = await tester.runAsync(
      () => WeaponRecommendationRepository.options('g1'),
    );
    final w = options!.weapons['InfusedAxe']!;
    final route = w.routes('surface').first;
    final copy = WeaponChoice(
      instanceId: 'qa-copy',
      weapon: w.id,
      level: 0,
      tier: 4,
      flavor: 'base',
      ammo: route['ammo'] as String,
      attackMode: route['attack_mode'] as String,
      attackRoute: route['attack_route'] as String,
      rolls: options.rolls.take(2).toList(),
      equipped: true,
    );
    expect(options.canEdit(copy, 4), isTrue);
    expect(options.canEdit(copy, 0), isFalse);
    await tester.runAsync(
      () => WeaponRecommendationRepository.save('g1', [copy]),
    );
    await tester.pumpWidget(
      const MaterialApp(home: OwnedWeaponLibraryScreen(initialGame: 'g1')),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ExpansionTile).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ListTile).last);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(
      WeaponRecommendationRepository.profiles('g1').single.toJson(),
      copy.toJson(),
    );
    expect(WeaponRecommendationRepository.profiles('g2'), isEmpty);
    await tester.tap(find.text('NG+ 0'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('NG+ 4').last);
    await tester.pumpAndSettle();
    if (find.text('+0 · T4 · Base').evaluate().isEmpty) {
      await tester.tap(find.byType(ExpansionTile).first);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('+0 · T4 · Base'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Save'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(
      WeaponRecommendationRepository.profiles('g1').single.toJson(),
      copy.toJson(),
    );
  });
}
