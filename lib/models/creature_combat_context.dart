import '../data/effect_catalog.dart';
import 'enemy.dart';

/// The same resolved display modifiers are used by the detail and calculations.
/// Encounter lists replace the corresponding base list when populated.
/// Infusion entries override matching types and add new types.
class CreatureCombatContext {
  CreatureCombatContext(this.enemy, {this.encounter, this.infusion});

  final Enemy enemy;
  final EncounterVariant? encounter;
  final CreatureInfusion? infusion;

  String get identity =>
      [enemy.game, enemy.id, encounter?.id ?? '', infusion?.id ?? ''].join(':');
  bool get isVariant => encounter != null || infusion != null;
  HealthInfo? get health => encounter?.health ?? enemy.health;
  List<EnemyAttack> get attacks => encounter?.attacks.isNotEmpty == true
      ? encounter!.attacks
      : enemy.attacks;

  List<BonusInfo> get elementalWeaknesses => _merge(
    encounter?.elementalWeaknesses,
    enemy.elementalWeaknesses,
    infusion?.elementalWeaknesses,
  );
  List<BonusInfo> get damageWeaknesses => _merge(
    encounter?.damageWeaknesses,
    enemy.damageWeaknesses,
    infusion?.damageWeaknesses,
  );
  List<BonusInfo> get resistances => _merge(
    encounter?.resistances,
    enemy.resistancesV2,
    infusion?.resistances,
  );

  bool isImmune(String type) {
    final canonical = canonicalEffectId(type);
    return enemy.immunities.any(
          (value) => canonicalEffectId(value) == canonical,
        ) ||
        resistances.any(
          (value) =>
              canonicalEffectId(value.type) == canonical &&
              value.bonusPct >= 100,
        );
  }

  static List<BonusInfo> _merge(
    List<BonusInfo>? encounter,
    List<BonusInfo> base,
    List<BonusInfo>? infusion,
  ) {
    final result = [...?encounter?.isNotEmpty == true ? encounter : base];
    for (final bonus in infusion ?? const <BonusInfo>[]) {
      final index = result.indexWhere((item) => item.type == bonus.type);
      if (index < 0) {
        result.add(bonus);
      } else {
        result[index] = bonus;
      }
    }
    return result;
  }
}
