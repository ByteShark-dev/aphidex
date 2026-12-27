import '../i18n/ui_text.dart';
import '../models/equipment.dart';

class EquipmentEffectView {
  const EquipmentEffectView(this.id, this.label, this.detail);

  final String id;
  final String label;
  final String detail;
}

/// Presentation of equipment effects. Trigger values are never treated as
/// effect magnitudes. Only explicitly paired source rows share an activation.
class EquipmentEffectPresentation {
  const EquipmentEffectPresentation._();

  static const _labels = <String, (String, String, String, String)>{
    'general': (
      'Generic damage',
      'Daño genérico',
      'Обычный урон',
      'Dano genérico',
    ),
    'slashing': ('Slashing', 'Tajo', 'Режущий урон', 'Corte'),
    'stabbing': ('Stabbing', 'Perforación', 'Колющий урон', 'Perfuração'),
    'chopping': ('Chopping', 'Corte pesado', 'Рубящий урон', 'Corte pesado'),
    'fresh': ('Fresh damage', 'Daño fresco', 'Свежий урон', 'Dano fresco'),
    'salty': ('Salty damage', 'Daño salado', 'Солёный урон', 'Dano salgado'),
    'spicy': ('Spicy damage', 'Daño picante', 'Острый урон', 'Dano picante'),
    'sour': ('Sour damage', 'Daño ácido', 'Кислый урон', 'Dano azedo'),
    'venom': ('Venom', 'Veneno', 'Яд', 'Veneno'),
    'chill': ('Chill', 'Frío', 'Охлаждение', 'Frio'),
    'sizzle': ('Sizzle', 'Quemadura', 'Перегрев', 'Queimadura'),
    'tang_buildup': ('Corrosion', 'Corrosión', 'Коррозия', 'Corrosão'),
    'stun': ('Stun', 'Aturdimiento', 'Оглушение', 'Atordoamento'),
    'health': ('Health', 'Salud', 'Здоровье', 'Saúde'),
    'health_percentage': ('Healing', 'Curación', 'Лечение', 'Cura'),
    'critical_hit_chance': (
      'Critical hit chance',
      'Probabilidad de golpe crítico',
      'Шанс критического удара',
      'Chance de acerto crítico',
    ),
    'critical_damage': (
      'Critical damage',
      'Daño crítico',
      'Критический урон',
      'Dano crítico',
    ),
    'attack_damage': (
      'Attack damage',
      'Daño de ataque',
      'Урон атаки',
      'Dano de ataque',
    ),
    'attack_speed': (
      'Attack speed',
      'Velocidad de ataque',
      'Скорость атаки',
      'Velocidade de ataque',
    ),
    'damage_reduction': (
      'Damage resistance',
      'Resistencia al daño',
      'Сопротивление урону',
      'Resistência a dano',
    ),
    'damage_reduction_multiplier': (
      'Damage reduction',
      'Reducción de daño',
      'Снижение урона',
      'Redução de dano',
    ),
    'healing_received': (
      'Healing received',
      'Curación recibida',
      'Получаемое лечение',
      'Cura recebida',
    ),
    'life_steal': (
      'Life steal',
      'Robo de vida',
      'Кража здоровья',
      'Roubo de vida',
    ),
    'move_speed': (
      'Movement speed',
      'Velocidad de movimiento',
      'Скорость движения',
      'Velocidade de movimento',
    ),
    'frozen_shatter_damage': (
      'Frozen shatter damage',
      'Daño al romper hielo',
      'Урон при раскалывании льда',
      'Dano ao quebrar gelo',
    ),
    'perfect_charged_time': (
      'Perfect charge time',
      'Tiempo de carga perfecta',
      'Время идеального заряда',
      'Tempo de carga perfeita',
    ),
    'threat_multiplier': (
      'Threat generation',
      'Generación de amenaza',
      'Создание угрозы',
      'Geração de ameaça',
    ),
    'trigger_extra_attack': (
      'Additional attack',
      'Ataque adicional',
      'Дополнительная атака',
      'Ataque adicional',
    ),
    'team_change': (
      'Friendly allegiance',
      'Alianza amistosa',
      'Дружественная сторона',
      'Aliança amigável',
    ),
    'summon_status_effect': (
      'Status effect on summon',
      'Efecto de estado al invocar',
      'Эффект состояния при призыве',
      'Efeito de status ao invocar',
    ),
    'max_health': (
      'Maximum health',
      'Salud máxima',
      'Максимальное здоровье',
      'Saúde máxima',
    ),
    'stamina_regen_rate': (
      'Stamina regeneration',
      'Regeneración de aguante',
      'Восстановление выносливости',
      'Regeneração de vigor',
    ),
    'stamina_attack': (
      'Attack stamina',
      'Aguante al atacar',
      'Выносливость при атаке',
      'Vigor ao atacar',
    ),
    'stamina_block': (
      'Block stamina',
      'Aguante al bloquear',
      'Выносливость при блоке',
      'Vigor ao bloquear',
    ),
    'stamina_dodge': (
      'Dodge stamina',
      'Aguante al esquivar',
      'Выносливость при уклонении',
      'Vigor ao esquivar',
    ),
    'stamina_sprint': (
      'Sprint stamina',
      'Aguante al correr',
      'Выносливость при беге',
      'Vigor ao correr',
    ),
    'swim_speed': (
      'Swim speed',
      'Velocidad al nadar',
      'Скорость плавания',
      'Velocidade de nado',
    ),
    'water_breathing_rate': (
      'Underwater breathing',
      'Respiración bajo el agua',
      'Дыхание под водой',
      'Respiração subaquática',
    ),
    'chill_rate_multiplier': (
      'Chill resistance',
      'Resistencia al frío',
      'Сопротивление холоду',
      'Resistência ao frio',
    ),
    'venom_rate_multiplier': (
      'Venom resistance',
      'Resistencia al veneno',
      'Сопротивление яду',
      'Resistência a veneno',
    ),
    'equipment_durability': (
      'Equipment durability',
      'Durabilidad del equipo',
      'Прочность снаряжения',
      'Durabilidade do equipamento',
    ),
    'immunity': ('Immunity', 'Inmunidad', 'Иммунитет', 'Imunidade'),
    'steal_chance': (
      'Steal chance',
      'Probabilidad de robo',
      'Шанс кражи',
      'Chance de roubo',
    ),
    'luck': ('Luck', 'Suerte', 'Удача', 'Sorte'),
    'perfect_block_time': (
      'Perfect block window',
      'Ventana de bloqueo perfecto',
      'Окно идеального блока',
      'Janela de bloqueio perfeito',
    ),
    'sizzle_rate_multiplier': (
      'Sizzle resistance',
      'Resistencia a quemaduras',
      'Сопротивление перегреву',
      'Resistência à queimadura',
    ),
    'neutral_allegiance': (
      'Neutral allegiance',
      'Alianza neutral',
      'Нейтральная сторона',
      'Aliança neutra',
    ),
  };

