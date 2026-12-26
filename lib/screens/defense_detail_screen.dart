import 'package:flutter/material.dart';

import '../data/content_repositories.dart';
import '../data/enemy_repository.dart';
import '../data/entity_asset_resolver.dart';
import '../data/local_storage.dart';
import '../data/ui_mapper.dart';
import '../i18n/pt_br_overlay.dart';
import '../models/defense_event.dart';
import '../widgets/scheduled_group_timeline.dart';
import '../widgets/native_item_label.dart';
import '../widgets/defense_loadout_section.dart';
import '../services/defense_loadout_coverage.dart';
import '../services/weapon_recommendations_v2.dart';
import '../i18n/ui_text.dart';
import '../models/enemy_index_entry.dart';
import '../models/location.dart';
import '../widgets/fallback_asset_image.dart';
import 'enemy_detail_screen.dart';
import 'map_screen.dart';
import 'g1_equipment_map_screen.dart';

class DefenseDetailScreen extends StatefulWidget {
  const DefenseDetailScreen({
    super.key,
    required this.defenseId,
    this.embedded = false,
    this.defenseOverride,
    this.enemiesOverride,
    this.coverageLoaderOverride,
    this.coverageOptionsOverride,
    this.initialVariantId,
  });

  final String defenseId;
  final bool embedded;
  final DefenseDetail? defenseOverride;
  final List<EnemyIndexEntry>? enemiesOverride;
  final DefenseCoverageLoader? coverageLoaderOverride;
  final WeaponOptions? coverageOptionsOverride;
  final String? initialVariantId;

  @override
  State<DefenseDetailScreen> createState() => _DefenseDetailScreenState();
}

