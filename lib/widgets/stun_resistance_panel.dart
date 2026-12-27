import 'package:flutter/material.dart';

import '../i18n/ui_text.dart';
import '../models/creature_combat_context.dart';
import '../services/g2_variant_profile.dart';
import '../services/stun_presentation.dart';
import '../services/weapon_simulation_recommendations.dart';

class StunResistancePanel extends StatefulWidget {
  const StunResistancePanel({
    super.key,
    required this.combat,
    this.airborneSelection,
    this.onAirborneChanged,
    this.modelLoader,
  });
  final CreatureCombatContext combat;
  final bool? airborneSelection;
  final ValueChanged<bool>? onAirborneChanged;
  @visibleForTesting
  final Future<Map<String, dynamic>> Function()? modelLoader;

  @override
  State<StunResistancePanel> createState() => _StunResistancePanelState();
}

class _StunResistancePanelState extends State<StunResistancePanel> {
  late Future<Map<String, dynamic>> future = load();
  bool? airborne;
  String? medium;

  @override
  void initState() {
    super.initState();
    airborne = widget.airborneSelection;
  }

  Future<Map<String, dynamic>> load() async {
    if (widget.modelLoader != null) return widget.modelLoader!();
    final c = widget.combat;
    final game = c.enemy.game;
    var model = c.isVariant
        ? await WeaponSimulationRepository.variant(
            game,
            c.enemy.id,
            encounterId: c.encounter?.id,
            infusionId: c.infusion?.id,
          )
        : await WeaponSimulationRepository.encounter(game, c.enemy.id, medium);
    if (model['contextRequired'] == true) {
      final media = (model['availableMedia'] as List).cast<String>();
      if (media.isNotEmpty) {
        final selected =
            medium ?? (media.contains('surface') ? 'surface' : media.first);
        model = {
          ...await WeaponSimulationRepository.encounter(
            game,
            c.enemy.id,
            selected,
          ),
          'availableMedia': media,
          'selectedMedium': selected,
        };
      }
    } else if (medium != null && !c.isVariant) {
      final coverage =
          (await WeaponSimulationRepository.coverage())[game] as Map;
      final contexts = (coverage['contexts'] as Map)[c.enemy.id] as Map?;
      if (contexts != null) {
        model = {
          ...model,
          'availableMedia': contexts.keys.toList(),
          'selectedMedium': medium,
        };
      }
    }
    return {
      ...model,
      'constants': await WeaponSimulationRepository.constants(game),
    };
  }

