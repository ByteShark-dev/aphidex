import '../i18n/pt_br_overlay.dart';
import '../i18n/pt_br_preview_values.dart';
import 'package:flutter/material.dart';
import 'global_damage_reduction.dart';

import '../models/enemy.dart';
import '../models/catalog_entry_kind.dart';
import '../data/weapon_presentation.dart';
import '../data/ui_mapper.dart';
import '../data/content_repositories.dart';
import '../models/combat_recommendation.dart';
import 'subject_v_artwork.dart';
import 'g1_ng_weapon_artwork.dart';
import '../data/search_text.dart';
import '../data/weapon_route_eligibility.dart';
import '../controllers/combat_recommendation_preferences_controller.dart';
import '../i18n/ui_text.dart';
import '../screens/owned_armor_screen.dart';
import '../models/creature_combat_context.dart';
import '../services/weapon_recommendations_v2.dart';
import '../services/g2_variant_profile.dart';
import '../services/weapon_affinity_recommendations.dart';
import '../services/weapon_simulation_recommendations.dart';

class WeaponRecommendationsSection extends StatefulWidget {
  const WeaponRecommendationsSection({
    super.key,
    required this.enemy,
    this.combatContext,
    this.contextLabel,
  });
  final Enemy enemy;
  final CreatureCombatContext? combatContext;
  final String? contextLabel;

  @override
  State<WeaponRecommendationsSection> createState() =>
      _WeaponRecommendationsSectionState();
}

class _UnderwaterNotice extends StatelessWidget {
  const _UnderwaterNotice({required this.language});
  final String language;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(uiText(language, 'Underwater combat', 'Combate submarino',
          'Подводный бой', 'Combate subaquático')),
      Text(uiText(language, 'Weapon choices are limited underwater.',
          'Hay menos opciones de armas bajo el agua.',
          'Под водой выбор оружия ограничен.',
          'As opções de armas são limitadas debaixo d’água.')),
    ],
  );
}

