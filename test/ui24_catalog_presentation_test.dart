import 'package:aphidex/data/equipment_filters.dart';
import 'package:aphidex/data/loot_summary.dart';
import 'package:aphidex/data/owned_armor_repository.dart';
import 'package:aphidex/models/defense_event.dart';
import 'package:aphidex/models/enemy.dart';
import 'package:aphidex/models/equipment.dart';
import 'package:aphidex/services/weapon_recommendations_v2.dart';
import 'package:aphidex/widgets/scheduled_group_timeline.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('equipment filters intersect and preserve unknown values', () {
    final item = EquipmentItem.fromJson({
      'id': 'test',
      'domain': 'weapon',
      'tier': 2,
      'twoHanded': false,
      'attacks': [
        {'physical': 'slashing'},
      ],
      'acquisition': {'status': 'unresolved_acquisition', 'methods': []},
    });
    expect(
      const EquipmentFilters(
        tier: '2',
        damage: 'slashing',
        hands: 'one',
        compatible: 'shield',
        acquisition: 'unresolved',
      ).matches(item, {'test'}),
      isTrue,
    );
    expect(
      const EquipmentFilters(compatible: 'shield').matches(item, {}),
      isFalse,
    );
    expect(const EquipmentFilters(tier: '3').matches(item, {'test'}), isFalse);
  });

  test('loot summary keeps original rolls and distinct quantities', () {
    const name = LocalizedText(en: 'Part', es: 'Pieza');
    const rolls = [
      AdvancedLootEntry(item: name, countLabel: '1–2', chancePct: 25),
      AdvancedLootEntry(item: name, countLabel: '1–2', chancePct: 40),
    ];
    final rows = summarizeLoot([
      const LootEntry(section: 'loot', item: name, minCount: 1, maxCount: 1),
    ], rolls);
    expect(rows, hasLength(1));
    expect(rows.single.quantities, {'1', '1–2'});
    expect(rolls.map((r) => r.chancePct), [25, 40]);
  });

  test('personal copies retain independent equipped state on round trip', () {
    const copy = OwnedArmorCopy(id: 'one', itemId: 'armor');
    expect(
      OwnedArmorCopy.fromJson(copy.withEquipped(true).toJson()).equipped,
      isTrue,
    );
    expect(copy.equipped, isFalse);
    const weapon = WeaponChoice(
      instanceId: 'one',
      weapon: 'w',
      level: 5,
      tier: 2,
      flavor: 'base',
      ammo: '',
      attackMode: '',
      attackRoute: '',
    );
    expect(
      WeaponChoice.fromJson(weapon.withEquipped(true).toJson()).equipped,
      isTrue,
    );
    expect(weapon.equipped, isFalse);
  });

  testWidgets('schedule handles empty data and navigates by source group', (
    tester,
  ) async {
    var selected = 0;
    final groups = [
      const ScheduledGroup(sourceIndex: 3, displayOrdinal: 1, creatures: []),
      const ScheduledGroup(
        sourceIndex: 8,
        displayOrdinal: 2,
        timeSeconds: 20,
        creatures: [],
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => ScheduledGroupTimeline(
              storageScope: 'test',
              groups: groups,
              selected: selected,
              language: 'pt-BR',
              onSelected: (index) => setState(() => selected = index),
              childrenFor: (group) => [Text('source ${group.sourceIndex}')],
            ),
          ),
        ),
      ),
    );
    expect(find.text('Grupo 1'), findsWidgets);
    await tester.tap(find.byType(DropdownButton<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Grupo 2').last);
    await tester.pumpAndSettle();
    expect(selected, 1);
    expect(find.text('source 8'), findsOneWidget);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ScheduledGroupTimeline(
            storageScope: 'test',
            groups: [],
            selected: 0,
            language: 'en',
            onSelected: _ignore,
            childrenFor: _empty,
          ),
        ),
      ),
    );
    expect(find.byType(DropdownButton<int>), findsNothing);
  });
}

void _ignore(int _) {}
List<Widget> _empty(ScheduledGroup _) => [];
