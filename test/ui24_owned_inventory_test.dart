import 'dart:io';

import 'package:aphidex/data/owned_armor_repository.dart';
import 'package:aphidex/services/weapon_recommendations_v2.dart';
import 'package:aphidex/widgets/weapon_recommendations_section_v2.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  late Directory directory;
  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp(
      'aphidex_inventory_test_',
    );
    Hive.init(directory.path);
    await Hive.openBox('aphidex');
    const weapon = WeaponChoice(
      instanceId: 'one',
      weapon: 'AntClub',
      level: 0,
      tier: 2,
      flavor: 'base',
      ammo: '',
      attackMode: '',
      attackRoute: '',
    );
    const second = WeaponChoice(
      instanceId: 'two',
      weapon: 'AntClub',
      level: 1,
      tier: 2,
      flavor: 'base',
      ammo: '',
      attackMode: '',
      attackRoute: '',
    );
    await WeaponRecommendationRepository.save('g2', [weapon, second]);
    await OwnedArmorRepository.save('g1', [
      const OwnedArmorCopy(id: 'a', itemId: 'ArmorExample'),
    ]);
    await OwnedArmorRepository.save('g2', [
      const OwnedArmorCopy(id: 'b', itemId: 'ArmorExample'),
      const OwnedArmorCopy(id: 'c', itemId: 'ArmorExample'),
    ]);
  });
  tearDownAll(() async {
    await Hive.box('aphidex').close();
    await directory.delete(recursive: true);
  });

  test('armor copies remain separate across games', () async {
    final copies = OwnedArmorRepository.load('g2');
    copies[0] = copies[0].withEquipped(true);
    await OwnedArmorRepository.save('g2', copies);
    expect(OwnedArmorRepository.load('g2').first.equipped, isTrue);
    expect(OwnedArmorRepository.load('g2').last.equipped, isFalse);
    expect(OwnedArmorRepository.load('g1').first.equipped, isFalse);
  });

  testWidgets('owned weapons retain separate copies and equipped state', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await WeaponRecommendationRepository.options('g2');
    });
    await tester.pumpWidget(
      const MaterialApp(home: OwnedWeaponLibraryScreen()),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(find.text('× 2'), findsOneWidget);
    await tester.tap(find.text('× 2'));
    await tester.pumpAndSettle();
    expect(find.byType(Checkbox), findsNWidgets(2));
    expect(
      tester
          .widgetList<Checkbox>(find.byType(Checkbox))
          .every((box) => box.value == false),
      isTrue,
    );
  });
}