class _WeaponRecommendationsSectionState
    extends State<WeaponRecommendationsSection> {
  late Future<(WeaponOptions, Map<String, dynamic>)> _data;
  WeaponRecommendationMode _mode = WeaponRecommendationMode.base;
  List<WeaponChoice> _profiles = [];
  int _ng = 0;
  int? _selectedTier;
  bool _expanded = false;
  bool _perfect = false;
  final _preferences = CombatRecommendationPreferencesController.instance
    ..load();
  String? _mediumChoice;
  String? _resultKey;
  Future<List<WeaponEstimate>>? _results;

  bool get unresolvedContext => widget.combatContext?.isVariant ?? false;
  String get contextIdentity =>
      widget.combatContext?.identity ??
      '${widget.enemy.game}:${widget.enemy.id}';

  void _load() {
    final game = widget.enemy.game;
    _profiles = WeaponRecommendationRepository.profiles(game);
    _data = Future.wait<dynamic>([
      WeaponRecommendationRepository.options(game),
      if (unresolvedContext)
        WeaponSimulationRepository.variant(
          game,
          widget.enemy.id,
          encounterId: widget.combatContext?.encounter?.id,
          infusionId: widget.combatContext?.infusion?.id,
        )
      else
        WeaponSimulationRepository.encounter(
          game,
          widget.enemy.id,
          _mediumChoice,
        ),
    ]).then((v) => (v[0] as WeaponOptions, v[1] as Map<String, dynamic>));
  }

  @override
  void didUpdateWidget(covariant WeaponRecommendationsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enemy.id != widget.enemy.id ||
        oldWidget.enemy.game != widget.enemy.game ||
        oldWidget.combatContext?.identity != widget.combatContext?.identity) {
      _mediumChoice = null;
      _selectedTier = null;
      _resultKey = null;
      _results = null;
      if (oldWidget.enemy.game != widget.enemy.game) {
        _mode = WeaponRecommendationMode.base;
        _ng = 0;
      }
      if (_expanded) {
        _load();
      }
    }
  }

  String _t(String en, String es, String ru) => PtBrOverlay.surfacePresentation(
    'lib/widgets/weapon_recommendations_section_v2.dart',
    Localizations.localeOf(context).languageCode,
    en,
    switch (Localizations.localeOf(context).languageCode) {
      'es' => es,
      'ru' => ru,
      _ => en,
    },
  );

  String _ui(String en, String es, String ru, String pt) =>
      uiText(Localizations.localeOf(context).languageCode, en, es, ru, pt);

  String get _language => Localizations.localeOf(context).languageCode;
  String _ammo(WeaponOptions options, String id) =>
      WeaponPresentation.item(options.game, id, _language);

  Widget _resultGroups(
    List<WeaponEstimate> results,
    WeaponOptions options,
    Map<String, dynamic> encounter,
  ) {
    final tiers = results.map((r) => r.tier).toSet().toList()..sort();
    final selected = tiers.contains(_selectedTier) ? _selectedTier : null;
    final top = results.where((r) => r.tier <= widget.enemy.tier).toList();
    final visible = selected == null
        ? (top.isEmpty ? results : top)
        : results.where((r) => r.tier == selected).toList();
    final groups = <String, List<WeaponEstimate>>{};
    for (final result in visible) {
      groups.putIfAbsent(result.weapon, () => []).add(result);
    }
    final tierLanguage = _language;
    final bestTime = visible
        .where((r) => r.robust && r.slowest != null && r.group != 'unmodeled')
        .fold<double?>(null, (best, r) =>
            best == null || r.slowest! < best ? r.slowest : best);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (tiers.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              ChoiceChip(
                label: Text(_ui('Top', 'Principales', 'Лучшие', 'Principais')),
                selected: selected == null,
                onSelected: (_) => setState(() => _selectedTier = null),
              ),
              for (final tier in tiers) ...[
                const SizedBox(width: 6),
                ChoiceChip(
                  avatar: Image.asset(UiMapper.tierIcon(tier: tier, isBoss: false, game: options.game),
                    width: 22, height: 22, cacheWidth: 44, cacheHeight: 44,
                    errorBuilder: (_, _, _) => const Icon(Icons.layers_outlined, size: 20)),
                  label: Text('Tier $tier'),
                  selected: selected == tier,
                  onSelected: (_) => setState(() => _selectedTier = tier),
                ),
              ],
            ]),
          ),
        ValueListenableBuilder<int>(
          valueListenable: _preferences.weaponRecommendationCount,
          builder: (context, count, _) => Row(children: [
            Expanded(child: Text(uiText(tierLanguage, 'Showing up to $count weapons', 'Hasta $count armas',
              'До $count единиц оружия', 'Até $count armas'))),
            DropdownButton<int>(
              value: count,
              items: [for (var i = 3; i <= 8; i++)
                DropdownMenuItem(value: i, child: Text('$i'))],
              onChanged: (value) { if (value != null) _preferences.setCount(value); },
            ),
          ]),
        ),
        for (final group in groups.entries.take(_preferences.weaponRecommendationCount.value))
          Card(
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: _estimateColor(group.value.first, bestTime).withValues(alpha: .8)),
            ),
            child: group.value.length == 1
                ? Semantics(
                    button: true,
                    label: '${_name(options, group.key)} · ${_ui('Estimate details', 'Detalles de estimación', 'Детали оценки', 'Detalhes da estimativa')}',
                    child: InkWell(
                      onTap: () => _details(options, encounter, group.value.first),
                      child: _estimateRow(options, group.key, group.value.first, bestTime),
                    ),
                  )
                : ExpansionTile(
                    leading: _WeaponThumbnail(game: options.game, id: group.key),
                    title: Text(_name(options, group.key), style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text('${_ui('Configurations', 'Configuraciones', 'Конфигурации', 'Configurações')} · ${group.value.length}'),
                    children: [
                      for (final result in group.value)
                        ListTile(
                          title: _EstimatePresentation(result: result, options: options, language: _language, bestTime: bestTime),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _details(options, encounter, result),
                        ),
                    ],
                  ),
          ),
      ],
    );
  }

  Widget _estimateRow(WeaponOptions options, String id, WeaponEstimate result, double? bestTime) =>
      Padding(
        padding: const EdgeInsets.all(10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _WeaponThumbnail(game: options.game, id: id),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_name(options, id), style: const TextStyle(fontWeight: FontWeight.w800)),
            _EstimatePresentation(result: result, options: options, language: _language, bestTime: bestTime),
          ])),
          const Icon(Icons.chevron_right),
        ]),
      );

  String _name(WeaponOptions options, String id) =>
      _weaponName(options, id, _language);

  void _details(
    WeaponOptions options,
    Map<String, dynamic> encounter,
    WeaponEstimate r,
  ) {
    final medium = encounter['medium'] as String;
    final analysis =
        options.game == 'g1' &&
            _ng >= 4 &&
            options.weapons[r.weapon]?.infused == true
        ? runInfusedAnalysis((
            encounter: encounter,
            options: options,
            reference: r,
            medium: medium,
            ng: _ng,
          ))
        : null;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_name(options, r.weapon)),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${_t('Weapon tier', 'Tier del arma', 'Уровень оружия')} · T${r.tier}',
              ),
              if (r.ammo.isNotEmpty)
                Text(
                  '${_t('Ammunition', 'Munición', 'Боеприпасы')} · ${_ammo(options, r.ammo)}'
                  '${options.ammoTiers[r.ammo] == null ? '' : ' · T${options.ammoTiers[r.ammo]}'}',
                ),
              Text(
                '${_t('Forge', 'Forja', 'Улучшение')} +${r.level} · ${WeaponPresentation.upgrade(r.flavor, _language)}',
              ),
              Text(
                '${_t('Attack', 'Ataque', 'Атака')} · ${WeaponPresentation.mode(r.attackMode, _language)}',
              ),
              Text(
                WeaponPresentation.routeFor(
                  r.attackRoute,
                  _language,
                  options.weapons[r.weapon]
                          ?.routes(medium)
                          .map((row) => row['attack_route'] as String) ??
                      const <String>[],
                ),
              ),
              if (r.rolls.isNotEmpty)
                Text(
                  r.rolls
                      .map((v) => WeaponPresentation.roll(v, _language))
                      .join(' · '),
                ),
              if (r.group == 'conditional')
                Text(
                  _t(
                    'Conditional configuration',
                    'Configuración condicional',
                    'Условная конфигурация',
                  ),
                ),
              if (r.group == 'unmodeled')
                Text(
                  _ui('No estimate for this configuration.', 'Sin estimación para esta configuración.', 'Нет оценки для этой конфигурации.', 'Sem estimativa para esta configuração.'),
                ),
              if (analysis != null)
                FutureBuilder<InfusedAnalysis>(
                  future: analysis,
                  builder: (context, snapshot) {
                    if (!snapshot.hasData) {
                      return const LinearProgressIndicator();
                    }
                    final result = snapshot.data!;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (result.grade != null)
                          Text(
                            '${_t('Relative infused grade', 'Categoría relativa infusionada', 'Относительная категория')} · ${result.grade}',
                          ),
                        if (result.examples.isNotEmpty)
                          Text(
                            _t(
                              'Hypothetical distinct-family effects · coexistence unverified',
                              'Efectos hipotéticos de familias distintas · coexistencia sin verificar',
                              'Гипотетические эффекты разных групп · совместимость не проверена',
                            ),
                          ),
                        for (final example in result.examples)
                          Text(
                            '${example.rolls.map((v) => WeaponPresentation.roll(v, _language)).join(' + ')} · ${example.slowest?.toStringAsFixed(1) ?? '—'} s',
                          ),
                      ],
                    );
                  },
                ),
              const SizedBox(height: 12),
              Text(
                r.group == 'unmodeled'
                    ? _t(
                        'No supported calculation',
                        'Sin cálculo respaldado',
                        'Нет подтверждённого расчёта',
                      )
                    : '${_t('Winning scenarios', 'Escenarios con victoria', 'Сценарии с победой')} · ${r.wins}/${r.cases}',
              ),
              Text(
                _t(
                  'Experimental model. Times estimate defeat across simulated scenarios. Counts are scenarios won, not probabilities. Timing and behavior contain assumptions.',
                  'Modelo experimental. El tiempo estima la derrota en escenarios simulados. Los recuentos indican escenarios con victoria. La cadencia y el comportamiento incluyen hipótesis.',
                  'Экспериментальная модель. Время, поведение и улучшения содержат допущения. Числа не являются вероятностями.',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(_t('Close', 'Cerrar', 'Закрыть')),
          ),
        ],
      ),
    );
  }

  Map<String, List<WeaponChoice>> _groupProfiles(List<WeaponChoice> profiles) {
    final groups = <String, List<WeaponChoice>>{};
    for (final profile in profiles) {
      groups.putIfAbsent(profile.weapon, () => []).add(profile);
    }
    return groups;
  }

  Future<void> _edit(WeaponOptions options, [WeaponChoice? previous]) async {
    final choice = await showModalBottomSheet<WeaponChoice>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _WeaponEditor(
        options: practicalWeaponOptions(options),
        ng: _ng,
        previous: previous,
        name: (id) => _name(options, id),
      ),
    );
    if (choice == null || !mounted) return;
    final updated = [..._profiles];
    final index = updated.indexWhere((p) => p.instanceId == choice.instanceId);
    if (index < 0) {
      updated.add(choice);
    } else {
      updated[index] = choice;
    }
    await WeaponRecommendationRepository.save(widget.enemy.game, updated);
    if (mounted) setState(() => _profiles = updated);
  }

  Future<void> _remove(WeaponChoice choice) async {
    final updated = _profiles
        .where((p) => p.instanceId != choice.instanceId)
        .toList();
    await WeaponRecommendationRepository.save(widget.enemy.game, updated);
    if (mounted) setState(() => _profiles = updated);
  }

  Widget _loadingRecommendations() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (widget.contextLabel?.trim().isNotEmpty == true)
        Text('${_ui('Selected context', 'Contexto seleccionado', 'Выбранный контекст', 'Contexto selecionado')} · ${widget.contextLabel}'),
      const LinearProgressIndicator(),
    ],
  );

  Widget _noRecommendations() => Card(child: ListTile(
    title: Text(_ui('Weapon recommendations', 'Recomendaciones de armas',
      'Рекомендации оружия', 'Recomendações de armas')),
    subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (widget.contextLabel?.trim().isNotEmpty == true)
        Text('${_ui('Selected context', 'Contexto seleccionado', 'Выбранный контекст', 'Contexto selecionado')} · ${widget.contextLabel}'),
      Text(_ui('No recommendations for this encounter.',
        'No hay recomendaciones para este encuentro.',
        'Для этой встречи нет рекомендаций.', 'Não há recomendações para este encontro.')),
    ]),
  ));

  @override
  Widget build(BuildContext context) {
    if (!widget.enemy.isKillable || widget.enemy.hideHealth ||
        widget.enemy.collectionGroup == 'buggy' || widget.enemy.buggyProfile != null ||
        widget.enemy.entryKind != CatalogEntryKind.creature) {
      return const SizedBox.shrink();
    }
    if (!_expanded) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              _t(
                'Weapon recommendations',
                'Recomendaciones de armas',
                'Рекомендации оружия',
              ),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            trailing: const Icon(Icons.expand_more),
            onTap: () => setState(() {
              _expanded = true;
              _load();
            }),
          ),
        ),
      );
    }
    return FutureBuilder<(WeaponOptions, Map<String, dynamic>)>(
      key: ValueKey(contextIdentity),
      future: _data,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return _loadingRecommendations();
        }
        if (snapshot.hasError || !snapshot.hasData) {
          return Text(
            _t(
              'Recommendation data unavailable.',
              'Datos de recomendación no disponibles.',
              'Данные рекомендаций недоступны.',
            ),
          );
        }
        final (options, encounter) = snapshot.data!;
        final medium = encounter['medium'] as String? ?? 'unknown';
        if (unresolvedContext && encounter['variantModelVerified'] != true) {
          final profile = encounter['sourceVariant'];
          final affinityMedium = encounter['affinityMedium'] as String?;
          if (profile is G2VariantProfile && affinityMedium != null) {
            return _AffinityPanel(
              key: ValueKey('$contextIdentity:$_mode:${_profiles.length}'),
              options: options, profile: profile, medium: affinityMedium,
              mode: _mode, profiles: _profiles, onMode: (mode) => setState(() => _mode = mode),
              onEdit: () => _edit(options),
              onEditChoice: (choice) => _edit(options, choice),
              onRemove: _remove, language: _language, contextLabel: widget.contextLabel,
              name: (id) => _name(options, id),
            );
          }
          return _noRecommendations();
        }
        if (options.game == 'g2' && medium == 'unknown' && encounter['contextRequired'] != true) {
          return _noRecommendations();
        }
        final key =
            '$contextIdentity:$medium:${encounter['modelId']}:$_mode:$_ng:$_perfect:'
            '${_profiles.map((p) => p.toJson().toString()).join('|')}';
        final canSimulateContext =
            !unresolvedContext || encounter['variantModelVerified'] == true;
        if (_expanded &&
            canSimulateContext &&
            medium != 'unknown' &&
            key != _resultKey) {
          _resultKey = key;
          _results = runWeaponSimulation((
            encounter: encounter,
            options: options,
            mode: _mode,
            medium: medium,
            ng: _ng,
            profiles: List.of(_profiles),
            perfect: _perfect,
          ));
        }
        return FutureBuilder<List<WeaponEstimate>>(
          key: ValueKey('results:$contextIdentity'),
          future: _expanded && canSimulateContext && medium != 'unknown'
              ? _results
              : null,
          builder: (context, resultSnapshot) {
            if (canSimulateContext && medium != 'unknown' &&
                resultSnapshot.connectionState != ConnectionState.done) {
              return _loadingRecommendations();
            }
            final results =
                resultSnapshot.connectionState == ConnectionState.done
                ? resultSnapshot.data ?? const <WeaponEstimate>[]
                : const <WeaponEstimate>[];
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        _t(
                          'Weapon recommendations',
                          'Recomendaciones de armas',
                          'Рекомендации оружия',
                        ),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      trailing: Icon(
                        _expanded ? Icons.expand_less : Icons.expand_more,
                      ),
                      onTap: () => setState(() => _expanded = !_expanded),
                    ),
                    if (_expanded) ...[
                      if (resultSnapshot.connectionState ==
                          ConnectionState.waiting)
                        const LinearProgressIndicator(),
                      if (resultSnapshot.hasError)
                        Text(
                          _t(
                            'Simulation unavailable.',
                            'Simulación no disponible.',
                            'Расчёт недоступен.',
                          ),
                        ),
                      if (encounter['availableMedia'] is List)
                        for (final m in encounter['availableMedia'] as List)
                          ChoiceChip(
                            label: Text(
                              m == 'underwater'
                                  ? _t('Underwater', 'Submarino', 'Под водой')
                                  : _t(
                                      'Surface',
                                      'Superficie',
                                      'На поверхности',
                                    ),
                            ),
                            selected: _mediumChoice == m,
                            onSelected: (_) => setState(() {
                              _mediumChoice = m as String;
                              _resultKey = null;
                              _load();
                            }),
                          ),
                      if (_mediumChoice != null && !unresolvedContext)
                        TextButton(
                          onPressed: () => setState(() {
                            _mediumChoice = null;
                            _resultKey = null;
                            _load();
                          }),
                          child: Text(
                            _t(
                              'Change combat context',
                              'Cambiar contexto de combate',
                              'Сменить среду боя',
                            ),
                          ),
                        ),
                      if (globalDamageReduction(
                        widget.combatContext?.resistances ?? widget.enemy.resistancesV2,
                      ) case final bonus?)
                        GlobalDamageReductionNotice(bonus: bonus, language: _language,
                          condition: widget.contextLabel),
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: Text(_ui('About these estimates', 'Sobre estas estimaciones',
                          'Об этих оценках', 'Sobre estas estimativas')),
                        children: [
                          Text(_ui(
                            'Estimates depend on skill, equipment and combat conditions. Ranges are not probabilities. Maximum configurations are hypothetical.',
                            'Las estimaciones dependen de la habilidad, el equipo y las condiciones. Los rangos no son probabilidades. Las configuraciones máximas son hipotéticas.',
                            'Оценки зависят от навыка, снаряжения и условий. Диапазоны не являются вероятностями. Максимальные конфигурации гипотетичны.',
                            'As estimativas dependem da habilidade, do equipamento e das condições. Intervalos não são probabilidades. Configurações máximas são hipotéticas.',
                          )),
                        ],
                      ),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final mode in WeaponRecommendationMode.values)
                            ChoiceChip(
                              label: Text(switch (mode) {
                                WeaponRecommendationMode.base => _t(
                                  'Base',
                                  'Base',
                                  'Базовый',
                                ),
                                WeaponRecommendationMode.equipment => _t(
                                  'My equipment',
                                  'Mi equipo',
                                  'Моё снаряжение',
                                ),
                                WeaponRecommendationMode.maximum => _t(
                                  'Maximum',
                                  'Máxima',
                                  'Максимум',
                                ),
                              }),
                              selected: _mode == mode,
                              onSelected: (_) => setState(() => _mode = mode),
                            ),
                        ],
                      ),
                      if (options.game == 'g1')
                        DropdownButton<int>(
                          value: _ng,
                          items: [
                            for (var i = 0; i <= 4; i++)
                              DropdownMenuItem(value: i, child: Text('NG+ $i')),
                          ],
                          onChanged: (v) => setState(() => _ng = v ?? 0),
                        ),
                      if (medium == 'underwater')
                        _UnderwaterNotice(language: _language)
                      else if (medium == 'surface')
                        Text(_ui('Surface combat', 'Combate en superficie', 'Наземный бой', 'Combate na superfície')),
                      if (unresolvedContext && widget.contextLabel?.trim().isNotEmpty == true)
                        Text(
                          '${_t('Selected context', 'Contexto seleccionado', 'Выбранный контекст')} · ${widget.contextLabel}',
                        ),
                      if (_mode == WeaponRecommendationMode.equipment) ...[
                        TextButton.icon(
                          onPressed: () => _edit(options),
                          icon: const Icon(Icons.add),
                          label: Text(
                            _t(
                              'Add owned weapon',
                              'Añadir arma propia',
                              'Добавить оружие',
                            ),
                          ),
                        ),
                        for (final group in _groupProfiles(_profiles).entries)
                          ExpansionTile(
                            title: Text(_name(options, group.key)),
                            subtitle: Text(
                              '${_ui('Owned configurations', 'Configuraciones propias', 'Сохранённые конфигурации', 'Configurações próprias')} · ${group.value.length}',
                            ),
                            children: [
                              for (final p in group.value)
                                ListTile(
                                  title: Text(
                                    '+${p.level} · T${p.tier} · ${WeaponPresentation.upgrade(p.flavor, _language)}',
                                  ),
                                  onTap: () => _edit(options, p),
                                  trailing: IconButton(
                                    tooltip: MaterialLocalizations.of(
                                      context,
                                    ).deleteButtonTooltip,
                                    icon: const Icon(Icons.delete_outline),
                                    onPressed: () => _remove(p),
                                  ),
                                ),
                            ],
                          ),
                        if (results.isNotEmpty && _profiles.any(
                          (p) =>
                              isPracticalWeaponRoute(options.game, p.ammo) &&
                              !results.any((r) => r.instanceId == p.instanceId),
                        ))
                          Text(
                            _ui(
                              'Some saved weapons have no estimate for this encounter.',
                              'Algunas armas guardadas no tienen estimación para este encuentro.',
                              'Для части сохранённого оружия нет оценки этого боя.',
                              'Algumas armas salvas não têm estimativa para este encontro.',
                            ),
                          ),
                        if (_profiles.any(
                              (p) =>
                                  isPracticalWeaponRoute(options.game, p.ammo),
                            ) &&
                            results.isEmpty)
                          Text(
                            _ui('No estimates for these saved weapons.',
                              'No hay estimaciones para estas armas guardadas.',
                              'Нет оценок для сохранённого оружия.', 'Sem estimativas para estas armas salvas.'),
                          ),
                      ],
                      if (options.game == 'g2')
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            _ui(
                              'Include perfect-charge scenarios',
                              'Incluir escenarios de carga perfecta',
                              'Учесть сценарии идеального заряда',
                              'Incluir cenários de carga perfeita',
                            ),
                          ),
                          value: _perfect,
                          onChanged: (v) => setState(() => _perfect = v),
                        ),
                      if (results.isEmpty &&
                          _mode != WeaponRecommendationMode.equipment)
                        Text(
                          _ui('No recommendations for this encounter.',
                            'No hay recomendaciones para este encuentro.',
                            'Для этой встречи нет рекомендаций.', 'Não há recomendações para este encontro.'),
                        ),
                      if (_mode == WeaponRecommendationMode.equipment &&
                          _profiles.isEmpty)
                        Text(
                          _ui(
                            'No saved weapons yet. Add a weapon to see your equipment results.',
                            'Aún no hay armas guardadas. Añade un arma para ver los resultados de tu equipo.',
                            'Оружие ещё не сохранено. Добавьте оружие для расчёта снаряжения.',
                            'Nenhuma arma salva ainda. Adicione uma arma para ver os resultados do seu equipamento.',
                          ),
                        ),
                      _resultGroups(results, options, encounter),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// The same saved configurations and editor used by combat recommendations.
