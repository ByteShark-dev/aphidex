import 'package:flutter/material.dart';

import '../i18n/ui_text.dart';
import '../i18n/pt_br_preview_values.dart';
import '../models/defense_event.dart';
import '../services/defense_loadout_coverage.dart';
import '../services/weapon_recommendations_v2.dart';
import 'weapon_recommendations_section_v2.dart';

typedef DefenseCoverageLoader =
    Future<DefenseCoverageResult> Function({
      required String game,
      required DefensePopulation population,
      required WeaponRecommendationMode mode,
      required List<WeaponChoice> profiles,
      bool Function()? active,
    });

/// Cobertura de objetivos identificados, basada en las simulaciones existentes.
class DefenseLoadoutSection extends StatefulWidget {
  const DefenseLoadoutSection({
    super.key,
    required this.eventId,
    required this.game,
    required this.attackers,
    required this.groups,
    required this.declared,
    this.names = const {},
    this.loader = loadDefenseCoverage,
    this.displayOptions,
  });
  final String eventId, game;
  final List<DefenseAttacker> attackers;
  final List<ScheduledGroup> groups;
  final int? declared;
  final Map<String, String> names;
  final DefenseCoverageLoader loader;
  final WeaponOptions? displayOptions;

  @override
  State<DefenseLoadoutSection> createState() => _DefenseLoadoutSectionState();
}

class _DefenseLoadoutSectionState extends State<DefenseLoadoutSection> {
  WeaponRecommendationMode mode = WeaponRecommendationMode.base;
  DefenseCoverageResult? result;
  WeaponOptions? options;
  bool loading = false, failed = false;
  int generation = 0;

  DefensePopulation get population => DefensePopulation.fromSources(
    game: widget.game,
    attackers: widget.attackers,
    groups: widget.groups,
    declared: widget.declared,
  );

  void invalidate() {
    generation++;
    result = null;
    options = null;
    loading = false;
    failed = false;
  }

