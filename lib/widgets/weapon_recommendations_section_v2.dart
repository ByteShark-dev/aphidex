import 'package:flutter/material.dart';

import '../models/enemy.dart';
import '../services/weapon_recommendations_v2.dart';

class WeaponRecommendationsSection extends StatefulWidget {
  const WeaponRecommendationsSection({
    super.key,
    required this.enemy,
    this.unresolvedContext = false,
  });
  final Enemy enemy;
  final bool unresolvedContext;

  @override
  State<WeaponRecommendationsSection> createState() =>
      _WeaponRecommendationsSectionState();
}

class _WeaponRecommendationsSectionState
    extends State<WeaponRecommendationsSection> {
  late Future<(WeaponOptions, Map<String, dynamic>)> _data;
  WeaponRecommendationMode _mode = WeaponRecommendationMode.base;
  List<WeaponChoice> _profiles = [];
  int _ng = 0;
  bool _expanded = false;
  bool _perfect = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final game = widget.enemy.game;
    _profiles = WeaponRecommendationRepository.profiles(game);
    _data = Future.wait<dynamic>([
      WeaponRecommendationRepository.options(game),
      WeaponRecommendationRepository.encounter(game, widget.enemy.id),
    ]).then((v) => (v[0] as WeaponOptions, v[1] as Map<String, dynamic>));
  }

  @override
  void didUpdateWidget(covariant WeaponRecommendationsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enemy.id != widget.enemy.id ||
        oldWidget.enemy.game != widget.enemy.game) {
      if (oldWidget.enemy.game != widget.enemy.game) {
        _mode = WeaponRecommendationMode.base;
        _ng = 0;
      }
      _load();
    }
  }

  String _t(String en, String es, String ru) =>
      switch (Localizations.localeOf(context).languageCode) {
        'es' => es,
        'ru' => ru,
        _ => en,
      };

  String _name(WeaponOptions options, String id) {
    final name = options.weapons[id]?.data['name'] as Map?;
    return (name?[Localizations.localeOf(context).languageCode] ??
            name?['en'] ??
            id)
        .toString();
  }

  void _details(
    WeaponOptions options,
    Map<String, dynamic> encounter,
    WeaponEstimate r,
  ) {
    const engine = WeaponRecommendationEngine();
    final medium = encounter['medium'] as String;
    final grade = engine.infusedGrade(
      encounter: encounter,
      options: options,
      weapon: r.weapon,
      medium: medium,
    );
    final examples = engine.rollExamples(
      encounter: encounter,
      options: options,
      reference: r,
      medium: medium,
    );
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
                  '${_t('Ammunition', 'Munición', 'Боеприпасы')} · ${r.ammo}'
                  '${options.ammoTiers[r.ammo] == null ? '' : ' · T${options.ammoTiers[r.ammo]}'}',
                ),
              Text(
                '${_t('Forge', 'Forja', 'Улучшение')} +${r.level} · ${r.flavor}',
              ),
              Text('${_t('Attack', 'Ataque', 'Атака')} · ${r.attackMode}'),
              Text(r.attackRoute),
              if (r.rolls.isNotEmpty) Text(r.rolls.join(' · ')),
              if (grade != null)
                Text(
                  '${_t('Relative infused grade', 'Categoría relativa infusionada', 'Относительная категория')} · $grade',
                ),
              if (examples.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  _t(
                    'Previously modeled hypothetical effects',
                    'Efectos hipotéticos modelados',
                    'Ранее рассчитанные гипотетические эффекты',
                  ),
                ),
                for (final example in examples.take(5))
                  Text(
                    '${example.rolls.join(' + ')} · ${example.slowest?.toStringAsFixed(1) ?? '—'} s',
                  ),
              ],
              const SizedBox(height: 12),
              Text(
                '${_t('Winning scenarios', 'Escenarios con victoria', 'Сценарии с победой')} · ${r.wins}/${r.cases}',
              ),
              Text(
                _t(
                  'Experimental model. Timing, enemy behavior and upgrade rules contain assumptions. Counts are not probabilities.',
                  'Modelo experimental. La cadencia, el comportamiento y las mejoras incluyen hipótesis. Los recuentos no son probabilidades.',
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

  Future<void> _edit(WeaponOptions options, [WeaponChoice? previous]) async {
    final choice = await showModalBottomSheet<WeaponChoice>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _WeaponEditor(
        options: options,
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

  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<(WeaponOptions, Map<String, dynamic>)>(
    future: _data,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const LinearProgressIndicator();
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
      final results = widget.unresolvedContext
          ? <WeaponEstimate>[]
          : const WeaponRecommendationEngine().recommend(
              encounter: encounter,
              options: options,
              mode: _mode,
              medium: medium,
              ng: _ng,
              profiles: _profiles,
              perfect: _perfect,
            );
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
                Text(
                  medium == 'underwater'
                      ? _t(
                          'Underwater combat',
                          'Combate submarino',
                          'Подводный бой',
                        )
                      : medium == 'surface'
                      ? _t(
                          'Surface combat',
                          'Combate en superficie',
                          'Наземный бой',
                        )
                      : _t(
                          'Combat environment unresolved',
                          'Entorno de combate sin resolver',
                          'Среда боя не определена',
                        ),
                ),
                Text(
                  _t(
                    'Orientative estimate. Results depend on skill, equipment, target and combat conditions. Sensitivity ranges are not probabilities.',
                    'Estimación orientativa. El resultado depende de tu habilidad, equipo, criatura y condiciones de combate. Los rangos de sensibilidad no son probabilidades.',
                    'Ориентировочная оценка зависит от навыка, снаряжения, цели и условий боя. Диапазоны чувствительности не являются вероятностями.',
                  ),
                ),
                Text(
                  _t(
                    'Only configurations with a stored model result are ranked. Maximum configurations are hypothetical.',
                    'Solo se ordenan configuraciones con resultado modelado disponible. Las configuraciones máximas son hipotéticas.',
                    'В рейтинг входят только конфигурации с сохранённым расчётом. Максимальные конфигурации гипотетические.',
                  ),
                ),
                if (widget.unresolvedContext ||
                    encounter['contextRequired'] == true)
                  Text(
                    _t(
                      'This selected encounter variant or infusion has no validated model result.',
                      'La variante o infusión seleccionada no tiene un resultado modelado validado.',
                      'Для выбранного варианта или усиления нет проверенного расчёта.',
                    ),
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
                  for (final p in _profiles)
                    ListTile(
                      title: Text(_name(options, p.weapon)),
                      subtitle: Text('+${p.level} · T${p.tier} · ${p.flavor}'),
                      onTap: () => _edit(options, p),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _remove(p),
                      ),
                    ),
                  if (_profiles.any(
                    (p) => !results.any((r) => r.instanceId == p.instanceId),
                  ))
                    Text(
                      _t(
                        'Some saved configurations have no matching modeled result for this encounter. They remain available to edit.',
                        'Algunas configuraciones guardadas no tienen un resultado modelado para este encuentro. Puedes seguir editándolas.',
                        'Для некоторых сохранённых конфигураций нет расчёта этого боя. Их можно редактировать.',
                      ),
                    ),
                  if (_profiles.isNotEmpty && results.isEmpty)
                    Text(
                      _t(
                        'No modeled result for these configurations. Your selections are retained.',
                        'No hay resultado modelado para estas configuraciones. Tus selecciones se conservan.',
                        'Для этих конфигураций нет расчёта. Выбор сохранён.',
                      ),
                    ),
                ],
                if (options.game == 'g2')
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      _t(
                        'Include perfect-charge hypotheses',
                        'Incluir hipótesis de carga perfecta',
                        'Учесть гипотезы идеального заряда',
                      ),
                    ),
                    value: _perfect,
                    onChanged: (v) => setState(() => _perfect = v),
                  ),
                if (results.isEmpty &&
                    _mode != WeaponRecommendationMode.equipment)
                  Text(
                    _t(
                      'No supported estimate for this encounter and progression.',
                      'Sin estimación respaldada para este encuentro y progreso.',
                      'Нет поддерживаемой оценки для этого боя и прогресса.',
                    ),
                  ),
                for (final r in results.take(12))
                  ListTile(
                    onTap: () => _details(options, encounter, r),
                    title: Text(_name(options, r.weapon)),
                    subtitle: Text(
                      '+${r.level} · T${r.tier} · ${r.flavor}\n${r.ammo.isEmpty ? '' : '${r.ammo}${options.ammoTiers[r.ammo] == null ? '' : ' T${options.ammoTiers[r.ammo]}'} · '}${r.attackMode} · ${r.wins}/${r.cases}',
                    ),
                    trailing: Text(
                      r.fastest == null
                          ? '—'
                          : r.fastest == r.slowest
                          ? '${r.fastest!.toStringAsFixed(1)} s'
                          : '${r.fastest!.toStringAsFixed(1)}–${r.slowest!.toStringAsFixed(1)} s',
                    ),
                  ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

class _WeaponEditor extends StatefulWidget {
  const _WeaponEditor({
    required this.options,
    required this.ng,
    required this.name,
    this.previous,
  });
  final WeaponOptions options;
  final int ng;
  final String Function(String) name;
  final WeaponChoice? previous;

  @override
  State<_WeaponEditor> createState() => _WeaponEditorState();
}

class _WeaponEditorState extends State<_WeaponEditor> {
  late String _weapon, _flavor, _route;
  late int _level, _tier;
  List<String> _rolls = [];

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
    final previousOption = widget.options.weapons[p?.weapon];
    _weapon =
        previousOption != null && previousOption.paths(widget.ng).isNotEmpty
        ? previousOption.id
        : widget.options.weapons.values
              .firstWhere(
                (w) =>
                    w.paths(widget.ng).isNotEmpty &&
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
      _route = '${p.ammo}|${p.attackMode}|${p.attackRoute}';
      _rolls = [...p.rolls];
    }
  }

  String _t(String en, String es, String ru) =>
      switch (Localizations.localeOf(context).languageCode) {
        'es' => es,
        'ru' => ru,
        _ => en,
      };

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
            DropdownButton<String>(
              isExpanded: true,
              value: _weapon,
              items: [
                for (final w in available)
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
            DropdownButton<int>(
              value: _tier,
              items: [
                for (final t in _option.tiers)
                  DropdownMenuItem(value: t, child: Text('T$t')),
              ],
              onChanged: (v) => setState(() => _tier = v!),
            ),
            DropdownButton<String>(
              isExpanded: true,
              value: _flavor,
              items: [
                for (final f in _option.flavors(widget.ng, _level))
                  DropdownMenuItem(
                    value: f,
                    child: Text(f, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) => setState(() => _flavor = v!),
            ),
            if (routeKeys.isNotEmpty)
              DropdownButton<String>(
                isExpanded: true,
                value: routeKeys.contains(_route) ? _route : routeKeys.first,
                items: [
                  for (final r in routeKeys)
                    DropdownMenuItem(
                      value: r,
                      child: Text(r, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => setState(() => _route = v!),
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
                    for (final r in widget.options.rolls)
                      DropdownMenuItem(
                        value: r,
                        child: Text(r, overflow: TextOverflow.ellipsis),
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
              onPressed: !validRolls || routeKeys.isEmpty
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
