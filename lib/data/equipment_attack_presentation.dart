import '../models/equipment.dart';

/// Item-table references are not attacks. An ammunition label is used only
/// when the same item contains the exact native reference and attack row.
class EquipmentAttackPresentation {
  const EquipmentAttackPresentation._();

  static List<EquipmentAttack> profiles(List<EquipmentAttack> attacks) {
    final seen = <String>{};
    return attacks
        .where((attack) {
          final table = attack.sourceTable ?? '';
          if (table.endsWith('/Table_AllItems')) return false;
          final hasData =
              [
                attack.damage,
                attack.chargedDamage,
                attack.perfectChargedDamage,
                attack.stun,
                attack.poiseDamage,
                attack.pushback,
                attack.stamina,
                attack.chargedStamina,
                attack.range,
                attack.chargedRange,
                attack.chargeTime,
                attack.perfectChargedWindow,
              ].any((value) => value != null) ||
              (attack.physical?.isNotEmpty ?? false) ||
              (attack.element?.isNotEmpty ?? false) ||
              attack.statusEffects.isNotEmpty;
          if (!hasData) return false;
          final row = attack.sourceRow;
          return row == null || seen.add('$table/$row');
        })
        .toList(growable: false);
  }

  static String? ammunition(
    EquipmentAttack attack,
    List<EquipmentAttack> rows,
  ) {
    final row = attack.sourceRow;
    if (row == null || !row.startsWith('Bow')) return null;
    for (final reference in rows) {
      final id = reference.sourceRow;
      if ((reference.sourceTable ?? '').endsWith('/Table_AllItems') &&
          id != null &&
          row == 'Bow$id' &&
          id.startsWith('Arrow')) {
        return id;
      }
    }
    return null;
  }
}