  @override
  void didUpdateWidget(covariant DefenseLoadoutSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.eventId != widget.eventId || oldWidget.game != widget.game) {
      invalidate();
      mode = WeaponRecommendationMode.base;
    }
  }

  Future<void> calculate() async {
    final token = ++generation;
    final game = widget.game;
    final source = population;
    final selectedMode = mode;
    bool active() => mounted && token == generation;
    setState(() {
      loading = true;
      failed = false;
      result = null;
    });
    try {
      final profiles = WeaponRecommendationRepository.profiles(game);
      final loadedOptions =
          widget.displayOptions ??
          await WeaponRecommendationRepository.options(game);
      if (!active()) return;
      final loaded = await widget.loader(
        game: game,
        population: source,
        mode: selectedMode,
        profiles: profiles,
        active: active,
      );
      if (!active()) return;
      setState(() {
        result = loaded;
        options = loadedOptions;
        loading = false;
      });
    } catch (_) {
      if (active()) {
        setState(() {
          failed = true;
          loading = false;
        });
      }
    }
  }

  Future<void> openEquipment() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => OwnedWeaponLibraryScreen(initialGame: widget.game),
      ),
    );
    if (mounted) setState(invalidate);
  }

  @override
  Widget build(BuildContext context) {
    final language = Localizations.localeOf(context).languageCode;
    String t(String en, String es, String ru, String pt) =>
        uiText(language, en, es, ru, pt);
    final source = population;
    if (!source.consistent || source.known == 0) {
      return Text(
        !source.consistent
            ? t(
                'Identified quantities exceed the declared total. Coverage is unavailable.',
                'Las cantidades identificadas superan el total declarado. La cobertura no está disponible.',
                'Опознанное количество превышает заявленный итог. Покрытие недоступно.',
                'As quantidades identificadas excedem o total declarado. A cobertura está indisponível.',
              )
            : t(
                'No verified attacker quantities are available for coverage.',
                'No hay cantidades verificadas de atacantes para calcular cobertura.',
                'Нет проверенных количеств противников для расчёта покрытия.',
                'Não há quantidades verificadas de atacantes para calcular a cobertura.',
              ),
      );
    }
    String weaponName(WeaponEstimate r) {
      if (language == 'pt') {
        final native = PtBrPreviewValues
            .labels['recommendation:${widget.game}/${r.weapon}/name'];
        if (native != null) return native;
      }
      final name = options?.weapons[r.weapon]?.data['name'] as Map?;
      return (name?[language] ?? name?['en'] ?? r.weapon).toString();
    }

    String attackLabel(String value) => switch (value) {
      'normal' => t('Normal', 'Normal', 'Обычная', 'Normal'),
      'charged' => t('Charged', 'Cargado', 'Заряженная', 'Carregado'),
      'perfect' => t(
        'Perfect charge',
        'Carga perfecta',
        'Идеальная зарядка',
        'Carga perfeita',
      ),
      _ => value,
    };
    String upgradeLabel(String value) {
      final raw = value.replaceFirst('WeaponUpgrade.', '');
      final names = <String, String>{
        'base': t('Base', 'Base', 'База', 'Base'),
        'Default': t('Mighty', 'Poderosa', 'Мощная', 'Poderosa'),
        'Mint': t('Fresh', 'Fresca', 'Свежая', 'Fresca'),
        'Salt': t('Salty', 'Salada', 'Солёная', 'Salgada'),
        'Sour': t('Sour', 'Ácida', 'Кислая', 'Ácida'),
        'Spicy': t('Spicy', 'Picante', 'Острая', 'Picante'),
        'Salty': t('Salty', 'Salada', 'Солёная', 'Salgada'),
        'Special': t('Special', 'Especial', 'Особая', 'Especial'),
      };
      for (final entry in names.entries) {
        if (!raw.startsWith(entry.key)) continue;
        final suffix = raw.substring(entry.key.length);
        final type = switch (suffix) {
          'Chop' => t('Chopping', 'Corte', 'Рубящий', 'Corte'),
          'Slash' => t('Slashing', 'Tajo', 'Режущий', 'Talho'),
          'Smash' => t('Smashing', 'Aplastamiento', 'Дробящий', 'Esmagamento'),
          'Stab' => t('Stabbing', 'Estocada', 'Колющий', 'Estocada'),
          'General' => '',
          _ => suffix,
        };
        return type.isEmpty ? entry.value : '${entry.value} · $type';
      }
      return raw;
    }

    String creatureName(String id) =>
        widget.names[id] ??
        t(
          'Unidentified name',
          'Nombre no disponible',
          'Название недоступно',
          'Nome indisponível',
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          t(
            'Weapon coverage',
            'Cobertura de armas',
            'Покрытие оружием',
            'Cobertura de armas',
          ),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Text(
          t(
            'Coverage counts identified enemies with a valid simulation for the exact configuration. It does not measure event damage or guarantee a win.',
            'La cobertura cuenta enemigos identificados con una simulación válida para la configuración exacta. No mide el daño del evento ni garantiza la victoria.',
            'Покрытие считает опознанных врагов с допустимой симуляцией точной конфигурации. Оно не измеряет урон события и не гарантирует победу.',
            'A cobertura conta inimigos identificados com simulação válida para a configuração exata. Não mede o dano do evento nem garante vitória.',
          ),
        ),
        Text(
          t(
            'All modes use NG+0. Incompatible owned configurations are excluded.',
            'Todos los modos usan NG+0. Se excluyen configuraciones propias incompatibles.',
            'Все режимы используют НГ+0. Несовместимые личные конфигурации исключены.',
            'Todos os modos usam NG+0. Configurações próprias incompatíveis são excluídas.',
          ),
        ),
        Text(
          '${t('Identified', 'Identificados', 'Опознано', 'Identificados')} · '
          '${source.known}${source.declared == null ? '' : ' / ${source.declared}'}',
        ),
        if (source.partial)
          Text(
            t(
              'Composition or scheduled groups are incomplete. Unknown quantities are excluded.',
              'La composición o los grupos están incompletos. Se excluyen las cantidades desconocidas.',
              'Состав или группы неполны. Неизвестные количества исключены.',
              'A composição ou os grupos estão incompletos. Quantidades desconhecidas são excluídas.',
            ),
          ),
        Wrap(
          spacing: 8,
          children: [
            for (final m in [
              WeaponRecommendationMode.base,
              WeaponRecommendationMode.maximum,
              WeaponRecommendationMode.equipment,
            ])
              ChoiceChip(
                label: Text(switch (m) {
                  WeaponRecommendationMode.base => t(
                    'Base',
                    'Base',
                    'База',
                    'Base',
                  ),
                  WeaponRecommendationMode.maximum => t(
                    'Maximum NG+0',
                    'Máximo NG+0',
                    'Максимум НГ+0',
                    'Máximo NG+0',
                  ),
                  WeaponRecommendationMode.equipment => t(
                    'My equipment',
                    'Mi equipo',
                    'Моё снаряжение',
                    'Meu equipamento',
                  ),
                }),
                selected: mode == m,
                onSelected: (_) => setState(() {
                  invalidate();
                  mode = m;
                }),
              ),
          ],
        ),
        if (mode == WeaponRecommendationMode.equipment)
          TextButton.icon(
            onPressed: openEquipment,
            icon: const Icon(Icons.inventory_2_outlined),
            label: Text(
              t(
                'Edit my equipment',
                'Editar mi equipo',
                'Изменить снаряжение',
                'Editar meu equipamento',
              ),
            ),
          ),
        FilledButton.icon(
          onPressed: loading ? null : calculate,
          icon: const Icon(Icons.calculate_outlined),
          label: Text(
            t(
              'Calculate coverage',
              'Calcular cobertura',
              'Рассчитать покрытие',
              'Calcular cobertura',
            ),
          ),
        ),
        if (loading) const LinearProgressIndicator(),
        if (failed)
          Text(
            t(
              'Coverage could not be calculated. Try again.',
              'No se pudo calcular la cobertura. Inténtalo de nuevo.',
              'Не удалось рассчитать покрытие. Повторите попытку.',
              'Não foi possível calcular a cobertura. Tente novamente.',
            ),
          ),
        if (result case final value?) ...[
          if (value.choices.isEmpty)
            Text(
              t(
                'No valid weapon profiles for this event and selection.',
                'No hay perfiles de armas válidos para este evento y selección.',
                'Нет подходящих профилей оружия для события и выбора.',
                'Não há perfis de armas válidos para este evento e seleção.',
              ),
            )
          else
            Text(
              '${t('Known enemies covered', 'Enemigos conocidos cubiertos', 'Покрыто известных врагов', 'Inimigos conhecidos cobertos')} · '
              '${value.covered}/${source.known} · '
              '${(100 * value.covered / source.known).toStringAsFixed(1)}%',
            ),
          for (final choice in value.choices)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(weaponName(choice.estimate)),
              subtitle: Text(
                [
                  '+${choice.estimate.level} · T${choice.estimate.tier} · ${upgradeLabel(choice.estimate.flavor)}',
                  if (choice.estimate.ammo.isNotEmpty) choice.estimate.ammo,
                  attackLabel(choice.estimate.attackMode),
                  if (choice.ranged == true)
                    t(
                      'Ranged route',
                      'Ruta a distancia',
                      'Дальняя атака',
                      'Rota à distância',
                    ),
                  if (choice.ranged == false)
                    t(
                      'Melee route',
                      'Ruta cuerpo a cuerpo',
                      'Ближняя атака',
                      'Rota corpo a corpo',
                    ),
                  for (final context in choice.contexts)
                    switch (context) {
                      'flight_capable' => t(
                        'Flight-capable targets',
                        'Objetivos capaces de volar',
                        'Летающие цели',
                        'Alvos capazes de voar',
                      ),
                      'underwater' => t(
                        'Underwater',
                        'Bajo el agua',
                        'Под водой',
                        'Debaixo d’água',
                      ),
                      'surface' => t(
                        'Surface',
                        'Superficie',
                        'Поверхность',
                        'Superfície',
                      ),
                      _ => context,
                    },
                ].join(' · '),
              ),
              children: [
                Text(
                  '${t('Source attack route', 'Ruta de ataque de origen', 'Исходный маршрут атаки', 'Rota de ataque da fonte')} · ${choice.estimate.attackRoute}',
                ),
                for (final id in choice.targets)
                  ListTile(
                    title: Text(creatureName(id)),
                    trailing: Text('×${source.counts[id]}'),
                  ),
              ],
            ),
          if (value.unmodeled.isNotEmpty)
            Text(
              '${t('No valid simulation for some identified enemies.', 'Algunos enemigos identificados carecen de simulación válida.', 'Для некоторых опознанных врагов нет допустимой симуляции.', 'Alguns inimigos identificados não têm simulação válida.')} ${value.unmodeled.map(creatureName).join(', ')}',
            ),
          Text(
            t(
              'A limited set of engine results is compared by additional known enemies, supported routes and engine rank. Only base catalog targets are used, without combined variants or infusions.',
              'Se compara un conjunto limitado de resultados del motor por enemigos conocidos adicionales, rutas respaldadas y orden del motor. Solo objetivos base del catálogo, sin combinar variantes e infusiones.',
              'Ограниченный набор результатов сравнивается по дополнительным известным врагам, подтверждённым маршрутам и порядку движка. Используются только базовые цели каталога без сочетания вариантов и усилений.',
              'Um conjunto limitado de resultados é comparado por inimigos conhecidos adicionais, rotas respaldadas e ordem do motor. Apenas alvos base do catálogo, sem combinar variantes e infusões.',
            ),
          ),
        ],
      ],
    );
  }
}
