import 'package:flutter/material.dart';

import '../i18n/ui_text.dart';
import '../services/g2_variant_profile.dart';
import '../services/creature_mobility.dart';
import '../services/weapon_simulation_recommendations.dart';
import 'creature_mobility_section.dart';

/// Información de la fuente seleccionada, separada de las estimaciones temporales.
class G2VariantSourceInformation extends StatelessWidget {
  const G2VariantSourceInformation({super.key, required this.profile});
  final G2VariantProfile profile;

  String _type(String language, String type) => switch (type) {
    'general' => uiText(
      language,
      'General damage',
      'Daño general',
      'Общий урон',
      'Dano geral',
    ),
    'stabbing' => uiText(
      language,
      'Stabbing',
      'Penetrante',
      'Колющий',
      'Perfurante',
    ),
    'slashing' => uiText(
      language,
      'Slashing',
      'Cortante',
      'Режущий',
      'Cortante',
    ),
    'fresh' => uiText(language, 'Fresh', 'Fresco', 'Свежесть', 'Fresco'),
    'sour' => uiText(language, 'Sour', 'Ácido', 'Кислый', 'Ácido'),
    'spicy' => uiText(language, 'Spicy', 'Picante', 'Острый', 'Picante'),
    'salty' => uiText(language, 'Salty', 'Salado', 'Солёный', 'Salgado'),
    'water' => uiText(language, 'Water', 'Agua', 'Вода', 'Água'),
    'gas' => uiText(language, 'Gas', 'Gas', 'Газ', 'Gás'),
    'poison' => uiText(language, 'Poison', 'Veneno', 'Яд', 'Veneno'),
    'venom' => uiText(language, 'Venom', 'Toxina', 'Токсин', 'Peçonha'),
    'explosive' => uiText(
      language,
      'Explosive',
      'Explosivo',
      'Взрывной',
      'Explosivo',
    ),
    'shock' => uiText(
      language,
      'Shock',
      'Eléctrico',
      'Электрический',
      'Elétrico',
    ),
    _ => type,
  };