class _DefenseDetailScreenState extends State<DefenseDetailScreen>
    with AutomaticKeepAliveClientMixin {
  late Future<(DefenseDetail?, List<EnemyIndexEntry>)> _future;
  String? _language;
  late final ScrollController _scrollController;
  int _variant = 0;
  int _section = 0;
  bool _initialVariantApplied = false;
  final Map<int, int> _groupByVariant = {};

  String get _variantKey => 'defense_${widget.defenseId}_selected_variant_v1';
  String _groupKey(int variant) =>
      'defense_${widget.defenseId}_variant_${variant}_group_v1';

  @override
  void initState() {
    super.initState();
    _variant = widget.defenseOverride == null
        ? LocalStorage.getInt(_variantKey)
        : 0;
    _scrollController = ScrollController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final language = Localizations.localeOf(context).languageCode;
    if (_language != language) {
      _language = language;
      _future = _load(language);
    }
  }

  Future<(DefenseDetail?, List<EnemyIndexEntry>)> _load(String language) async {
    if (widget.defenseOverride != null && widget.enemiesOverride != null) {
      return (widget.defenseOverride, widget.enemiesOverride!);
    }
    return (
      await DefenseRepository.find(
        widget.defenseId,
        ptBrPreview: PtBrOverlay.isPreview(language),
      ),
      await EnemyRepository.loadGame(
        widget.defenseId.startsWith('g1_') ? 'g1' : 'g2',
        language,
      ),
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final body = FutureBuilder<(DefenseDetail?, List<EnemyIndexEntry>)>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text('${snapshot.error}'));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final (defense, enemies) = snapshot.data!;
        if (defense == null || defense.variants.isEmpty) {
          return const Center(child: Text('Defense data unavailable'));
        }
        final language = Localizations.localeOf(context).languageCode;
        if (!_initialVariantApplied) {
          _initialVariantApplied = true;
          final requested = defense.variants.indexWhere(
            (v) => v.id == widget.initialVariantId,
          );
          if (requested >= 0) _variant = requested;
        }
        _variant = _variant.clamp(0, defense.variants.length - 1);
        final variant = defense.variants[_variant];
        final isG1 = widget.defenseId.startsWith('g1_');
        final selectedGroup =
            (_groupByVariant[_variant] ??
                    (widget.defenseOverride == null
                        ? LocalStorage.getInt(_groupKey(_variant))
                        : 0))
                .clamp(
                  0,
                  variant.groups.isEmpty ? 0 : variant.groups.length - 1,
                );
        _groupByVariant[_variant] = selectedGroup;
        final byId = {for (final enemy in enemies) enemy.id: enemy};
        return CustomScrollView(
          key: PageStorageKey('defense-detail-${widget.defenseId}'),
          controller: _scrollController,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      widget.defenseId == 'g2_mixr_defenses'
                          ? 'MIX.R'
                          : isG1 && defense.variants.length > 1
                          ? uiText(
                              language,
                              'Grounded 1 defenses',
                              'Defensas de Grounded 1',
                              'Оборона Grounded 1',
                              'Defesas de Grounded 1',
                            )
                          : variant.name.resolve(language),
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    if (defense.variants.length > 1) ...[
                      const SizedBox(height: 12),
                      Text(
                        uiText(
                          language,
                          'Select defense',
                          'Seleccionar defensa',
                          'Выбрать оборону',
                          'Selecionar defesa',
                        ),
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      if (isG1)
                        DropdownButtonFormField<int>(
                          key: ValueKey('g1-defense-$_variant'),
                          initialValue: _variant,
                          isExpanded: true,
                          items: [
                            for (var i = 0; i < defense.variants.length; i++)
                              DropdownMenuItem(
                                value: i,
                                child: Text(
                                  defense.variants[i].name.resolve(language),
                                ),
                              ),
                          ],
                          onChanged: (index) {
                            if (index == null) return;
                            setState(() {
                              _variant = index;
                              _section = 0;
                            });
                            if (widget.defenseOverride == null) {
                              LocalStorage.setInt(_variantKey, index);
                            }
                          },
                        )
                      else
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (
                              var index = 0;
                              index < defense.variants.length;
                              index++
                            )
                              ChoiceChip(
                                label: Text(
                                  defense.variants[index].name.resolve(
                                    language,
                                  ),
                                ),
                                selected: _variant == index,
                                onSelected: (_) {
                                  setState(() {
                                    _variant = index;
                                    _section = 0;
                                  });
                                  if (widget.defenseOverride == null) {
                                    LocalStorage.setInt(_variantKey, index);
                                  }
                                },
                              ),
                          ],
                        ),
                    ],
                    const SizedBox(height: 12),
                    if (isG1)
                      const Center(child: Icon(Icons.shield_outlined, size: 56))
                    else
                      AspectRatio(
                        aspectRatio: 16 / 9,
                        child: FallbackAssetImage.asset(
                          assetName: variant.image,
                          fallbackAssetName:
                              EntityAssetResolver.creatureCoverFallback,
                          fit: BoxFit.cover,
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      children: [
                        if (!isG1)
                          Chip(
                            label: Text(
                              '${_t(language, 'Attackers', 'Atacantes', 'Атакующие')}: ${variant.totalCreatures}',
                            ),
                          ),
                        if (variant.difficulty != null)
                          Chip(
                            label: Text(
                              _difficulty(variant.difficulty!, language),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () => isG1
                          ? Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    G1MapScreen(initialDefenseId: variant.id),
                              ),
                            )
                          : MapNavigation.open(
                              context,
                              MapOpenRequest(
                                target: MapTarget(
                                  MapTargetType.defense,
                                  variant.id,
                                ),
                                filter: MapFilter(
                                  type: MapTargetType.defense,
                                  targetId: variant.id,
                                ),
                                focus: MapFocus(
                                  preferredLayer: variant.location.layer,
                                ),
                              ),
                            ),
                      icon: const Icon(Icons.map_outlined),
                      label: Text(
                        _t(
                          language,
                          'Open location',
                          'Abrir ubicación',
                          'Открыть место',
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final (index, label) in [
                          (
                            0,
                            uiText(
                              language,
                              'Summary',
                              'Resumen',
                              'Обзор',
                              'Resumo',
                            ),
                          ),
                          (
                            1,
                            uiText(
                              language,
                              'Enemies',
                              'Enemigos',
                              'Враги',
                              'Inimigos',
                            ),
                          ),
                          if (variant.groups.isNotEmpty)
                            (
                              2,
                              uiText(
                                language,
                                'Groups',
                                'Grupos',
                                'Группы',
                                'Grupos',
                              ),
                            ),
                          if (!isG1)
                            (
                              3,
                              uiText(
                                language,
                                'Equipment',
                                'Equipo',
                                'Снаряжение',
                                'Equipamento',
                              ),
                            ),
                        ])
                          ChoiceChip(
                            label: Text(label),
                            selected: _section == index,
                            onSelected: (_) => setState(() => _section = index),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (_section == 0) ...[
                      if (isG1) ...[
                        if (variant.health != null)
                          Text(
                            '${uiText(language, 'Health', 'Salud', 'Здоровье', 'Vida')} · ${variant.health} HP',
                          ),
                        if (variant.hits != null)
                          Text(
                            '${uiText(language, 'Maximum hits', 'Impactos máximos', 'Максимум попаданий', 'Máximo de impactos')} · ${variant.hits}',
                          ),
                        if (variant.activation != null)
                          Text(
                            '${uiText(language, 'Progress condition', 'Condición de progreso', 'Условие прогресса', 'Condição de progresso')} · ${_conditionOperator(variant.activation!['operator'], language)} ${variant.activation!['value']}',
                          ),
                        Text(
                          uiText(
                            language,
                            'Approximate location and static schedule. Actual activation and timing may vary.',
                            'Ubicación aproximada y calendario estático. La activación y los tiempos reales pueden variar.',
                            'Приблизительное положение и статическое расписание. Активация и время могут меняться.',
                            'Local aproximado e programação estática. A ativação e os tempos reais podem variar.',
                          ),
                        ),
                      ] else ...[
                        Text(
                          uiText(
                            language,
                            'Identified attackers',
                            'Atacantes identificados',
                            'Опознанные противники',
                            'Atacantes identificados',
                          ),
                        ),
                        Text(
                          '${variant.attackers.fold<int>(0, (sum, a) => sum + a.count)} / ${variant.totalCreatures}',
                        ),
                      ],
                    ],
                    if (_section == 1)
                      for (final attacker in variant.attackers)
                        _DefenseAttackerCard(
                          creature: ScheduledCreature(
                            technicalId: attacker.technicalId,
                            publicId: attacker.publicId,
                            count: attacker.count,
                          ),
                          enemy: byId[attacker.publicId],
                          groups: isG1
                              ? const []
                              : _groupsFor(variant, attacker.publicId),
                        ),
                    if (_section == 2) ...[
                      Text(
                        uiText(
                          language,
                          'Source schedule groups; these are not official phases.',
                          'Grupos del calendario de la fuente; no son fases oficiales.',
                          'Группы расписания источника, это не официальные фазы.',
                          'Grupos da programação da fonte, não são fases oficiais.',
                        ),
                      ),
                      ScheduledGroupTimeline(
                        storageScope: '${widget.defenseId}:${variant.id}',
                        useScheduledTimes: isG1,
                        groups: variant.groups,
                        selected: selectedGroup,
                        language: language,
                        onSelected: (index) {
                          setState(() => _groupByVariant[_variant] = index);
                          if (widget.defenseOverride == null) {
                            LocalStorage.setInt(_groupKey(_variant), index);
                          }
                        },
                        childrenFor: (group) => [
                          if (isG1)
                            for (final (i, encounter)
                                in group.encounters.indexed)
                              _ScheduledEncounterView(
                                encounter: encounter,
                                index: i,
                                enemies: byId,
                                language: language,
                              )
                          else ...[
                            if (group.compositionStatus ==
                                'partial_source_anchors')
                              Text(
                                uiText(
                                  language,
                                  'Composition is incomplete in the source.',
                                  'La composición está incompleta en la fuente.',
                                  'Состав в источнике неполный.',
                                  'A composição está incompleta na fonte.',
                                ),
                              ),
                            for (final creature in group.creatures)
                              _DefenseAttackerCard(
                                creature: creature,
                                enemy: byId[creature.publicId],
                                groups: _groupsFor(variant, creature.publicId),
                              ),
                          ],
                        ],
                      ),
                    ],
                    if (_section == 3)
                      DefenseLoadoutSection(
                        key: ValueKey(variant.id),
                        loader:
                            widget.coverageLoaderOverride ??
                            loadDefenseCoverage,
                        displayOptions: widget.coverageOptionsOverride,
                        eventId: variant.id,
                        game: 'g2',
                        attackers: variant.attackers,
                        groups: variant.groups,
                        declared: variant.totalCreatures > 0
                            ? variant.totalCreatures
                            : null,
                        names: {
                          for (final entry in enemies) entry.id: entry.name,
                        },
                      ),
                    const SizedBox(height: 20),
                    if (isG1 &&
                        _section == 0 &&
                        variant.rewards.rawScience != null)
                      _RewardsCard(
                        rewards: variant.rewards,
                        language: language,
                      ),
                    if (isG1 && _section == 0 && variant.science != null)
                      Text(
                        '${uiText(language, 'Raw Science', 'Ciencia pura', 'Чистая наука', 'Ciência bruta')} · ${variant.science}',
                      ),
                    if (!isG1 && (_section == 0 || _section == 3))
                      _RewardsCard(
                        rewards: variant.rewards,
                        language: language,
                      ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
    if (widget.embedded) return body;
    return Scaffold(appBar: AppBar(), body: body);
  }

  String _conditionOperator(Object? op, String language) => switch (op) {
    'atLeast' => '≥',
    'greater' => '>',
    'equal' => '=',
    'less' => '<',
    'atMost' => '≤',
    'notEqual' => '≠',
    _ => uiText(
      language,
      'Unknown comparison',
      'Comparación desconocida',
      'Сравнение неизвестно',
      'Comparação desconhecida',
    ),
  };

  List<int> _groupsFor(DefenseVariant variant, String? publicId) => [
    if (publicId != null)
      for (final group in variant.groups)
        if (group.creatures.any((row) => row.publicId == publicId))
          group.displayOrdinal,
  ];

  String _difficulty(String raw, String language) {
    final normalized = raw
        .split('::')
        .last
        .toLowerCase()
        .replaceAll('_', '')
        .replaceAll(' ', '');
    if (normalized == 'veryhard') {
      return _t(language, 'Very hard', 'Muy difícil', 'Очень сложно');
    }
    if (normalized == 'hard') {
      return _t(language, 'Hard', 'Difícil', 'Сложно');
    }
    if (normalized == 'easy') {
      return uiText(language, 'Easy', 'Fácil', 'Легко', 'Fácil');
    }
    if (normalized == 'normal' || normalized == 'medium') {
      return uiText(language, 'Normal', 'Normal', 'Нормально', 'Normal');
    }
    return uiText(
      language,
      'Unknown',
      'Desconocido',
      'Неизвестно',
      'Desconhecido',
    );
  }

  String _t(String language, String en, String es, String ru) =>
      PtBrOverlay.surfacePresentation(
        'lib/screens/defense_detail_screen.dart',
        language,
        en,
        switch (language) {
          'es' => es,
          'ru' => ru,
          _ => en,
        },
      );
}

class _ScheduledEncounterView extends StatelessWidget {
  const _ScheduledEncounterView({
    required this.encounter,
    required this.index,
    required this.enemies,
    required this.language,
  });
  final ScheduledEncounter encounter;
  final int index;
  final Map<String, EnemyIndexEntry> enemies;
  final String language;

  String conditions(ScheduleConditions c) => [
    if (c.startActivated != null)
      '${uiText(language, 'Starts activated', 'Inicia activado', 'Активен в начале', 'Inicia ativado')} · ${c.startActivated! ? uiText(language, 'Yes', 'Sí', 'Да', 'Sim') : uiText(language, 'No', 'No', 'Нет', 'Não')}',
    if (c.minimumPlayers != null)
      '${uiText(language, 'Minimum players', 'Jugadores mínimos', 'Минимум игроков', 'Mínimo de jogadores')} · ${c.minimumPlayers}',
  ].join(' · ');

  @override
  Widget build(BuildContext context) => Card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            '${uiText(language, 'Encounter', 'Encuentro', 'Встреча', 'Encontro')} ${index + 1}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        if (conditions(encounter.conditions).isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(conditions(encounter.conditions)),
          ),
        for (final row in encounter.creatures)
          _DefenseAttackerCard(
            creature: row,
            enemy: enemies[row.publicId],
            groups: const [],
            conditionLabel: conditions(row.conditions),
          ),
      ],
    ),
  );
}

class _DefenseAttackerCard extends StatelessWidget {
  const _DefenseAttackerCard({
    required this.creature,
    required this.enemy,
    required this.groups,
    this.conditionLabel = '',
  });

  final String conditionLabel;
  final ScheduledCreature creature;
  final EnemyIndexEntry? enemy;
  final List<int> groups;

  @override
  Widget build(BuildContext context) {
    final language = Localizations.localeOf(context).languageCode;
    final asset = enemy == null
        ? EntityAssetResolver.creatureCardFallback
        : EntityAssetResolver.resolveEnemyIndex(
            enemy!,
            EntityAssetUsage.card,
          ).asset;
    return Card(
      child: ListTile(
        leading: FallbackAssetImage.asset(
          assetName: asset,
          fallbackAssetName: EntityAssetResolver.creatureCardFallback,
          width: 50,
          height: 64,
          fit: BoxFit.contain,
        ),
        title: Text(enemy?.name ?? _unknown(language)),
        subtitle: Text(
          conditionLabel.isNotEmpty
              ? conditionLabel
              : groups.isNotEmpty
              ? '${_groupsLabel(language)}: ${groups.join(', ')}'
              : '',
        ),
        trailing: creature.count > 0 ? Text('×${creature.count}') : null,
        onTap: enemy == null
            ? null
            : () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => EnemyDetailScreen(summary: enemy!),
                ),
              ),
      ),
    );
  }

  String _unknown(String language) => uiText(
    language,
    'Unidentified creature',
    'Criatura sin identificar',
    'Неопознанное существо',
    'Criatura não identificada',
  );
  String _groupsLabel(String language) =>
      uiText(language, 'Groups', 'Grupos', 'Группы', 'Grupos');
}