  @override
  void didUpdateWidget(covariant StunResistancePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.combat.identity != widget.combat.identity) {
      airborne = widget.airborneSelection;
      medium = null;
      future = load();
    } else if (oldWidget.airborneSelection != widget.airborneSelection) {
      airborne = widget.airborneSelection;
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    String t(String en, String es, String ru, String pt) =>
        uiText(lang, en, es, ru, pt);
    return FutureBuilder<Map<String, dynamic>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Text(
            t(
              'Loading stun data…',
              'Cargando datos de aturdimiento…',
              'Загрузка данных оглушения…',
              'Carregando dados de atordoamento…',
            ),
          );
        }
        final model = snapshot.data ?? const <String, dynamic>{};
        final variant = model['sourceVariant'];
        final data = variant is G2VariantProfile
            ? {...model, ...variant.data}
            : model;
        final reaction = data['reaction'] as Map?;
        final flightFlag =
            (data['navigation'] as Map?)?['bCanFly'] ??
            data['fly'] ??
            (data['movement'] as Map?)?['bCanFly'];
        final underwater =
            model['selectedMedium'] == 'underwater' ||
            model['medium'] == 'underwater' ||
            model['affinityMedium'] == 'underwater';
        final canFly = flightFlag == true && !underwater;
        final inFlight = canFly && (airborne ?? true);
        final immune = data['stunImmune'] == true;
        final value = StunPresentation.resolve(
          reaction: reaction,
          constants:
              model['selectedMedium'] == 'underwater' ||
                  (variant is G2VariantProfile &&
                      model['variantModelVerified'] != true)
              ? null
              : model['constants'] as Map?,
          immune: immune,
          airborne: inFlight,
          canFly: canFly,
          immuneFlying: data['immuneFlyingStun'] == true,
        );
        String n(double x) =>
            x == x.roundToDouble() ? x.toInt().toString() : x.toString();
        final status = switch (value.availability) {
          StunAvailability.available => t(
            'At least ${value.blocks} perfect blocks to stun (${n(value.contribution!)} points each)',
            'Al menos ${value.blocks} bloqueos perfectos para aturdir (${n(value.contribution!)} puntos cada uno)',
            'Не менее ${value.blocks} идеальных блоков для оглушения (${n(value.contribution!)} очков каждый)',
            'Pelo menos ${value.blocks} bloqueios perfeitos para atordoar (${n(value.contribution!)} pontos cada)',
          ),
          StunAvailability.immune => t(
            'Immune to stun',
            'Inmune al aturdimiento',
            'Иммунитет к оглушению',
            'Imune a atordoamento',
          ),
          StunAvailability.airborneOnly => t(
            'Can be stunned only while airborne',
            'Solo se aturde en vuelo',
            'Оглушение только в полёте',
            'Só pode ser atordoado no ar',
          ),
          StunAvailability.noContribution => t(
            'Perfect blocks contribute no stun here',
            'El bloqueo perfecto no aporta aturdimiento aquí',
            'Идеальный блок здесь не даёт оглушения',
            'O bloqueio perfeito não acumula atordoamento aqui',
          ),
          StunAvailability.unavailable => t(
            'Stun calculation unavailable',
            'Cálculo de aturdimiento no disponible',
            'Расчёт оглушения недоступен',
            'Cálculo de atordoamento indisponível',
          ),
        };
        return Semantics(
          container: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                t(
                  'Stun resistance',
                  'Resistencia al aturdimiento',
                  'Сопротивление оглушению',
                  'Resistência a atordoamento',
                ),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (model['availableMedia'] is List)
                DropdownButtonFormField<String>(
                  initialValue: model['selectedMedium'] as String?,
                  key: ValueKey(model['selectedMedium']),
                  decoration: InputDecoration(
                    labelText: t('Environment', 'Entorno', 'Среда', 'Ambiente'),
                  ),
                  items: [
                    for (final m
                        in (model['availableMedia'] as List).cast<String>())
                      DropdownMenuItem(
                        value: m,
                        child: Text(switch (m) {
                          'surface' => t(
                            'Surface',
                            'Superficie',
                            'Поверхность',
                            'Superfície',
                          ),
                          'underwater' => t(
                            'Underwater',
                            'Bajo el agua',
                            'Под водой',
                            'Debaixo d’água',
                          ),
                          _ => t(
                            'Unknown environment',
                            'Entorno desconocido',
                            'Неизвестная среда',
                            'Ambiente desconhecido',
                          ),
                        }),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setState(() {
                        medium = value;
                        future = load();
                      });
                    }
                  },
                ),
              if (value.blocks != null) ...[
                const SizedBox(height: 6),
                ExcludeSemantics(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final count = value.blocks!.clamp(1, 20);
                      return Row(
                        children: [
                          for (var i = 0; i < count; i++)
                            Expanded(
                              child: Container(
                                height: 12,
                                margin: const EdgeInsets.only(right: 2),
                                decoration: BoxDecoration(
                                  color: Color.lerp(
                                    const Color(0xff90caf9),
                                    const Color(0xff0d47a1),
                                    count == 1 ? 1 : i / (count - 1),
                                  ),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
                Text(status),
                Text(
                  '${t('Stun threshold', 'Umbral de aturdimiento', 'Порог оглушения', 'Limite de atordoamento')} · ${n(value.threshold!)}',
                ),
                Text(
                  t(
                    'Theoretical minimum from zero without decay.',
                    'Mínimo teórico desde cero sin pérdida de puntos.',
                    'Теоретический минимум с нуля без потери очков.',
                    'Mínimo teórico a partir de zero sem perda de pontos.',
                  ),
                ),
              ] else
                Text(status),
              if (canFly)
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    t('Airborne context', 'En vuelo', 'В полёте', 'Em voo'),
                  ),
                  value: inFlight,
                  onChanged: (v) {
                    setState(() => airborne = v);
                    widget.onAirborneChanged?.call(v);
                  },
                ),
              if (value.availability == StunAvailability.available &&
                  value.blocks! > 20)
                Text(
                  t(
                    'Segments are grouped for display.',
                    'Los segmentos se agrupan para mostrarlos.',
                    'Сегменты сгруппированы для отображения.',
                    'Os segmentos são agrupados para exibição.',
                  ),
                ),
              if (value.availability == StunAvailability.available &&
                  value.cooldown != null)
                Text(
                  t(
                    'The simulation starts cooldown after stun ends.',
                    'La simulación inicia el enfriamiento al terminar el aturdimiento.',
                    'В симуляции перезарядка начинается после оглушения.',
                    'A simulação inicia a recarga após o fim do atordoamento.',
                  ),
                ),
              if (value.availability != StunAvailability.immune &&
                  value.duration != null)
                Text(
                  '${t('Stun duration', 'Duración del aturdimiento', 'Длительность оглушения', 'Duração do atordoamento')} · ${n(value.duration!)} s',
                ),
              if (value.availability != StunAvailability.immune &&
                  value.cooldown != null)
                Text(
                  '${t('Stun cooldown', 'Enfriamiento de aturdimiento', 'Перезарядка оглушения', 'Recarga de atordoamento')} · ${n(value.cooldown!)} s',
                ),
            ],
          ),
        );
      },
    );
  }
}
