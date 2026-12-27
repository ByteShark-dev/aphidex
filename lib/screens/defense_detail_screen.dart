import '../data/defense_presentation.dart';
import 'equipment_library_screen.dart';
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
  int _players = 1;
  DefensePresentation _presentation = DefensePresentation({});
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
    _presentation = await DefensePresentation.load();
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
        final summary = _presentation.summary(variant.id);
        final scenarios = (summary?['scenarios'] as List? ?? const [])
            .cast<Map>();
        final scenario = scenarios
            .where((s) => s['players'] == _players)
            .firstOrNull;
        final isJava = variant.id == 'g1_javamatic';
        final isCoaltana = variant.id == 'g1_coaltana';
        final attackerIds = <String>{
          for (final group in variant.groups)
            for (final encounter in group.encounters)
              if ((encounter.conditions.minimumPlayers ?? 1) <= _players)
                for (final row in encounter.creatures)
                  if (row.publicId != null &&
                      (row.conditions.minimumPlayers ?? 1) <= _players)
                    row.publicId!,
          if (variant.groups.every((g) => g.encounters.isEmpty))
            for (final attacker in variant.attackers)
              if (attacker.publicId != null) attacker.publicId!,
        };
        final photo = isG1
            ? isJava
                  ? 'assets/g1/creatures/photos/JavaMatic_Cable_Defense.webp'
                  : isCoaltana
                  ? 'assets/g1/creatures/photos/Spicy_Coaltana_Defense.webp'
                  : variant.id.startsWith('g1_super_')
                  ? ''
                  : 'assets/g1/creatures/photos/MIXR_Defenses_G1.webp'
            : variant.image;
        final hasRewards =
            variant.rewards.rawScience != null ||
            variant.rewards.equipment.isNotEmpty ||
            variant.rewards.recipes.isNotEmpty ||
            variant.rewards.mutationProgress.isNotEmpty;
        final sections = [
          uiText(language, 'Summary', 'Resumen', 'Обзор', 'Resumo'),
          uiText(language, 'Enemies', 'Enemigos', 'Враги', 'Inimigos'),
          if (variant.groups.isNotEmpty)
            uiText(language, 'Groups', 'Grupos', 'Группы', 'Grupos'),
          if (hasRewards || !isG1)
            uiText(
              language,
              'Equipment and rewards',
              'Equipo y recompensas',
              'Снаряжение и награды',
              'Equipamento e recompensas',
            ),
        ];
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
                      defense.variants.length > 1
                          ? widget.defenseId == 'g1_super_mixr_defenses'
                                ? 'SUPER MIX.R'
                                : widget.defenseId == 'g1_defenses'
                                ? uiText(
                                    language,
                                    'Grounded 1 defenses',
                                    'Defensas de Grounded 1',
                                    'Оборона Grounded 1',
                                    'Defesas de Grounded 1',
                                  )
                                : 'MIX.R'
                          : variant.name.resolve(language),
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    if (defense.variants.length > 1) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<int>(
                        key: ValueKey('defense-variant-$_variant'),
                        initialValue: _variant,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: uiText(
                            language,
                            'Select defense',
                            'Seleccionar defensa',
                            'Выбрать оборону',
                            'Selecionar defesa',
                          ),
                        ),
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
                            _players = 1;
                          });
                          if (widget.defenseOverride == null) {
                            LocalStorage.setInt(_variantKey, index);
                          }
                        },
                      ),
                    ],
                    const SizedBox(height: 12),
                    if (photo.isNotEmpty)
                      AspectRatio(
                        aspectRatio: 16 / 9,
                        child: FallbackAssetImage.asset(
                          assetName: photo,
                          fallbackAssetName:
                              EntityAssetResolver.creatureCoverFallback,
                          fit: BoxFit.cover,
                          borderRadius: BorderRadius.circular(16),
                        ),
                      )
                    else
                      const Center(
                        child: Icon(Icons.shield_outlined, size: 56),
                      ),
                    if (isG1 && !isJava && !isCoaltana && photo.isNotEmpty)
                      Text(
                        uiText(
                          language,
                          'Reference image',
                          'Imagen de referencia',
                          'Пример изображения',
                          'Imagem de referência',
                        ),
                      ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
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
                        uiText(
                          language,
                          'Open location',
                          'Abrir ubicación',
                          'Открыть место',
                          'Abrir localização',
                        ),
                      ),
                    ),
                    if (isJava)
                      DropdownButtonFormField<int>(
                        key: const ValueKey('javamatic-players'),
                        initialValue: _players,
                        decoration: InputDecoration(
                          labelText: uiText(
                            language,
                            'Players',
                            'Jugadores',
                            'Игроки',
                            'Jogadores',
                          ),
                        ),
                        items: [
                          for (var n = 1; n <= 4; n++)
                            DropdownMenuItem(value: n, child: Text('$n')),
                        ],
                        onChanged: (n) {
                          if (n != null) {
                            setState(() {
                              _players = n;
                              _groupByVariant[_variant] = 0;
                            });
                          }
                        },
                      ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final (index, label) in sections.indexed)
                          ChoiceChip(
                            label: Text(label),
                            selected: _section == index,
                            onSelected: (_) => setState(() => _section = index),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (_section == 0) ...[
                      if (summary?['maxKnownTier'] is num)
                        Text(
                          "${uiText(language, 'Maximum known tier', 'Tier máximo conocido', 'Максимальный известный уровень', 'Tier máximo conhecido')} · ${summary!['maxKnownTier']}",
                        ),
                      if (scenario != null) ...[
                        Text(
                          "${uiText(language, 'Configured attackers', 'Atacantes configurados', 'Запланированные противники', 'Atacantes configurados')} · ${scenario['configuredCount']}",
                        ),
                        Text(
                          "${uiText(language, 'Aphidex difficulty estimate', 'Dificultad estimada por Aphidex', 'Оценка сложности Aphidex', 'Dificuldade estimada pelo Aphidex')} · ${_difficulty(DefensePresentation.estimate(tier: scenario['maxKnownScheduledTier'] as int, weightedTotal: scenario['weightedTotal'] as num, weightedPeak60s: scenario['weightedPeak60s'] as num), language)}${scenario['minimumEstimate'] == true ? ' · ${uiText(language, 'Minimum estimate', 'Estimación mínima', 'Минимальная оценка', 'Estimativa mínima')}' : ''}",
                        ),
                      ],
                      if (variant.difficulty != null)
                        Text(
                          "${uiText(language, 'Official difficulty', 'Dificultad oficial', 'Официальная сложность', 'Dificuldade oficial')} · ${_difficulty(variant.difficulty!, language)}",
                        ),
                      if (variant.health != null)
                        Text('HP · ${variant.health}'),
                      if (isJava && _presentation.javaCableHits != null)
                        Text(
                          uiText(
                            language,
                            'Three cables · ${_presentation.javaCableHits} hits each',
                            'Tres cables · ${_presentation.javaCableHits} impactos cada uno',
                            'Три кабеля · по ${_presentation.javaCableHits} попаданий',
                            'Três cabos · ${_presentation.javaCableHits} impactos cada',
                          ),
                        ),
                      if (isCoaltana &&
                          _presentation.coaltanaChargeSeconds != null)
                        Text(
                          uiText(
                            language,
                            'Estimated duration · ${DefensePresentation.time(_presentation.coaltanaChargeSeconds!)} with uninterrupted charge',
                            'Duración estimada · ${DefensePresentation.time(_presentation.coaltanaChargeSeconds!)} con carga ininterrumpida',
                            'Оценка длительности · ${DefensePresentation.time(_presentation.coaltanaChargeSeconds!)} при непрерывной зарядке',
                            'Duração estimada · ${DefensePresentation.time(_presentation.coaltanaChargeSeconds!)} com carga contínua',
                          ),
                        ),
                      if (summary?['lastScheduledGroupSeconds'] is num) ...[
                        Text(
                          "${uiText(language, 'Last scheduled group', 'Último grupo programado', 'Последняя группа по расписанию', 'Último grupo programado')} · ${DefensePresentation.time(summary!['lastScheduledGroupSeconds'] as num)}",
                        ),
                        if (!isCoaltana)
                          Text(
                            uiText(
                              language,
                              'Total duration unconfirmed',
                              'Duración total sin confirmar',
                              'Общая длительность не подтверждена',
                              'Duração total não confirmada',
                            ),
                          ),
                      ],
                      const SizedBox(height: 10),
                      Text(
                        uiText(
                          language,
                          'Identified attackers',
                          'Atacantes identificados',
                          'Опознанные противники',
                          'Atacantes identificados',
                        ),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      for (final id in attackerIds)
                        _DefenseAttackerCard(
                          creature: ScheduledCreature(
                            technicalId: '',
                            publicId: id,
                            count: 0,
                          ),
                          enemy: byId[id],
                          groups: const [],
                          tier:
                              (summary?['knownAttackerTier'] as Map?)?[id]
                                  as int?,
                        ),
                      if (hasRewards)
                        _RewardsCard(
                          rewards: variant.rewards,
                          language: language,
                          game: isG1 ? 'g1' : 'g2',
                        ),
                      if (isCoaltana &&
                          _presentation.coaltanaChargeSeconds != null)
                        Text(
                          uiText(
                            language,
                            'The associated quest awards 850 Raw Science when its objective is completed.',
                            'La misión asociada otorga 850 de ciencia pura al completar su objetivo.',
                            'Связанное задание даёт 850 чистой науки за выполнение цели.',
                            'A missão associada concede 850 de ciência bruta ao concluir o objetivo.',
                          ),
                        ),
                    ],
                    if (_section == 1)
                      for (final id in attackerIds)
                        _DefenseAttackerCard(
                          creature: ScheduledCreature(
                            technicalId: '',
                            publicId: id,
                            count: 0,
                          ),
                          enemy: byId[id],
                          groups: _groupsFor(variant, id),
                          tier:
                              (summary?['knownAttackerTier'] as Map?)?[id]
                                  as int?,
                        ),
                    if (_section == 2 && variant.groups.isNotEmpty)
                      Text(
                        uiText(
                          language,
                          'Source schedule groups; these are not official phases.',
                          'Grupos del calendario de la fuente; no son fases oficiales.',
                          'Группы расписания источника, это не официальные фазы.',
                          'Grupos da programação da fonte, não são fases oficiais.',
                        ),
                      ),
                    if (_section == 2 && variant.groups.isNotEmpty)
                      ScheduledGroupTimeline(
                        storageScope:
                            '${widget.defenseId}:${variant.id}:$_players',
                        useScheduledTimes: true,
                        groups: variant.groups,
                        selected: selectedGroup,
                        language: language,
                        onSelected: (index) =>
                            setState(() => _groupByVariant[_variant] = index),
                        childrenFor: (group) => [
                          if (group.encounters.isNotEmpty)
                            for (final (i, encounter)
                                in group.encounters.indexed)
                              if ((encounter.conditions.minimumPlayers ?? 1) <=
                                  _players)
                                _ScheduledEncounterView(
                                  encounter: encounter,
                                  index: i,
                                  enemies: byId,
                                  language: language,
                                  players: _players,
                                )
                              else ...[
                                if (group.compositionStatus ==
                                    'partial_source_anchors')
                                  Text(
                                    uiText(
                                      language,
                                      'Composition incomplete',
                                      'Composición incompleta',
                                      'Состав неполный',
                                      'Composição incompleta',
                                    ),
                                  ),
                                for (final row in group.creatures)
                                  _DefenseAttackerCard(
                                    creature: row,
                                    enemy: byId[row.publicId],
                                    groups: const [],
                                  ),
                              ],
                        ],
                      ),
                    if (_section == (variant.groups.isEmpty ? 2 : 3)) ...[
                      if (hasRewards)
                        _RewardsCard(
                          rewards: variant.rewards,
                          language: language,
                          game: isG1 ? 'g1' : 'g2',
                        ),
                      if (!isG1)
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
                    ],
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
    if (normalized == 'medium') {
      return uiText(language, 'Medium', 'Media', 'Средне', 'Média');
    }
    if (normalized == 'normal') {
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
    required this.players,
  });
  final ScheduledEncounter encounter;
  final int index;
  final Map<String, EnemyIndexEntry> enemies;
  final String language;
  final int players;

  String conditions(ScheduleConditions c) => [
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
          if ((row.conditions.minimumPlayers ?? 1) <= players)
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
    this.tier,
  });

  final String conditionLabel;
  final int? tier;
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
              : tier == null
              ? ''
              : '${uiText(language, 'Tier', 'Tier', 'Уровень', 'Tier')} $tier',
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
  const _RewardsCard({
    required this.rewards,
    required this.language,
    required this.game,
  });
  final DefenseRewards rewards;
  final String language;
  final String game;

  void _open(BuildContext context, String id) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => game == 'g1'
            ? G1EquipmentLibraryScreen(initialItemId: id)
            : EquipmentLibraryScreen(initialEquipmentId: id),
      ),
    );
  }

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
                game: game,
                language: language,
                itemId: item.id,
                fallback: _rewardName(item.id),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _open(context, item.id),
            ),
          for (final item in rewards.recipes)
            ListTile(
              leading: const Icon(Icons.menu_book_outlined),
              title: Row(
                children: [
                  Text('${uiText(language, 'Recipe', 'Receta', 'Рецепт', 'Receita')}: '),
                  Expanded(
                    child: NativeItemLabel(
                      game: game,
                      language: language,
                      itemId: item.id,
                      fallback: _rewardName(item.id),
                      size: 24,
                    ),
                  ),
                ],
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _open(context, item.id),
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
    'KatanaSpicy' => uiText(
      language,
      'Spicy Coaltana',
      'Brasatana picante',
      'Острая угольная катана',
      'Carvana Picante',
    ),
    _ => _t('Special reward', 'Recompensa especial', 'Особая награда'),
  };
}