String _weaponName(WeaponOptions options, String id, String language) {
  final option = options.weapons[id];
  if (option?.infused == true) {
    return WeaponPresentation.item(options.game, id, language);
  }
  if (options.game == 'g2') {
    final native = WeaponPresentation.preferredWeaponName(options.game, id, language);
    if (native != null) return native;
  }
  if (PtBrOverlay.isPreview(language)) {
    final label =
        PtBrPreviewValues.labels['recommendation:${options.game}/$id/name'];
    if (label != null) return label;
  }
  final raw = option?.data['name'];
  if (raw is Map) {
    final label = raw[language] ?? raw['en'];
    if (label is String && label.isNotEmpty) return label;
  }
  return WeaponPresentation.item(options.game, id, language);
}

Color _estimateColor(WeaponEstimate result, double? bestTime) {
  if (result.cases <= 0 || result.fastest == null || result.group == 'unmodeled') {
    return Colors.grey;
  }
  if (result.robust && result.slowest == bestTime) return Colors.green;
  if (result.robust) return Colors.teal;
  if (result.wins > 0) return Colors.orange;
  return Colors.red;
}

class _EstimatePresentation extends StatelessWidget {
  const _EstimatePresentation({required this.result, required this.options, required this.language, required this.bestTime});
  final WeaponEstimate result;
  final WeaponOptions options;
  final String language;
  final double? bestTime;