  static const _pairs = <String, String>{
    'OnKillPercentageHealMediumTrigger': 'PercentageHealMedium',
    'LowLifeCriticalUpTrigger': 'LowLifeCriticalUp',
    'LowLifeDefenseUpTrigger': 'LowLifeDefenseUp',
    'ApplyAttackEffectStabResistDownTrigger': 'ApplyAttackEffectStabResistDown',
    'PuckerHealingReceivedDownTrigger': 'PuckerHealingReceivedDown',
    'CricketBowUniqueCritAttackDownTrigger': 'CricketBowUniqueCritAttackDown',
    'CricketBowUniqueCritSlowTrigger': 'CricketBowUniqueCritSlow',
    'CricketBowUniqueCritStunTrigger': 'CricketBowUniqueCritStun',
  };

  static const _linkedLabels = <String, (String, String, String, String)>{
    'ApplyAttackEffectStabResistDown': (
      'Reduced stabbing resistance',
      'Reducción de resistencia a perforación',
      'Снижение сопротивления колющему урону',
      'Redução de resistência à perfuração',
    ),
    'PuckerHealingReceivedDown': (
      'Reduced healing received',
      'Reducción de curación recibida',
      'Снижение получаемого лечения',
      'Redução de cura recebida',
    ),
    'CricketBowUniqueCritAttackDown': (
      'Reduced attack damage',
      'Reducción de daño de ataque',
      'Снижение урона атаки',
      'Redução de dano de ataque',
    ),
    'CricketBowUniqueCritSlow': (
      'Slowed movement',
      'Movimiento ralentizado',
      'Замедление движения',
      'Movimento desacelerado',
    ),
  };

