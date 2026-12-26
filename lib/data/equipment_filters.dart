import '../models/equipment.dart';

class EquipmentFilters {
  const EquipmentFilters({
    this.domain = '',
    this.tier = '',
    this.damage = '',
    this.hands = '',
    this.compatible = '',
    this.acquisition = '',
  });

  final String domain;
  final String tier;
  final String damage;
  final String hands;
  final String compatible;
  final String acquisition;

  bool get active => [
    domain,
    tier,
    damage,
    hands,
    compatible,
    acquisition,
  ].any((v) => v.isNotEmpty);

  bool matches(EquipmentItem item, Set<String> shieldCompatibleWeapons) {
    if (domain.isNotEmpty && item.domain.name != domain) return false;
    if (tier.isNotEmpty && item.tier?.toString() != tier) return false;
    if (damage.isNotEmpty &&
        !item.attacks.any((a) => a.physical == damage || a.element == damage)) {
      return false;
    }
    if (hands.isNotEmpty && item.twoHanded != (hands == 'two')) {
      return false;
    }
    if (compatible == 'shield' && !shieldCompatibleWeapons.contains(item.id)) {
      return false;
    }
    if (acquisition == 'unresolved' && !item.acquisition.unresolved) {
      return false;
    }
    if (acquisition.isNotEmpty &&
        acquisition != 'unresolved' &&
        !item.acquisition.methods.contains(acquisition)) {
      return false;
    }
    return true;
  }
}
