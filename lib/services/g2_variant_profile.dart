/// Parámetros estáticos de una identidad G2 corroborada. No describen la IA
/// ni constituyen una secuencia de ataques ejecutable.
class G2VariantProfile {
  const G2VariantProfile(this.data);
  final Map<String, dynamic> data;

  double? get health => (data['health'] as num?)?.toDouble();
  Map<String, dynamic> get reaction =>
      (data['reaction'] as Map).cast<String, dynamic>();
  Map<String, dynamic> get movement =>
      (data['movement'] as Map).cast<String, dynamic>();
  List<Map<String, dynamic>> get statuses => (data['statuses'] as List)
      .cast<Map>()
      .map((s) => s.cast<String, dynamic>())
      .toList();

  /// Solo permite reutilizar el modelo temporal cuando la evidencia identifica
  /// el mismo actor y coinciden los parámetros y ataques del modelo ya empaquetado.
  bool matchesBaseModel(Map<String, dynamic> model) {
    if (data['baseModelReuseCandidate'] != true ||
        model['hp'] != data['health']) {
      return false;
    }
    final modelReaction = model['reaction'] as Map?;
    final modelMovement = model['movement'] as Map?;
    if (modelReaction == null || modelMovement == null) return false;
    if (reaction.entries.any((e) => modelReaction[e.key] != e.value) ||
        movement.entries.any((e) => modelMovement[e.key] != e.value)) {
      return false;
    }
    final mitigation = model['mitigation'] as Map?;
    if (mitigation == null) return false;
    for (final entry in mitigation.entries) {
      final direct = directDamageModifier(entry.key.toString());
      if (direct != null && direct != entry.value) return false;
    }
    final source = <String, num>{};
    for (final a in (data['abilities'] as List).cast<Map>()) {
      final attack = a['attack'] as Map?;
      final damage = (attack?['primary'] as Map?)?['damage'];
      if (damage is num && damage > 0) source[a['id'] as String] = damage;
    }
    final abilities = model['abilities'] as List?;
    if (abilities == null ||
        abilities.length != source.length ||
        source.isEmpty) {
      return false;
    }
    return abilities.cast<Map>().every((a) => source[a['id']] == a['damage']);
  }

  /// Un único modificador directo de ese tipo, sin acumular estados, efectos
  /// globales ni condiciones. Null indica que no hay un valor directo único.
  double? directDamageModifier(String type) {
    final matches = statuses
        .where(
          (s) =>
              s['kind'] == 'DamageReduction' &&
              s['conditional'] != true &&
              (s['types'] as List).contains(type) &&
              s['value'] is num,
        )
        .toList();
    if (matches.length != 1) return null;
    return (matches.single['value'] as num).toDouble();
  }
}

/// Resuelve exclusivamente la pareja de IDs seleccionada. No combina perfiles
/// de encuentro e infusión ni hereda un modelo temporal de la criatura base.
class G2VariantProfiles {
  const G2VariantProfiles(this.data);
  final Map<String, dynamic> data;

  G2VariantProfile? resolve(
    String enemyId, {
    String? encounterId,
    String? infusionId,
  }) {
    if ((encounterId == null) == (infusionId == null)) return null;
    final group = data[encounterId != null ? 'encounters' : 'infusions'] as Map;
    final value = group['$enemyId:${encounterId ?? infusionId}'];
    return value is Map
        ? G2VariantProfile(value.cast<String, dynamic>())
        : null;
  }
}

/// Excepción corroborada en el contenedor propio de Leviathan. Las opciones
/// Fresh y Spicy del catálogo no tienen aparición verificada para este actor.
bool isUnverifiedG2Infusion(String enemyId, String infusionId) =>
    enemyId == 'g2_ogrr_toe_biter_leviathan' &&
    (infusionId == 'fresh' || infusionId == 'spicy');