  static List<EquipmentEffectView> views(
    List<EquipmentEffectRelation> relations,
    String language, {
    List<String> legacyEffects = const [],
  }) {
    if (relations.isEmpty) return _legacyViews(legacyEffects, language);
    final activations = <String, EquipmentEffectRelation>{};
    for (final trigger in relations) {
      if (!trigger.effectId.startsWith('apply_')) continue;
      final target = _pairs[trigger.sourceRow];
      if (target != null &&
          relations.where((r) => r.sourceRow == target).length == 1) {
        activations[target] = trigger;
      }
    }
    final result = <EquipmentEffectView>[];
    final seen = <(String, String, String)>{};
    for (final r in relations) {
      final id = r.effectId;
      if (id == 'none' || id.startsWith('apply_')) continue;
      // Some rows classified as extra attacks describe other mechanics.
      if (id == 'trigger_extra_attack' &&
          !(r.sourceRow ?? '').contains('ExtraAttack') &&
          r.sourceRow != 'SnailShieldShockAttack' &&
          r.sourceRow != 'ChargeAttackAoESpicyTrigger' &&
          r.sourceRow != 'LizardTriggerExtraAttackSpicy') {
        continue;
      }
      final labels =
          (activations.containsKey(r.sourceRow)
              ? _linkedLabels[r.sourceRow]
              : null) ??
          _labels[id];
      if (labels == null) continue;
      final label = uiText(
        language,
        labels.$1,
        labels.$2,
        labels.$3,
        labels.$4,
      );
      final parts = <String>[];
      final trigger = activations[r.sourceRow];
      final pair = trigger?.sourceRow;
      if ((r.sourceRow ?? '').startsWith('LowLife') && trigger == null) {
        continue;
      }
      if (id == 'health_percentage' &&
          pair != 'OnKillPercentageHealMediumTrigger') {
        continue;
      }
      if (pair == 'OnKillPercentageHealMediumTrigger' &&
          id == 'health_percentage') {
        parts.add(
          uiText(
            language,
            'On elimination',
            'Al eliminar',
            'При устранении',
            'Ao eliminar',
          ),
        );
      } else if (pair == 'LowLifeCriticalUpTrigger' ||
          pair == 'LowLifeDefenseUpTrigger') {
        parts.add(
          uiText(
            language,
            'When damaged at low health',
            'Al recibir daño con poca salud',
            'При получении урона при низком здоровье',
            'Ao sofrer dano com pouca saúde',
          ),
        );
      } else {
        final activation = _activation(
          language,
          trigger?.activation ?? r.activation,
        );
        if (activation != null) parts.add(activation);
      }
      if (id == 'trigger_extra_attack' &&
          (r.sourceRow ?? '').contains('ComboFinish')) {
        parts.add(
          uiText(
            language,
            'At combo finish',
            'Al finalizar el combo',
            'В конце серии атак',
            'Ao finalizar o combo',
          ),
        );
      }
      final value = r.value;
      // These values are fractions. Trigger values and other units are omitted.
      if (value != null &&
          value.isFinite &&
          (id == 'critical_hit_chance' ||
              id == 'critical_damage' ||
              id == 'life_steal' ||
              (id == 'health_percentage' &&
                  pair == 'OnKillPercentageHealMediumTrigger'))) {
        final percent = value * 100;
        parts.add(
          '${percent == percent.roundToDouble() ? percent.round() : percent.toStringAsFixed(1)}%',
        );
      }
      if (id == 'team_change' &&
          r.sourceRow == 'TeamChangePlayerFriendly' &&
          r.duration != null &&
          r.duration! > 0) {
        parts.add('${r.duration!.toStringAsFixed(0)} s');
      }
      final detail = parts.join(' · ');
      if (seen.add((id, label, detail))) {
        result.add(EquipmentEffectView(id, label, detail));
      }
    }
    return result;
  }