  @override
  Widget build(BuildContext context) {
    final language = Localizations.localeOf(context).languageCode;
    String t(String en, String es, String ru, String pt) =>
        uiText(language, en, es, ru, pt);
    final r = profile.reaction;
    final types = <String>{
      for (final s in profile.statuses)
        if (s['kind'] == 'DamageReduction')
          ...(s['types'] as List).cast<String>(),
    };
    const engine = WeaponSimulationEngine();
    return Semantics(
      container: true,
      child: ExpansionTile(
        title: Text(
          t(
            'Verified variant parameters',
            'Parámetros verificados de variante',
            'Проверенные параметры варианта',
            'Parâmetros verificados da variante',
          ),
        ),
        children: [
          if (profile.health != null)
            ListTile(
              title: Text(
                '${t('Health', 'Salud', 'Здоровье', 'Vida')} · ${profile.health}',
              ),
            ),
          if (r['MaxStunValue'] != null)
            ListTile(
              title: Text(
                '${t('Stun threshold', 'Umbral de aturdimiento', 'Порог оглушения', 'Limiar de atordoamento')} · ${r['MaxStunValue']}',
              ),
            ),
          if (r['MaxPoise'] != null)
            ListTile(
              title: Text(
                '${t('Poise threshold', 'Umbral de equilibrio', 'Порог стойкости', 'Limiar de equilíbrio')} · ${r['MaxPoise']}',
              ),
            ),
          if (r['PoiseDecayRate'] != null)
            ListTile(
              title: Text(
                '${t('Poise decay', 'Pérdida de equilibrio', 'Спад стойкости', 'Decaimento de equilíbrio')} · ${r['PoiseDecayRate']}',
              ),
            ),
          if (r['StunDuration'] != null)
            ListTile(
              title: Text(
                '${t('Stun duration', 'Duración de aturdimiento', 'Длительность оглушения', 'Duração do atordoamento')} · ${r['StunDuration']} s',
              ),
            ),
          if (r['StunCooldown'] != null)
            ListTile(
              title: Text(
                '${t('Stun cooldown', 'Enfriamiento de aturdimiento', 'Перезарядка оглушения', 'Recarga de atordoamento')} · ${r['StunCooldown']} s',
              ),
            ),
          if (r['StunDecayRate'] != null)
            ListTile(
              title: Text(
                '${t('Stun decay rate', 'Decaimiento de aturdimiento', 'Скорость спада оглушения', 'Taxa de decaimento do atordoamento')} · ${r['StunDecayRate']}',
              ),
            ),
          if (r['bOnlyStunWhileFlying'] == true)
            ListTile(
              title: Text(
                t(
                  'Stun restricted to flight',
                  'Aturdimiento limitado al vuelo',
                  'Оглушение ограничено полётом',
                  'Atordoamento limitado ao voo',
                ),
              ),
            ),
          FutureBuilder<Map<String, dynamic>>(
            future: WeaponSimulationRepository.constants('g2'),
            builder: (context, snapshot) => Column(
              children: [
                if (snapshot.hasData)
                  for (final row in CreatureMobility.g2(
                    profile.movement,
                    profile.data['navigation'] as Map? ?? const {},
                    snapshot.data!['player'] as Map,
                  ))
                    MobilityLabel(mobility: row),
              ],
            ),
          ),
          for (final type in types)
            ListTile(
              title: Text(_type(language, type)),
              subtitle: Text(switch (engine.directVariantModifier(
                profile,
                type,
              )) {
                final double value => '×$value',
                _ => t(
                  'No unique direct value',
                  'Sin valor directo único',
                  'Нет единого прямого значения',
                  'Sem valor direto único',
                ),
              }),
            ),
          ExpansionTile(
            title: Text(
              t(
                'Other source effects',
                'Otros efectos de la fuente',
                'Другие эффекты источника',
                'Outros efeitos da fonte',
              ),
            ),
            children: [
              for (final s in profile.statuses)
                if (s['kind'] != 'DamageReduction' ||
                    s['conditional'] == true ||
                    (s['types'] as List).isEmpty)
                  ListTile(
                    title: Text(switch (s['kind']) {
                      'DamageReduction' => t(
                        'Conditional or unclassified damage modifier',
                        'Modificador de daño condicional o sin clasificar',
                        'Условный или неклассифицированный модификатор урона',
                        'Modificador de dano condicional ou não classificado',
                      ),
                      'AttackDamage' => t(
                        'Attack damage modifier',
                        'Modificador del daño de ataque',
                        'Модификатор урона атаки',
                        'Modificador de dano de ataque',
                      ),
                      'ApplyAttackEffect' => t(
                        'Linked attack effect',
                        'Efecto de ataque vinculado',
                        'Связанный эффект атаки',
                        'Efeito de ataque vinculado',
                      ),
                      'Immunity' => t(
                        'Status immunity',
                        'Inmunidad de estado',
                        'Иммунитет к состоянию',
                        'Imunidade a estado',
                      ),
                      _ => t(
                        'Other status effect',
                        'Otro efecto de estado',
                        'Другой эффект состояния',
                        'Outro efeito de estado',
                      ),
                    }),
                    subtitle: Text(
                      '${s['value']} · ${s['conditional'] == true ? t('Tagged or conditional', 'Con etiquetas o condiciones', 'С тегами или условиями', 'Com etiquetas ou condições') : t('Source value', 'Valor de fuente', 'Значение источника', 'Valor da fonte')}',
                    ),
                  ),
            ],
          ),
          Text(
            '${t('Listed or linked abilities', 'Habilidades listadas o vinculadas', 'Указанные или связанные способности', 'Habilidades listadas ou vinculadas')} · ${profile.data['abilities'] is List ? (profile.data['abilities'] as List).length : 0}',
          ),
          Text(
            '${t('Unresolved attack references', 'Referencias de ataque sin resolver', 'Неопределённые ссылки атак', 'Referências de ataque não resolvidas')} · ${profile.data['unresolvedAbilities']}',
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              t(
                'Values describe direct source modifiers only. Global, conditional and random effects are not combined. Attack timing and behavior remain unmodeled.',
                'Los valores son modificadores directos de la fuente. No se combinan efectos globales, condicionales ni aleatorios. La cadencia y el comportamiento siguen sin modelar.',
                'Показаны только прямые модификаторы источника. Глобальные, условные и случайные эффекты не объединяются. Частота атак и поведение не моделируются.',
                'Os valores são modificadores diretos da fonte. Efeitos globais, condicionais e aleatórios não são combinados. A cadência e o comportamento continuam sem modelo.',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