  @override
  Widget build(BuildContext context) {
    String t(String en, String es, String ru, String pt) => uiText(language, en, es, ru, pt);
    final color = _estimateColor(result, bestTime);
    final ammoIcon = result.ammo.isEmpty ? null : WeaponPresentation.icon(options.game, result.ammo);
    final element = switch (result.flavor.replaceFirst('WeaponUpgrade.', '')) {
      'Mint' => 'fresh', 'Salt' || 'Salty' => 'salty', 'Sour' => 'sour',
      'Spicy' => 'spicy', _ => null,
    };
    final coverage = result.cases <= 0 || result.fastest == null
        ? t('No timed estimate', 'Sin estimación temporal', 'Нет оценки времени', 'Sem estimativa de tempo')
        : result.wins == result.cases
        ? t('Estimated win in all scenarios', 'Victoria estimada en todos los escenarios', 'Расчётная победа во всех сценариях', 'Vitória estimada em todos os cenários')
        : t('Estimated win in some scenarios', 'Victoria estimada en algunos escenarios', 'Расчётная победа в части сценариев', 'Vitória estimada em alguns cenários');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (result.robust && result.slowest != null && result.slowest == bestTime)
        Text(t('Lowest worst-case estimate', 'Menor tiempo máximo estimado', 'Наименьшее расчётное время в худшем случае', 'Menor tempo máximo estimado'),
          style: TextStyle(color: color, fontWeight: FontWeight.w700)),
      Text(coverage, style: TextStyle(color: color, fontWeight: FontWeight.w700)),
      if (result.fastest != null)
        Text('${t('Estimated time', 'Tiempo estimado', 'Оценка времени', 'Tempo estimado')} · '
          '${result.fastest!.toStringAsFixed(1)}${result.slowest != null && result.slowest != result.fastest ? '–${result.slowest!.toStringAsFixed(1)}' : ''} s'),
      Wrap(spacing: 5, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Image.asset(UiMapper.tierIcon(tier: result.tier, isBoss: false, game: options.game),
          width: 22, height: 22, cacheWidth: 44, cacheHeight: 44,
          errorBuilder: (_, _, _) => const Icon(Icons.layers_outlined, size: 20)),
        Text('Tier ${result.tier} · +${result.level}'),
        if (result.group == 'conditional')
          Chip(visualDensity: VisualDensity.compact,
            label: Text(t('Hypothesis', 'Hipótesis', 'Гипотеза', 'Hipótese'))),
        if (element != null) Image.asset(UiMapper.effectIcon(element), width: 22, height: 22),
        if (result.ammo.isNotEmpty)
          Chip(visualDensity: VisualDensity.compact,
            avatar: ammoIcon == null ? null : Image.asset(ammoIcon, width: 18, height: 18,
              errorBuilder: (_, _, _) => const Icon(Icons.arrow_outward, size: 16)),
            label: Text(WeaponPresentation.item(options.game, result.ammo, language))),
        if (element != null || result.flavor != 'base')
          Chip(visualDensity: VisualDensity.compact,
            label: Text(WeaponPresentation.upgrade(result.flavor, language))),
        if (result.attackRoute.isNotEmpty)
          Chip(visualDensity: VisualDensity.compact,
            label: Text(WeaponPresentation.route(result.attackRoute, language))),
        if (options.game == 'g2')
          FutureBuilder<CombatRecommendationCatalog>(
            future: CombatRecommendationRepository.load(),
            builder: (context, snapshot) {
              final compatible = snapshot.data?.weapons.any(
                (w) => w.id == result.weapon && w.shieldCompatible,
              ) ?? false;
              return compatible
                  ? Chip(visualDensity: VisualDensity.compact,
                      avatar: const Icon(Icons.shield_outlined, size: 16),
                      label: Text(t('Shield compatible', 'Compatible con escudo', 'Совместимо со щитом', 'Compatível com escudo')))
                  : const SizedBox.shrink();
            },
          ),
      ]),
      Text(WeaponPresentation.mode(result.attackMode, language)),
    ]);
  }
}

