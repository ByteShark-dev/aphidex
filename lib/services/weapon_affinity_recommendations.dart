import '../data/weapon_route_eligibility.dart';
import '../models/combat_recommendation.dart';
import 'g2_variant_profile.dart';
import 'weapon_recommendations_v2.dart';

/// Direct, unconditional type affinity only. This is not a timed simulation.
class WeaponAffinity {
  const WeaponAffinity(this.choice, this.type, this.modifier);
  final WeaponChoice choice;
  final String type;
  final double modifier;
}

List<WeaponAffinity> weaponAffinities({
  required G2VariantProfile profile,
  required CombatRecommendationCatalog catalog,
  required WeaponOptions options,
  required String medium,
  required WeaponRecommendationMode mode,
  required List<WeaponChoice> owned,
}) {
  if (options.game != 'g2' ||
      profile.data['lineageVerified'] != true ||
      !{'surface', 'underwater'}.contains(medium)) {
    return [];
  }
  final weapons = {for (final w in catalog.weapons) w.id: w};
  final ammo = {for (final a in catalog.projectiles) a.id: a};
  final choices = <WeaponChoice>[];
  if (mode == WeaponRecommendationMode.equipment) {
    choices.addAll(
      owned.where(
        (c) =>
            options.valid(c, 0, medium) && isPracticalWeaponRoute('g2', c.ammo),
      ),
    );
  } else {
    for (final w in options.weaponList) {
      if (w.infused || !weapons.containsKey(w.id)) continue;
      final level = mode == WeaponRecommendationMode.maximum
          ? (w
                .paths(0)
                .keys
                .map(int.tryParse)
                .whereType<int>()
                .fold<int>(0, (a, b) => a > b ? a : b))
          : 0;
      for (final flavor in w.flavors(0, level)) {
        for (final route in w.routes(medium)) {
          if (route['attack_mode'] != 'normal') continue;
          final a = route['ammo'] as String;
          if (!isPracticalWeaponRoute('g2', a)) continue;
          choices.add(
            WeaponChoice(
              instanceId: '',
              weapon: w.id,
              level: level,
              tier: mode == WeaponRecommendationMode.maximum
                  ? w.tiers.reduce((a, b) => a > b ? a : b)
                  : w.originalTier,
              flavor: flavor,
              ammo: a,
              attackMode: route['attack_mode'] as String,
              attackRoute: route['attack_route'] as String,
            ),
          );
        }
      }
    }
  }
  final result = <WeaponAffinity>[];
  for (final choice in choices) {
    final w = weapons[choice.weapon];
    if (w == null) continue;
    final projectile = choice.ammo.isEmpty ? null : ammo[choice.ammo];
    if (choice.ammo.isNotEmpty &&
        (projectile == null || !projectile.launcherIds.contains(w.id))) {
      continue;
    }
    final List<(String?, String?)> types;
    if (choice.attackRoute != 'primary' && choice.attackRoute != 'projectile') {
      continue;
    }
    if (choice.level == 0 || projectile != null) {
      final attacks = projectile == null ? w.attacks : [projectile.attack];
      final states = [
        for (final a in attacks)
          if (choice.attackMode == 'normal')
            a.base
          else if (choice.attackMode == 'charged')
            a.charged
          else if (choice.attackMode == 'perfect')
            a.perfect,
      ];
      types = [
        for (final a in states)
          if (a.damage != null && a.damage! > 0) (a.physical, a.element),
      ];
    } else {
      // Upgraded route records do not establish charged/perfect hit types.
      if (choice.attackMode != 'normal') continue;
      final routes = w.routes.where(
        (r) => r.tag == choice.flavor && r.maxLevel >= choice.level,
      );
      types = [
        for (final r in routes)
          for (final a in r.attacks)
            if (a.projectedDamage != null && a.projectedDamage! > 0)
              (a.physical, a.element),
      ];
    }
    // Only show a single type when the attack has a consistent affinity.
    final affinities = <(String, double)>{};
    var unknown = false;
    for (final (physical, element) in types) {
      final type = element ?? physical;
      final modifier = type == null ? null : profile.directDamageModifier(type);
      if (type == null || modifier == null) {
        unknown = true;
        break;
      }
      affinities.add((type, modifier));
    }
    if (unknown || affinities.length != 1) continue;
    final (type, modifier) = affinities.single;
    if (modifier <= 0) continue;
    result.add(WeaponAffinity(choice, type, modifier));
  }
  result.sort((a, b) {
    final cmp = b.modifier.compareTo(a.modifier);
    return cmp != 0 ? cmp : a.choice.weapon.compareTo(b.choice.weapon);
  });
  return result;
}