  // Older equipment entries have names only. Show recognizable effects without
  // guessing magnitudes or activation conditions from unlinked trigger rows.
  static List<EquipmentEffectView> _legacyViews(
    List<String> effects,
    String language,
  ) {
    const patterns = <String, String>{
      'MaxHealth': 'max_health',
      'StaminaRegen': 'stamina_regen_rate',
      'StaminaAttack': 'stamina_attack',
      'StaminaBlock': 'stamina_block',
      'StaminaDodge': 'stamina_dodge',
      'StaminaSprint': 'stamina_sprint',
      'SwimSpeed': 'swim_speed',
      'WaterBreathingRate': 'water_breathing_rate',
      'ChillReduction': 'chill_rate_multiplier',
      'VenomReduction': 'venom_rate_multiplier',
      'DamageResist': 'damage_reduction',
      'AttackUp': 'attack_damage',
      'AttackDown': 'attack_damage',
      'AttackSpeed': 'attack_speed',
      'CriticalHitChance': 'critical_hit_chance',
      'CriticalDamage': 'critical_damage',
      'LifeSteal': 'life_steal',
      'MoveSpeed': 'move_speed',
      'SizzleReduction': 'sizzle_rate_multiplier',
      'Immunity': 'immunity',
      'StealChance': 'steal_chance',
      'Luck': 'luck',
      'ParryWindow': 'perfect_block_time',
      'ExtraAttack': 'trigger_extra_attack',
    };
    final result = <EquipmentEffectView>[];
    final seen = <String>{};
    for (final effect in effects) {
      String? id;
      String detail = '';
      if (effect == 'OnKillHeal') {
        id = 'health_percentage';
        detail = _activation(language, 'on_kill')!;
      } else if (effect == 'TeamChangePlayerFriendly') {
        id = 'team_change';
      } else if (effect == 'TeamChangeAphidNeutral') {
        id = 'neutral_allegiance';
      } else if (effect.contains('TriggerExtraAttack') ||
          effect.contains('ExtraAttackTrigger')) {
        id = 'trigger_extra_attack';
      } else if (!effect.contains('Trigger') && !effect.contains('Apply')) {
        for (final pattern in patterns.entries) {
          if (effect.contains(pattern.key)) {
            id = pattern.value;
            break;
          }
        }
      }
      final labels = _labels[id];
      if (id == null || labels == null || !seen.add(id)) continue;
      result.add(
        EquipmentEffectView(
          id,
          uiText(language, labels.$1, labels.$2, labels.$3, labels.$4),
          detail,
        ),
      );
    }
    return result;
  }

  static String? _activation(String language, String? value) => switch (value) {
    'on_kill' => uiText(
      language,
      'On elimination',
      'Al eliminar',
      'При устранении',
      'Ao eliminar',
    ),
    'on_damaged' => uiText(
      language,
      'When damaged',
      'Al recibir daño',
      'При получении урона',
      'Ao sofrer dano',
    ),
    'on_attack_hit' => uiText(
      language,
      'On hit',
      'Al golpear',
      'При попадании',
      'Ao acertar',
    ),
    'on_critical_hit' => uiText(
      language,
      'On critical hit',
      'Con golpe crítico',
      'При критическом ударе',
      'Com golpe crítico',
    ),
    'on_block' => uiText(
      language,
      'On block',
      'Al bloquear',
      'При блокировании',
      'Ao bloquear',
    ),
    'on_breaking_block' => uiText(
      language,
      'When breaking a block',
      'Al romper un bloqueo',
      'При пробитии блока',
      'Ao quebrar um bloqueio',
    ),
    'while_equipped' => uiText(
      language,
      'While equipped',
      'Mientras está equipado',
      'При экипировке',
      'Enquanto equipado',
    ),
    'upgrade_route' => uiText(
      language,
      'Upgrade route',
      'Ruta de mejora',
      'Путь улучшения',
      'Rota de melhoria',
    ),
    'perfectCharged_damage' => uiText(
      language,
      'Perfect charged attack',
      'Ataque cargado perfecto',
      'Идеальная заряженная атака',
      'Ataque carregado perfeito',
    ),
    'charged_damage' => uiText(
      language,
      'Charged attack',
      'Ataque cargado',
      'Заряженная атака',
      'Ataque carregado',
    ),
    'base_damage' => uiText(
      language,
      'Base attack',
      'Ataque básico',
      'Базовая атака',
      'Ataque básico',
    ),
    'summon_context' => uiText(
      language,
      'On summon',
      'Al invocar',
      'При призыве',
      'Ao invocar',
    ),
    _ => null,
  };
}