class _WeaponThumbnail extends StatelessWidget {
  const _WeaponThumbnail({required this.game, required this.id});
  final String game;
  final String id;

  @override
  Widget build(BuildContext context) {
    final icon = WeaponPresentation.icon(game, id);
    const fallback = Icon(Icons.help_outline);
    final image = SizedBox.square(
      dimension: 44,
      child: icon == null
          ? fallback
          : Image.asset(icon, cacheWidth: 88, cacheHeight: 88,
              fit: BoxFit.contain, errorBuilder: (_, _, _) => fallback),
    );
    return game == 'g1'
        ? G1NgWeaponArtwork(id: id, child: image)
        : SubjectVArtwork(game: game, id: id, child: image);
  }
}

class OwnedWeaponLibraryScreen extends StatefulWidget {
  const OwnedWeaponLibraryScreen({
    super.key,
    this.initialGame = 'g2',
    this.initialWeapon,
  });
  final String initialGame;
  final String? initialWeapon;

  @override
  State<OwnedWeaponLibraryScreen> createState() =>
      _OwnedWeaponLibraryScreenState();
}

class _OwnedWeaponLibraryScreenState extends State<OwnedWeaponLibraryScreen> {
  late String game = widget.initialGame == 'g1' ? 'g1' : 'g2';
  int ng = 0;
  bool openedInitial = false;
  late List<WeaponChoice> profiles = WeaponRecommendationRepository.profiles(
    game,
  );

  String t(String en, String es, String ru, String pt) =>
      uiText(Localizations.localeOf(context).languageCode, en, es, ru, pt);

