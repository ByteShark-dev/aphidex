import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/services.dart';

import '../i18n/ui_text.dart';
import '../models/enemy.dart';
import '../data/ui_mapper.dart';
import '../data/effect_catalog.dart';
import 'icon_badge.dart';

/// Solo contiene asociaciones verificadas de criatura, ataque y efecto.
class G2AttackEffectDetails extends StatelessWidget {
  const G2AttackEffectDetails({
    super.key,
    required this.enemyId,
    required this.attack,
  });
  final String enemyId;
  final EnemyAttack attack;

  static Future<Map<String, dynamic>>? _data;
  static Map<String, dynamic>? _loaded;
  static Future<Map<String, dynamic>> load() {
    if (_loaded != null) return SynchronousFuture(_loaded!);
    return _data ??= _load().then((data) => _loaded = data);
  }
  static Future<Map<String, dynamic>> _load() async =>
      jsonDecode(
            await rootBundle.loadString(
              'assets/data/g2_attack_effect_presentation_v1.json',
            ),
          )
          as Map<String, dynamic>;

  @override
  Widget build(BuildContext context) {
    if (attack.statusEffects.isEmpty) {
      return const SizedBox.shrink();
    }
    final lang = Localizations.localeOf(context).languageCode;
    String t(String en, String es, String ru, String pt) =>
        uiText(lang, en, es, ru, pt);
    String number(Object? n) => n is num && n == n.roundToDouble()
        ? n.toInt().toString()
        : n.toString();
    String label(String kind) => switch (kind) {
      'buildupVenom' => t(
        'Venom buildup',
        'Acumulación de veneno',
        'Накопление яда',
        'Acúmulo de veneno',
      ),
      'buildupCorrosion' => t(
        'Corrosion buildup',
        'Acumulación de corrosión',
        'Накопление коррозии',
        'Acúmulo de corrosão',
      ),
      'buildupSizzle' => t(
        'Sizzle buildup',
        'Acumulación de quemadura',
        'Накопление перегрева',
        'Acúmulo de queimadura',
      ),
      'buildupChill' => t(
        'Cold buildup',
        'Acumulación de frío',
        'Накопление холода',
        'Acúmulo de frio',
      ),
      'modifierMoveSpeed' => t(
        'Movement speed',
        'Velocidad de movimiento',
        'Скорость движения',
        'Velocidade de movimento',
      ),
      'modifierAttackSpeed' => t(
        'Attack speed',
        'Velocidad de ataque',
        'Скорость атаки',
        'Velocidade de ataque',
      ),
      'modifierAttackDamage' => t(
        'Attack damage',
        'Daño de ataque',
        'Урон атаки',
        'Dano de ataque',
      ),
      'modifierHealingReceived' => t(
        'Healing received',
        'Curación recibida',
        'Получаемое лечение',
        'Cura recebida',
      ),
      'healthInstant' || 'healthPeriodic' => t(
        'Health change',
        'Cambio de salud',
        'Изменение здоровья',
        'Alteração de vida',
      ),
      'Venom' => t('Venom', 'Veneno', 'Яд', 'Veneno'),
      'MoveSpeed' => t(
        'Movement speed',
        'Velocidad de movimiento',
        'Скорость движения',
        'Velocidade de movimento',
      ),
      'ApplyAttackEffect' || 'PassiveAttackPatterns' => t(
        'Linked attack effect',
        'Efecto de ataque vinculado',
        'Связанный эффект атаки',
        'Efeito de ataque vinculado',
      ),
      'PerfectBlockTime' => t(
        'Perfect block window',
        'Ventana de bloqueo perfecto',
        'Окно идеального блока',
        'Janela de bloqueio perfeito',
      ),
      'ExtraTargetTokens' => t(
        'Target selection effect',
        'Efecto de selección de objetivo',
        'Эффект выбора цели',
        'Efeito de seleção de alvo',
      ),
      _ => '',
    };
    return FutureBuilder<Map<String, dynamic>>(
      future: load(),
      builder: (context, snapshot) {
        final enemy = snapshot.data?[enemyId] as Map?;
        final effects = enemy?[attack.technicalId] as Map? ?? const {};
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SizedBox.shrink();
        }
        final lines = <Widget>[];
        for (final id in attack.statusEffects) {
          final row = effects[id] as Map?;
          final kind =
              row?['kind'] as String? ??
              (id.startsWith('Venom') ? 'Venom' : '');
          final effectId = normalizedTechnicalEffectId(id);
          final catalog = effectCatalogEntryById(effectId);
          final name = label(kind).isNotEmpty
              ? label(kind)
              : catalog != null && catalog.isPlayerFacing
              ? catalog.nameFor(lang)
              : t('Effect', 'Efecto', 'Эффект', 'Efeito');
          if (row == null || row['value'] is! num) {
            lines.add(
              Chip(
                avatar: IconBadge.asset(
                  assetName: UiMapper.effectIcon(effectId),
                  size: 18,
                  padding: EdgeInsets.zero,
                ),
                label: Text(name),
              ),
            );
            continue;
          }
          final value = number(row['value']);
          final scope = row['scope'] == 'DamageOnly'
              ? t(
                  'On damage',
                  'Al causar daño',
                  'При нанесении урона',
                  'Ao causar dano',
                )
              : t(
                  'When applied',
                  'Al aplicarse',
                  'При применении',
                  'Quando aplicado',
                );
          final String detail;
          if (kind.startsWith('buildup')) {
            detail = value;
          } else if (kind.startsWith('modifier')) {
            detail = '×$value · ${number(row['duration'])} s';
          } else if (kind == 'healthInstant') {
            detail =
                '${t('Instant health change', 'Cambio instantáneo de salud', 'Мгновенное изменение здоровья', 'Alteração instantânea de vida')} · $value HP';
          } else if (kind == 'healthPeriodic') {
            detail =
                '${t('Periodic health change', 'Cambio periódico de salud', 'Периодическое изменение здоровья', 'Alteração periódica de vida')} · $value HP / ${number(row['interval'])} s · ${number(row['duration'])} s';
          } else {
            continue;
          }
          lines.add(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Chip(
                  avatar: IconBadge.asset(
                    assetName: UiMapper.effectIcon(effectId),
                    size: 18,
                    padding: EdgeInsets.zero,
                  ),
                  label: Text(name),
                ),
                Text('$scope · $detail'),
              ],
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [...lines],
        );
      },
    );
  }
}