class _RewardsCard extends StatelessWidget {
  const _RewardsCard({required this.rewards, required this.language});
  final DefenseRewards rewards;
  final String language;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _t('Rewards', 'Recompensas', 'Награды'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          if (rewards.rawScience != null)
            ListTile(
              leading: Image.asset(
                UiMapper.rewardIcon('raw_science'),
                key: const ValueKey('raw-science-reward-icon'),
                width: 34,
                height: 34,
                fit: BoxFit.contain,
              ),
              title: Text(
                '${rewards.rawScience} ${_t('Raw Science', 'Ciencia pura', 'Чистая наука')}',
              ),
            ),
          for (final item in rewards.equipment)
            ListTile(
              title: NativeItemLabel(
                game: 'g2',
                language: language,
                itemId: item.id,
                fallback: _rewardName(item.id),
              ),
            ),
          for (final item in rewards.recipes)
            ListTile(
              leading: const Icon(Icons.menu_book_outlined),
              title: Text(
                '${_t('Recipe', 'Receta', 'Рецепт')}: ${_rewardName(item.id)}',
              ),
            ),
          for (final mutation in rewards.mutationProgress)
            ListTile(
              leading: const Icon(Icons.pets_outlined),
              title: Text(
                mutation.id == 'guard_dog'
                    ? uiText(
                        language,
                        'Guard Dog',
                        'Perro guardián',
                        'Сторожевой пёс',
                        'Cão de Guarda',
                      )
                    : uiText(
                        language,
                        'Unknown mutation',
                        'Mutación desconocida',
                        'Неизвестная мутация',
                        'Mutação desconhecida',
                      ),
              ),
              subtitle: mutation.amount == null
                  ? Text(
                      _t(
                        'Progress not quantified by the source',
                        'Progreso no cuantificado por la fuente',
                        'Прогресс не указан источником',
                      ),
                    )
                  : Text('${mutation.amount}'),
            ),
        ],
      ),
    ),
  );

  String _t(String en, String es, String ru) => PtBrOverlay.surfacePresentation(
    'lib/screens/defense_detail_screen.dart',
    language,
    en,
    switch (language) {
      'es' => es,
      'ru' => ru,
      _ => en,
    },
  );

  String _rewardName(String id) => switch (id) {
    'EarwigSicklesUnique' => _t(
      'Ice Sickles',
      'Hoces de hielo',
      'Ледяные серпы',
    ),
    _ => _t('Special reward', 'Recompensa especial', 'Особая награда'),
  };
}