  Future<void> edit(
    WeaponOptions options, {
    WeaponChoice? previous,
    bool duplicate = false,
  }) async {
    final practical = practicalWeaponOptions(options);
    if (previous != null && !practical.canOpenEditor(previous, ng)) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          content: Text(
            t(
              'This copy cannot be edited at the current progression. Change NG+ to a compatible level. Your copy is unchanged.',
              'Esta copia no se puede editar con la progresión actual. Cambia a un NG+ compatible. Tu copia no ha cambiado.',
              'Эту копию нельзя редактировать на текущем уровне NG+. Выберите совместимый уровень. Копия сохранена.',
              'Esta cópia não pode ser editada nesta progressão. Selecione um NG+ compatível. Sua cópia permanece intacta.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }
    final original = previous;
    final draft = duplicate && original != null
        ? WeaponChoice(
            instanceId: DateTime.now().microsecondsSinceEpoch.toString(),
            weapon: original.weapon,
            level: original.level,
            tier: original.tier,
            flavor: original.flavor,
            ammo: original.ammo,
            attackMode: original.attackMode,
            attackRoute: original.attackRoute,
            rolls: original.rolls,
            equipped: false,
          )
        : previous;
    final choice = await showModalBottomSheet<WeaponChoice>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _WeaponEditor(
        options: practical,
        ng: ng,
        previous: draft,
        initialWeapon: previous == null && game == widget.initialGame
            ? widget.initialWeapon
            : null,
        name: (id) => _weaponName(
          options,
          id,
          Localizations.localeOf(context).languageCode,
        ),
      ),
    );
    if (!mounted || choice == null) return;
    final updated = [...profiles];
    final index = updated.indexWhere((p) => p.instanceId == choice.instanceId);
    if (index < 0) {
      updated.add(choice);
    } else {
      updated[index] = choice;
    }
    await WeaponRecommendationRepository.save(game, updated);
    if (mounted) setState(() => profiles = updated);
  }

  Future<void> remove(WeaponChoice choice) async {
    final updated = profiles
        .where((p) => p.instanceId != choice.instanceId)
        .toList();
    await WeaponRecommendationRepository.save(game, updated);
    if (mounted) setState(() => profiles = updated);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        t('My equipment', 'Mi equipo', 'Моё снаряжение', 'Meu equipamento'),
      ),
    ),
    body: FutureBuilder<WeaponOptions>(
      key: ValueKey(game),
      future: WeaponRecommendationRepository.options(game),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Text(
              t(
                'Could not load equipment',
                'No se pudo cargar el equipo',
                'Не удалось загрузить снаряжение',
                'Não foi possível carregar o equipamento',
              ),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final options = snapshot.data!;
        if (!openedInitial && widget.initialWeapon != null) {
          openedInitial = true;
          final initial = options.weapons[widget.initialWeapon];
          if (initial != null &&
              initial.paths(ng).isNotEmpty &&
              (initial.routes('surface').isNotEmpty ||
                  initial.routes('underwater').isNotEmpty) &&
              (!initial.infused || ng >= 4)) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) edit(options);
            });
          }
        }
        String name(String id) => _weaponName(
          options,
          id,
          Localizations.localeOf(context).languageCode,
        );

        final groups = <String, List<WeaponChoice>>{};
        for (final p in profiles) {
          groups.putIfAbsent(p.weapon, () => []).add(p);
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'g1', label: Text('Grounded')),
                ButtonSegment(value: 'g2', label: Text('Grounded 2')),
              ],
              selected: {game},
              onSelectionChanged: (value) => setState(() {
                game = value.first;
                ng = 0;
                profiles = WeaponRecommendationRepository.profiles(game);
              }),
            ),
            if (game == 'g1')
              DropdownButton<int>(
                value: ng,
                isExpanded: true,
                items: [
                  for (var i = 0; i <= 4; i++)
                    DropdownMenuItem(value: i, child: Text('NG+ $i')),
                ],
                onChanged: (value) => setState(() => ng = value ?? 0),
              ),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => OwnedArmorScreen(game: game),
                ),
              ),
              icon: const Icon(Icons.checkroom_outlined),
              label: Text(
                t(
                  'Owned armor',
                  'Armadura propia',
                  'Своя броня',
                  'Armadura possuída',
                ),
              ),
            ),
            FilledButton.icon(
              onPressed: () => edit(options),
              icon: const Icon(Icons.add),
              label: Text(
                t(
                  'Add owned weapon',
                  'Añadir arma propia',
                  'Добавить оружие',
                  'Adicionar arma possuída',
                ),
              ),
            ),
            if (profiles.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  t(
                    'No saved weapons yet.',
                    'Aún no hay armas guardadas.',
                    'Оружие ещё не сохранено.',
                    'Nenhuma arma salva ainda.',
                  ),
                ),
              ),
            for (final group in groups.entries)
              ExpansionTile(
                title: Text(name(group.key)),
                subtitle: Text('× ${group.value.length}'),
                children: [
                  for (final p in group.value)
                    ListTile(
                      title: Text(
                        '+${p.level} · T${p.tier} · ${WeaponPresentation.upgrade(p.flavor, Localizations.localeOf(context).languageCode)}',
                      ),
                      subtitle: !options.canOpenEditor(p, ng)
                          ? Text(
                              '${t('Compatible progression', 'Progresión compatible', 'Совместимая прогрессия', 'Progressão compatível')} · ${[for (var n = 0; n <= 4; n++)
                                if (options.canEdit(p, n)) 'NG+ $n'].join(', ')}',
                            )
                          : null,
                      onTap: () => edit(options, previous: p),
                      leading: Checkbox(
                        value: p.equipped,
                        semanticLabel: t(
                          'Equipped',
                          'Equipado',
                          'Экипировано',
                          'Equipado',
                        ),
                        onChanged: (value) async {
                          final updated = profiles
                              .map(
                                (row) => row.instanceId == p.instanceId
                                    ? row.withEquipped(value ?? false)
                                    : row,
                              )
                              .toList();
                          await WeaponRecommendationRepository.save(
                            game,
                            updated,
                          );
                          if (mounted) setState(() => profiles = updated);
                        },
                      ),
                      trailing: PopupMenuButton<String>(
                        onSelected: (action) {
                          if (action == 'duplicate') {
                            edit(options, previous: p, duplicate: true);
                          }
                          if (action == 'remove') remove(p);
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'duplicate',
                            child: Text(
                              t(
                                'Duplicate',
                                'Duplicar',
                                'Дублировать',
                                'Duplicar',
                              ),
                            ),
                          ),
                          PopupMenuItem(
                            value: 'remove',
                            child: Text(
                              t('Remove', 'Eliminar', 'Удалить', 'Remover'),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
          ],
        );
      },
    ),
  );
}

class _WeaponEditor extends StatefulWidget {
  const _WeaponEditor({
    required this.options,
    required this.ng,
    required this.name,
    this.previous,
    this.initialWeapon,
  });
  final WeaponOptions options;
  final int ng;
  final String Function(String) name;
  final WeaponChoice? previous;
  final String? initialWeapon;

  @override
  State<_WeaponEditor> createState() => _WeaponEditorState();
}

class _WeaponEditorState extends State<_WeaponEditor> {
  late String _weapon, _flavor, _route;
  late int _level, _tier;
  List<String> _rolls = [];
  String _query = '';

  WeaponOption get _option => widget.options.weapons[_weapon]!;
  List<Map<String, dynamic>> get _routes => [
    ..._option.routes('surface'),
    ..._option.routes('underwater'),
  ];
  String _routeKey(Map<String, dynamic> r) =>
      '${r['ammo']}|${r['attack_mode']}|${r['attack_route']}';
  List<int> get _levels =>
      _option.paths(widget.ng).keys.map(int.parse).toList()..sort();
  void _reset() {
    _level = _levels.first;
    _tier = _option.originalTier;
    _flavor = _option.flavors(widget.ng, _level).first;
    _route = _routes.isEmpty ? '' : _routeKey(_routes.first);
    _rolls = [];
  }

  @override
  void initState() {
    super.initState();
    final p = widget.previous;
    final previousOption =
        widget.options.weapons[p?.weapon ?? widget.initialWeapon];
    _weapon =
        previousOption != null &&
            previousOption.paths(widget.ng).isNotEmpty &&
            (previousOption.routes('surface').isNotEmpty ||
                previousOption.routes('underwater').isNotEmpty) &&
            (!previousOption.infused || widget.ng >= 4)
        ? previousOption.id
        : widget.options.weapons.values
              .firstWhere(
                (w) =>
                    w.paths(widget.ng).isNotEmpty &&
                    (w.routes('surface').isNotEmpty ||
                        w.routes('underwater').isNotEmpty) &&
                    (!w.infused || widget.ng >= 4),
              )
              .id;
    _reset();
    if (p != null &&
        p.weapon == _weapon &&
        _option.flavors(widget.ng, p.level).contains(p.flavor)) {
      _level = p.level;
      _tier = p.tier;
      _flavor = p.flavor;
      final previousRoute = '${p.ammo}|${p.attackMode}|${p.attackRoute}';
      _route = _routes.any((r) => _routeKey(r) == previousRoute)
          ? previousRoute
          : '';
      _rolls = [...p.rolls];
    }
  }

  String _t(String en, String es, String ru) => PtBrOverlay.surfacePresentation(
    'lib/widgets/weapon_recommendations_section_v2.dart',
    Localizations.localeOf(context).languageCode,
    en,
    switch (Localizations.localeOf(context).languageCode) {
      'es' => es,
      'ru' => ru,
      _ => en,
    },
  );

  String _routeLabel(String key) {
    final parts = key.split('|');
    if (parts.length != 3) {
      return WeaponPresentation.unknown(
        Localizations.localeOf(context).languageCode,
      );
    }
    final l = Localizations.localeOf(context).languageCode;
    return [
      if (parts[0].isNotEmpty)
        WeaponPresentation.item(widget.options.game, parts[0], l),
      WeaponPresentation.mode(parts[1], l),
      WeaponPresentation.routeFor(
        parts[2],
        l,
        _routes.map((row) => row['attack_route'] as String),
      ),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final available = widget.options.weapons.values
        .where(
          (w) =>
              w.paths(widget.ng).isNotEmpty &&
              (!w.infused || widget.ng >= 4) &&
              (w.routes('surface').isNotEmpty ||
                  w.routes('underwater').isNotEmpty),
        )
        .toList();
    final routeKeys = _routes.map(_routeKey).toSet().toList();
    final validRolls =
        !_option.infused ||
        (_rolls.length == 2 &&
            _rolls.every((r) => r.isNotEmpty) &&
            _rolls.toSet().length == 2);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _t(
                'Owned configuration',
                'Configuración propia',
                'Своя конфигурация',
              ),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            TextField(
              decoration: InputDecoration(
                labelText: uiText(
                  Localizations.localeOf(context).languageCode,
                  'Search weapons',
                  'Buscar armas',
                  'Поиск оружия',
                  'Buscar armas',
                ),
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
            DropdownButton<String>(
              isExpanded: true,
              value: _weapon,
              items: [
                for (final w in available)
                  if (w.id == _weapon ||
                      matchesSearch(_query, [widget.name(w.id)]))
                    DropdownMenuItem(
                      value: w.id,
                      child: Text(
                        widget.name(w.id),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
              ],
              onChanged: (v) => setState(() {
                _weapon = v!;
                _reset();
              }),
            ),
            Text(
              uiText(
                Localizations.localeOf(context).languageCode,
                'Upgrade level',
                'Nivel de mejora',
                'Уровень улучшения',
                'Nível de melhoria',
              ),
            ),
            DropdownButton<int>(
              value: _level,
              items: [
                for (final l in _levels)
                  DropdownMenuItem(value: l, child: Text('+$l')),
              ],
              onChanged: (v) => setState(() {
                _level = v!;
                _flavor = _option.flavors(widget.ng, _level).first;
              }),
            ),
            Text(
              uiText(
                Localizations.localeOf(context).languageCode,
                'Tier',
                'Tier',
                'Ранг',
                'Tier',
              ),
            ),
            DropdownButton<int>(
              value: _tier,
              items: [
                for (final t in _option.tiers)
                  DropdownMenuItem(value: t, child: Text('T$t')),
              ],
              onChanged: (v) => setState(() => _tier = v!),
            ),
            Text(
              uiText(
                Localizations.localeOf(context).languageCode,
                'Upgrade path',
                'Ruta de mejora',
                'Путь улучшения',
                'Rota de melhoria',
              ),
            ),
            DropdownButton<String>(
              isExpanded: true,
              value: _flavor,
              items: [
                for (final f in _option.flavors(widget.ng, _level))
                  DropdownMenuItem(
                    value: f,
                    child: Text(
                      WeaponPresentation.upgrade(
                        f,
                        Localizations.localeOf(context).languageCode,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _flavor = v!),
            ),
            if (routeKeys.isNotEmpty)
              Text(
                uiText(
                  Localizations.localeOf(context).languageCode,
                  'Ammunition and attack',
                  'Munición y ataque',
                  'Боеприпасы и атака',
                  'Munição e ataque',
                ),
              ),
            if (routeKeys.isNotEmpty)
              DropdownButton<String>(
                isExpanded: true,
                value: routeKeys.contains(_route) ? _route : null,
                hint: Text(
                  uiText(
                    Localizations.localeOf(context).languageCode,
                    'Select an attack route',
                    'Elige una ruta de ataque',
                    'Выберите маршрут атаки',
                    'Selecione uma rota de ataque',
                  ),
                ),
                items: [
                  for (final r in routeKeys)
                    DropdownMenuItem(
                      value: r,
                      child: Text(
                        _routeLabel(r),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => _route = v!),
              ),
            if (widget.options.game == 'g2')
              Text(
                g2PracticalAmmoNotice(
                  Localizations.localeOf(context).languageCode,
                ),
              ),
            if (_option.infused)
              for (var i = 0; i < 2; i++)
                DropdownButton<String>(
                  isExpanded: true,
                  value: _rolls.length > i ? _rolls[i] : '',
                  items: [
                    DropdownMenuItem(
                      value: '',
                      child: Text(
                        _t(
                          'Select actual effect',
                          'Elige el efecto real',
                          'Выберите эффект',
                        ),
                      ),
                    ),
                    for (final (index, r) in widget.options.rolls.indexed)
                      DropdownMenuItem(
                        value: r,
                        child: Text(
                          WeaponPresentation.roll(
                            r,
                            Localizations.localeOf(context).languageCode,
                            ordinal: index + 1,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() {
                    while (_rolls.length < 2) {
                      _rolls.add('');
                    }
                    _rolls[i] = v ?? '';
                  }),
                ),
            FilledButton(
              onPressed: !validRolls || !routeKeys.contains(_route)
                  ? null
                  : () {
                      final parts = _route.split('|');
                      if (parts.length != 3) return;
                      Navigator.pop(
                        context,
                        WeaponChoice(
                          instanceId:
                              widget.previous?.instanceId ??
                              DateTime.now().microsecondsSinceEpoch.toString(),
                          weapon: _weapon,
                          level: _level,
                          tier: _tier,
                          flavor: _flavor,
                          ammo: parts[0],
                          attackMode: parts[1],
                          attackRoute: parts[2],
                          rolls: _rolls,
                          equipped: widget.previous?.equipped ?? false,
                        ),
                      );
                    },
              child: Text(_t('Save', 'Guardar', 'Сохранить')),
            ),
          ],
        ),
      ),
    );
  }
}

class _AffinityPanel extends StatefulWidget {
  const _AffinityPanel({
    super.key,
    required this.options,
    required this.profile,
    required this.medium,
    required this.mode,
    required this.profiles,
    required this.onMode,
    required this.onEdit,
    required this.onEditChoice,
    required this.onRemove,
    required this.language,
    required this.name, this.contextLabel,
  });
  final WeaponOptions options;
  final G2VariantProfile profile;
  final String medium, language;
  final WeaponRecommendationMode mode;
  final List<WeaponChoice> profiles;
  final ValueChanged<WeaponRecommendationMode> onMode;
  final VoidCallback onEdit;
  final ValueChanged<WeaponChoice> onEditChoice;
  final ValueChanged<WeaponChoice> onRemove;
  final String Function(String) name;
  final String? contextLabel;

  @override
  State<_AffinityPanel> createState() => _AffinityPanelState();
}

class _AffinityPanelState extends State<_AffinityPanel> {
  int? selectedTier;
  WeaponOptions get options => widget.options;
  G2VariantProfile get profile => widget.profile;
  String get medium => widget.medium;
  String get language => widget.language;
  WeaponRecommendationMode get mode => widget.mode;
  List<WeaponChoice> get profiles => widget.profiles;
  ValueChanged<WeaponRecommendationMode> get onMode => widget.onMode;
  VoidCallback get onEdit => widget.onEdit;
  ValueChanged<WeaponChoice> get onEditChoice => widget.onEditChoice;
  ValueChanged<WeaponChoice> get onRemove => widget.onRemove;
  String Function(String) get name => widget.name;

  String t(String en, String es, String ru, String pt) =>
      uiText(language, en, es, ru, pt);

  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<CombatRecommendationCatalog>(
    future: CombatRecommendationRepository.load(),
    builder: (context, snapshot) {
      if (snapshot.hasError) return const SizedBox.shrink();
      if (!snapshot.hasData) return const LinearProgressIndicator();
      final results = weaponAffinities(
        profile: profile,
        catalog: snapshot.data!,
        options: options,
        medium: medium,
        mode: mode,
        owned: profiles,
      );
      final tiers = results.map((r) => r.choice.tier).toSet().toList()..sort();
      final shown = selectedTier == null
          ? results
          : results.where((r) => r.choice.tier == selectedTier).toList();
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                t(
                  'Weapon recommendations',
                  'Recomendaciones de armas',
                  'Рекомендации оружия',
                  'Recomendações de armas',
                ),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (medium == 'underwater') _UnderwaterNotice(language: language),
              if (results.isNotEmpty ||
                  mode == WeaponRecommendationMode.equipment) ...[
                Text(
                  t(
                    'Direct affinity',
                    'Afinidad directa',
                    'Прямая уязвимость',
                    'Afinidade direta',
                  ),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                Text(
                  t(
                    'Compares direct damage types only. No defeat time is estimated.',
                    'Compara solo tipos de daño directo. No estima el tiempo de derrota.',
                    'Сравниваются только прямые типы урона. Время победы не оценивается.',
                    'Compara apenas tipos de dano direto. Não estima o tempo de derrota.',
                  ),
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final m in WeaponRecommendationMode.values)
                      ChoiceChip(
                        selected: mode == m,
                        onSelected: (_) => onMode(m),
                        label: Text(switch (m) {
                          WeaponRecommendationMode.base => t(
                            'Base',
                            'Base',
                            'Базовый',
                            'Base',
                          ),
                          WeaponRecommendationMode.equipment => t(
                            'My equipment',
                            'Mi equipo',
                            'Моё снаряжение',
                            'Meu equipamento',
                          ),
                          WeaponRecommendationMode.maximum => t(
                            'Maximum',
                            'Máxima',
                            'Максимум',
                            'Máxima',
                          ),
                        }),
                      ),
                  ],
                ),
                if (mode == WeaponRecommendationMode.equipment)
                  TextButton.icon(
                    onPressed: onEdit,
                    icon: const Icon(Icons.add),
                    label: Text(
                      t(
                        'Add owned weapon',
                        'Añadir arma propia',
                        'Добавить оружие',
                        'Adicionar arma própria',
                      ),
                    ),
                  ),
                if (mode == WeaponRecommendationMode.equipment)
                  for (final choice in profiles)
                    ListTile(
                      title: Text(name(choice.weapon)),
                      subtitle: Text('T${choice.tier} · +${choice.level}'),
                      onTap: () => onEditChoice(choice),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        tooltip: MaterialLocalizations.of(
                          context,
                        ).deleteButtonTooltip,
                        onPressed: () => onRemove(choice),
                      ),
                    ),
              ],
              if (tiers.isNotEmpty)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ChoiceChip(
                        label: Text(
                          t('Top', 'Principales', 'Лучшие', 'Principais'),
                        ),
                        selected: selectedTier == null,
                        onSelected: (_) => setState(() => selectedTier = null),
                      ),
                      for (final tier in tiers)
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: ChoiceChip(
                            avatar: Image.asset(
                              UiMapper.tierIcon(
                                tier: tier,
                                isBoss: false,
                                game: options.game,
                              ),
                              width: 22,
                              height: 22,
                              cacheWidth: 44,
                              cacheHeight: 44,
                              errorBuilder: (_, _, _) =>
                                  const Icon(Icons.layers_outlined, size: 20),
                            ),
                            label: Text('Tier $tier'),
                            selected: selectedTier == tier,
                            onSelected: (_) =>
                                setState(() => selectedTier = tier),
                          ),
                        ),
                    ],
                  ),
                ),
              if (results.isEmpty)
                Text(
                  t(
                    'No recommendations for this encounter.',
                    'No hay recomendaciones para este encuentro.',
                    'Для этой встречи нет рекомендаций.',
                    'Não há recomendações para este encontro.',
                  ),
                )
              else
                for (final result in shown.take(
                  CombatRecommendationPreferencesController
                      .instance
                      .weaponRecommendationCount
                      .value,
                ))
                  Card(
                    child: ListTile(
                      leading: _WeaponThumbnail(
                        game: options.game,
                        id: result.choice.weapon,
                      ),
                      title: Text(name(result.choice.weapon)),
                      subtitle: Text(
                        '${_affinityType(result.type, language)} · ×${result.modifier.toStringAsFixed(2)}'
                        '${result.choice.ammo.isEmpty ? '' : ' · ${WeaponPresentation.item(options.game, result.choice.ammo, language)}'}',
                      ),
                      trailing: const Icon(Icons.info_outline),
                      onTap: () => showDialog<void>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: Text(name(result.choice.weapon)),
                          content: Text(
                            t(
                              'Direct affinity only. Damage over time, timing and enemy behavior are not included.',
                              'Solo afinidad directa. No incluye daño periódico, tiempos ni comportamiento enemigo.',
                              'Только прямая уязвимость. Периодический урон, время и поведение не учитываются.',
                              'Somente afinidade direta. Não inclui dano periódico, tempos ou comportamento inimigo.',
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: Text(
                                t('Close', 'Cerrar', 'Закрыть', 'Fechar'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
            ],
          ),
        ),
      );
    },
  );
}

String _affinityType(String type, String language) {
  final labels = <String, (String, String, String, String)>{
    'general': ('General', 'General', 'Общий', 'Geral'),
    'gas': ('Gas', 'Gas', 'Газ', 'Gás'),
    'poison': ('Poison', 'Veneno', 'Яд', 'Veneno'),
    'water': ('Water', 'Agua', 'Вода', 'Água'),
    'slashing': ('Slashing', 'Cortante', 'Рубящий', 'Cortante'),
    'stabbing': ('Stabbing', 'Perforante', 'Колющий', 'Perfurante'),
    'busting': ('Busting', 'Demoledor', 'Дробящий', 'Demolidor'),
    'fresh': ('Fresh', 'Fresco', 'Свежий', 'Fresco'),
    'sour': ('Sour', 'Ácido', 'Кислый', 'Ácido'),
    'spicy': ('Spicy', 'Picante', 'Острый', 'Picante'),
    'salty': ('Salty', 'Salado', 'Солёный', 'Salgado'),
    'venom': ('Venom', 'Veneno', 'Яд', 'Veneno'),
    'explosive': ('Explosive', 'Explosivo', 'Взрывной', 'Explosivo'),
    'shock': ('Shock', 'Eléctrico', 'Электрический', 'Elétrico'),
  };
  final value = labels[type];
  return value == null
      ? ''
      : uiText(language, value.$1, value.$2, value.$3, value.$4);
}
