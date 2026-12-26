import '../widgets/g1_weapon_attack_section.dart';
import '../widgets/g1_ng_weapon_artwork.dart';
import '../widgets/g1_armor_details.dart';
import '../data/g1_armor_repository.dart';
import '../i18n/pt_br_overlay.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../data/content_repositories.dart';
import '../data/g1_catalog_repository.dart';
import '../data/g1_encounter_repository.dart';
import '../data/enemy_repository.dart';
import '../models/enemy_index_entry.dart';
import '../data/search_text.dart';
import '../data/progression_repository.dart';
import '../widgets/progression_sections.dart';
import '../widgets/weapon_recommendations_section_v2.dart';
import '../services/weapon_recommendations_v2.dart';
import '../i18n/ui_text.dart';
import '../models/location.dart';
import 'map_screen.dart';
import 'defense_detail_screen.dart';
import '../models/defense_event.dart';
import 'owned_armor_screen.dart';

String _g1Text(String language, String en, String es, String ru) =>
    PtBrOverlay.surfacePresentation('lib/screens/g1_equipment_map_screen.dart', language, en, switch (language) {
      'es' => es, 'ru' => ru, _ => en,
    });

String _g1Category(Map<String, dynamic> item) {
  final category = item['category']?.toString();
  if (category != 'map_source_candidate') return category ?? 'other';
  final categories = (item['nativeCategories'] as List).cast<String>();
  if (categories.contains('amulet')) return 'amulet';
  if (categories.contains('armor')) return 'armor';
  if (categories.contains('weapon')) return 'weapon';
  return 'other';
}

class G1EquipmentLibraryScreen extends StatefulWidget {
  const G1EquipmentLibraryScreen({
    super.key,
    this.embedded = false,
    this.showHeader = true,
    this.initialItemId,
  });

  final bool embedded;
  final bool showHeader;
  final String? initialItemId;

  @override
  State<G1EquipmentLibraryScreen> createState() =>
      _G1EquipmentLibraryScreenState();
}

class _G1EquipmentLibraryScreenState extends State<G1EquipmentLibraryScreen> {
  late final Future<G1CatalogData> _catalog = G1CatalogRepository.load();
  String _category = 'weapon';
  String _query = '';
  int? _tier;
  bool _openedInitial = false;

  String get _language => Localizations.localeOf(context).languageCode;
  String _t(String en, String es, String ru) =>
      _g1Text(_language, en, es, ru);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: widget.showHeader ? AppBar(
      automaticallyImplyLeading: !widget.embedded,
      title: Text(_t('Grounded 1 Equipment', 'Equipo de Grounded 1',
          'Снаряжение Grounded 1')),
    ) : null,
    body: FutureBuilder<G1CatalogData>(
      future: _catalog,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text(_t(
            'Could not load equipment',
            'No se pudo cargar el equipo',
            'Не удалось загрузить снаряжение',
          )));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final catalog = snapshot.data!;
        if (!_openedInitial && widget.initialItemId != null) {
          _openedInitial = true;
          final item = catalog.itemById(widget.initialItemId!);
          if (item != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) unawaited(_showItem(item, catalog));
            });
          }
        }
        final filtered = catalog.items.where((item) {
          if (_tier != null && item['tier'] != _tier) return false;
          if (_category != 'all' && _g1Category(item) != _category) return false;
          final names = item['name'] is Map ? (item['name'] as Map).values.whereType<String>() : const <String>[];
          return matchesSearch(_query, [G1CatalogData.name(item, _language), ...names, item['id'].toString()]);
        }).toList(growable: false);
        return Column(
          children: [
            Card(
              margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline),
                    const SizedBox(width: 10),
                    Expanded(child: Text(_t(
                      'Equipment with available information. Availability and unlocks may vary.',
                      'El equipo mostrado tiene datos disponibles. La disponibilidad y los desbloqueos pueden variar.',
                      'Кандидаты из данных игры. Доступность и условия открытия не подтверждены.',
                    ))),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(children: [
                Expanded(child: TextField(
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: _t('Search equipment', 'Buscar equipo', 'Поиск снаряжения'),
                  border: const OutlineInputBorder(),
                ),
                onChanged: (value) =>
                    setState(() => _query = value.toLowerCase().trim()),
                )),
                IconButton(
                  tooltip: uiText(_language, 'My equipment', 'Mi equipo', 'Моё снаряжение', 'Meu equipamento'),
                  icon: const Icon(Icons.inventory_2_outlined),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const OwnedWeaponLibraryScreen(initialGame: 'g1'),
                  )),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final (key, label) in [
                    ('all', _t('All', 'Todos', 'Все')),
                    ('weapon', _t('Weapons', 'Armas', 'Оружие')),
                    ('armor', _t('Armor', 'Armaduras', 'Броня')),
                    ('amulet', _t('Trinkets', 'Amuletos', 'Талисманы')),
                    ('other', _t('Other', 'Otros', 'Другое')),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: _category == key,
                      onSelected: (_) => setState(() => _category = key),
                    ),
                  ActionChip(
                    avatar: const Icon(Icons.filter_alt_outlined, size: 18),
                    label: Text(_tier == null
                        ? uiText(_language, 'Tier', 'Tier', 'Уровень', 'Tier')
                        : 'Tier $_tier'),
                    onPressed: () async {
                      final tiers = catalog.items.map((item) => item['tier'])
                          .whereType<int>().toSet().toList()..sort();
                      final choice = await showModalBottomSheet<int>(
                        context: context,
                        builder: (context) => SafeArea(child: ListView(
                          shrinkWrap: true,
                          children: [
                            ListTile(
                              title: Text(uiText(_language, 'Clear tier filter', 'Limpiar filtro de tier', 'Сбросить уровень', 'Limpar filtro de tier')),
                              onTap: () => Navigator.pop(context, -1),
                            ),
                            for (final tier in tiers)
                              ListTile(title: Text('Tier $tier'), onTap: () => Navigator.pop(context, tier)),
                          ],
                        )),
                      );
                      if (mounted && choice != null) setState(() => _tier = choice < 0 ? null : choice);
                    },
                  ),
                ],
              ),
            ),
            Text('${uiText(_language, 'Results', 'Resultados', 'Результаты', 'Resultados')} · ${filtered.length}'),
            Expanded(
              child: ListView.builder(
                itemCount: filtered.length + (_category == 'weapon' && _query.isEmpty && _tier == null ? 1 : 0),
                itemBuilder: (context, index) {
                  if (_category == 'weapon' && _query.isEmpty && _tier == null && index == 0) {
                    return G1ProgressionOverview(language: _language);
                  }
                  final item = filtered[index - (_category == 'weapon' && _query.isEmpty && _tier == null ? 1 : 0)];
                  final sites = (item['mapSiteIds'] as List).length;
                  return ListTile(
                    leading: _g1Icon(item, size: 44),
                    title: Text(G1CatalogData.name(item, _language)),
                    subtitle: Text(sites == 0
                        ? _t('No verified fixed map source',
                            'Sin fuente fija de mapa verificada',
                            'Нет подтверждённого фиксированного источника')
                        : PtBrOverlay.isPreview(_language)
                        ? PtBrOverlay.template(
                            'inline:map/lib/screens/g1_equipment_map_screen.dart/3d7c9d0b2fe6b221bb45',
                            {'sites': sites},
                          )
                        : _t('$sites approximate map site(s)',
                            '$sites sitio(s) aproximado(s) en el mapa',
                            '$sites приблизительных точек на карте')),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _showItem(item, catalog),
                  );
                },
              ),
            ),
          ],
        );
      },
    ),
  );

  Future<void> _showItem(
      Map<String, dynamic> item, G1CatalogData catalog) async {
    final armorPiece = _g1Category(item) == 'armor'
        ? (await G1ArmorRepository.load()).piece(item['id'].toString())
        : null;
    if (!mounted) return;
    final recipes = (item['recipeCandidates'] as List).cast<Map>();
    final sites = (item['mapSiteIds'] as List).cast<String>();
    final coverage = catalog.coverageById[item['id']];
    final status = coverage?['status']?.toString();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: FractionallySizedBox(
          heightFactor: .85,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: [
              Row(
                children: [
                  _g1Icon(item, size: 64),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      G1CatalogData.name(item, _language),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_g1Category(item) == 'armor')
                G1ArmorDetails(id: item['id'].toString()),
              if (item['tier'] != null)
                Text('${_t('Tier', 'Nivel', 'Уровень')}: ${item['tier']}'),
              const SizedBox(height: 10),
              Text(_t(
                'Static native evidence; in-game availability is unverified.',
                'Evidencia nativa estática; disponibilidad en el juego sin verificar.',
                'Статические данные игры; доступность не подтверждена.',
              )),
              if (item['iconStatus'] ==
                  'native_material_icon_base_verified_not_render')
                Text(_t(
                  'Icon uses a verified material base; final rendering is unknown.',
                  'El icono usa una base de material verificada; el acabado final es desconocido.',
                  'Значок использует проверенную основу материала; итоговый вид неизвестен.',
                )),
              if (item['icon'] == null)
                Text(_t(
                  'Exact icon is unresolved.',
                  'El icono exacto está pendiente.',
                  'Точный значок не найден.',
                )),
              const SizedBox(height: 12),
              Text(
                status == 'native_map_source'
                    ? _t('Approximate native source available on map.',
                        'Ubicación aproximada disponible en el mapa.',
                        'Приблизительный источник показан на карте.')
                    : status == 'loot_or_crafting_source_only'
                    ? _t('Crafting or loot source; no fixed pickup point.',
                        'Fuente de fabricación o botín; sin punto fijo de recogida.',
                        'Изготовление или добыча; фиксированной точки нет.')
                    : _t('No corroborated fixed pickup point.',
                        'Sin punto fijo de recogida corroborado.',
                        'Подтверждённой фиксированной точки нет.'),
              ),
              if (sites.isNotEmpty) ...[
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => G1MapScreen(initialItemId: item['id'].toString()),
                    ));
                  },
                  icon: const Icon(Icons.map_outlined),
                  label: Text(_t('View approximate map position',
                      'Ver posición aproximada', 'Показать примерное положение')),
                ),
              ],
              if (_g1Category(item) == 'armor' && armorPiece?['petEquipment'] != true)
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => OwnedArmorScreen(game: 'g1', initialItemId: item['id'].toString()),
                  )),
                  icon: const Icon(Icons.add),
                  label: Text(uiText(_language, 'Add to my equipment', 'Añadir a mi equipo', 'Добавить в моё снаряжение', 'Adicionar ao meu equipamento')),
                ),
              if (_g1Category(item) == 'weapon')
                FutureBuilder<WeaponOptions>(
                  future: WeaponRecommendationRepository.options('g1'),
                  builder: (context, snapshot) {
                    final id = item['id'].toString();
                    if (snapshot.data?.weapons[id] == null) {
                      return const SizedBox.shrink();
                    }
                    return OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => OwnedWeaponLibraryScreen(initialGame: 'g1', initialWeapon: id),
                      )),
                      icon: const Icon(Icons.add),
                      label: Text(uiText(_language, 'Add to my equipment', 'Añadir a mi equipo', 'Добавить в моё снаряжение', 'Adicionar ao meu equipamento')),
                    );
                  },
                ),
              if (_g1Category(item) == 'weapon')
                G1WeaponAttackSection(id: item['id'].toString(), language: _language),
              G1ItemProgression(itemId: item['nativeId'].toString(), language: _language),
              RecipeUnlockSection(
                game: 'g1',
                itemId: item['nativeId'].toString(),
                language: _language,
                knownSiteIds: catalog.sites.map((site) => site['id'].toString()).toSet(),
                onLocation: (id) {
                  Navigator.pop(sheetContext);
                  Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => G1MapScreen(initialSiteId: id['locationId'] as String),
                  ));
                },
              ),
              if (recipes.isNotEmpty) ...[
                const SizedBox(height: 18),
                Text(_t('Corroborated recipe candidates',
                        'Recetas candidatas corroboradas',
                        'Подтверждённые варианты рецептов'),
                    style: Theme.of(context).textTheme.titleMedium),
                Text(_t('Ingredients', 'Ingredientes', 'Ингредиенты')),
                for (final recipe in recipes) ...[
                  const SizedBox(height: 10),
                  Text('${_t('Output', 'Resultado', 'Результат')} ×${recipe['outputCount']}'),
                  for (final ingredient
                      in (recipe['ingredients'] as List).cast<Map>())
                    Text('• ${G1CatalogData.name(
                      {'name': ingredient['name']},
                      _language,
                    )} ×${ingredient['count']}'),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Widget _g1Icon(Map<String, dynamic> item, {required double size}) {
  final icon = item['icon']?.toString();
  final image = SizedBox.square(
    dimension: size,
    child: icon == null
        ? const Icon(Icons.help_outline)
        : Image.asset(
            icon,
            cacheWidth: (size * 2).round().clamp(48, 256),
            cacheHeight: (size * 2).round().clamp(48, 256),
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const Icon(Icons.help_outline),
          ),
  );
  if (g1NgWeaponRecipeLevels.containsKey(item['id'])) {
    return G1NgWeaponArtwork(id: item['id'].toString(), background: size >= 64, child: image);
  }
  if (item['iconBadge'] != '+') return image;
  return Stack(
    clipBehavior: Clip.none,
    children: [
      image,
      Positioned(
        right: -2,
        bottom: -2,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            color: Colors.black,
            shape: BoxShape.circle,
          ),
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: Text('+', style: TextStyle(
              color: Colors.amber, fontSize: size * .32,
              fontWeight: FontWeight.bold, height: 1,
            )),
          ),
        ),
      ),
    ],
  );
}

class G1MapScreen extends StatefulWidget {
  const G1MapScreen({super.key, this.embedded = false, this.initialItemId, this.initialSiteId, this.initialCreatureId, this.initialDefenseId});

  final bool embedded;
  final String? initialItemId;
  final String? initialSiteId;
  final String? initialCreatureId;
  final String? initialDefenseId;

  @override
  State<G1MapScreen> createState() => _G1MapScreenState();
}

class _G1MapScreenState extends State<G1MapScreen> {
  bool _ngOnly = false;
  bool _showCreatures = false;
  late Future<(MapCatalog, G1CatalogData, ProgressionData, G1EncounterData, List<EnemyIndexEntry>, DefenseDetail)> _data;
  String? _loadedLanguage;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loadedLanguage != _language) {
      _loadedLanguage = _language;
      _data = _load(_language);
    }
  }

  Future<(MapCatalog, G1CatalogData, ProgressionData, G1EncounterData, List<EnemyIndexEntry>, DefenseDetail)> _load(String language) async => (
    await MapRepository.loadG1(),
    await G1CatalogRepository.load(),
    await ProgressionRepository.load(),
    await G1EncounterRepository.load(),
    await EnemyRepository.loadGame('g1', language),
    await DefenseRepository.loadG1(),
  );

  String get _language => Localizations.localeOf(context).languageCode;
  String _mt(String en, String es, String ru, String pt) =>
      uiText(_language, en, es, ru, pt);

  Iterable<String> _conditionValues(Map row) sync* {
    if (row['ng'] != null) return;
    final raw = row['condition'];
    final conditions = raw is List ? raw : [raw];
    for (final condition in conditions.whereType<Map>()) {
      final value = (condition['GlobalVariableConditional'] as Map?)?['Value'] ??
          condition['Value'];
      if (value is num || value is bool) {
        yield '${_mt('Condition value', 'Valor de condición', 'Значение условия', 'Valor da condição')} · $value';
      }
      if (condition['StartActivated'] == false) {
        yield _mt('Starts inactive', 'Comienza inactivo', 'Начинается неактивным', 'Inicia inativo');
      }
    }
  }
  String _t(String en, String es, String ru) =>
      _g1Text(_language, en, es, ru);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      automaticallyImplyLeading: !widget.embedded,
      title: Text(_t('Grounded 1 Schematic Map',
          'Mapa esquemático de Grounded 1', 'Схематическая карта Grounded 1')),
    ),
    body: FutureBuilder<(MapCatalog, G1CatalogData, ProgressionData, G1EncounterData, List<EnemyIndexEntry>, DefenseDetail)>(
      future: _data,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text(_t(
            'Could not load map',
            'No se pudo cargar el mapa',
            'Не удалось загрузить карту',
          )));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final (map, catalog, progression, encounters, creatures, defenses) = snapshot.data!;
        final creatureById = {for (final c in creatures) c.id: c};
        final item = widget.initialItemId == null
            ? null
            : catalog.itemById(widget.initialItemId!);
        final selectedSiteIds =
            (item?['mapSiteIds'] as List?)?.cast<String>().toSet();
        final siteMarkers = map.markers
            .where((marker) => (selectedSiteIds == null || selectedSiteIds.contains(marker.id)) &&
                (widget.initialSiteId == null || marker.id == widget.initialSiteId))
            .map((marker) {
              final conditions = progression.site(marker.id);
              if (conditions.isEmpty) return marker;
              final min = conditions.map((c) => c['minNgPlus'] as int).reduce((a, b) => a < b ? a : b);
              final site = catalog.siteById(marker.id);
              final sources = (site?['sources'] as List? ?? const []).cast<Map>();
              final exclusive = progression.exclusiveSite(marker.id, sources);
              return marker.withProgression(min, exclusive: exclusive);
            })
            .where((marker) => !_ngOnly || marker.ngPlusMin != null)
            .where((_) => widget.initialCreatureId == null)
            .where((m) => widget.initialDefenseId == null ||
                (m.targetType == MapTargetType.defense && m.targetId == widget.initialDefenseId))
            .toList(growable: false);
        final equipmentPresentations = <String, ({String name, String image})>{};
        final defensePresentations = <String, ({String name, String image})>{};
        for (final marker in siteMarkers) {
          if (marker.targetType == MapTargetType.equipment) {
            final item = catalog.itemById(marker.targetId);
            if (item != null) {
              equipmentPresentations[marker.targetId] = (
                name: G1CatalogData.name(item, _language),
                image: item['icon']?.toString() ?? '',
              );
            }
          } else if (marker.targetType == MapTargetType.defense) {
            final defense = defenses.variants.where((v) => v.id == marker.targetId).firstOrNull;
            if (defense != null) {
              defensePresentations[marker.targetId] = (
                name: defense.name.resolve(_language),
                image: '',
              );
            }
          }
        }
        final markers = [
          ...siteMarkers,
          if (widget.initialDefenseId == null && !_ngOnly && (widget.initialCreatureId != null ||
              (_showCreatures && widget.initialItemId == null && widget.initialSiteId == null)))
            for (final marker in encounters.markers)
              if (widget.initialCreatureId == null || marker.targetId == widget.initialCreatureId)
                marker,
        ];
        return Column(
          children: [
            Card(
              margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(widget.initialCreatureId != null ? _mt(
                  'Approximate encounter centers. Activation and exact in-game positions are unverified.',
                  'Centros aproximados de encuentros. Activación y posiciones exactas sin verificar.',
                  'Приблизительные центры встреч. Активация и точные позиции не подтверждены.',
                  'Centros aproximados dos encontros. Ativação e posições exatas não verificadas.',
                ) : widget.initialDefenseId != null ? _mt(
                  'Approximate defense location. Current activation is unverified.',
                  'Ubicación aproximada de la defensa. La activación actual no está verificada.',
                  'Приблизительное место обороны. Текущая активация не подтверждена.',
                  'Local aproximado da defesa. A ativação atual não foi verificada.',
                ) : _mt(
                  'Schematic map. Equipment and defense locations are approximate. Availability is unverified.',
                  'Mapa esquemático. Las ubicaciones de equipo y defensas son aproximadas. Disponibilidad sin verificar.',
                  'Схематическая карта. Места снаряжения и обороны приблизительны. Доступность не подтверждена.',
                  'Mapa esquemático. Os locais de equipamento e defesa são aproximados. Disponibilidade não verificada.',
                )),
              ),
            ),
            if (widget.initialCreatureId == null && widget.initialDefenseId == null) Text(_t('NG+ badge marks a possible source or component.',
                'La insignia NG+ señala una fuente posible o un componente.',
                'Метка NG+ обозначает возможный источник или его часть.')),
            if (widget.initialCreatureId == null && widget.initialDefenseId == null) FilterChip(
              avatar: Image.asset('assets/g1/ngplus_tinted_toast.png', width: 22, height: 22),
              label: Text(_t('Possible NG+ sources', 'Fuentes NG+ posibles', 'Возможные источники NG+')),
              selected: _ngOnly,
              onSelected: (value) => setState(() => _ngOnly = value),
            ),
            if (widget.initialCreatureId == null && widget.initialItemId == null && widget.initialSiteId == null)
              FilterChip(
                label: Text(_mt('Creature encounters', 'Encuentros de criaturas', 'Встречи существ', 'Encontros com criaturas')),
                selected: _showCreatures,
                onSelected: (value) => setState(() => _showCreatures = value),
              ),
            Expanded(
              child: buildMapCanvas(
                definition: map.maps[MapLayer.surface]!,
                markers: markers,
                equipmentPresentations: equipmentPresentations,
                defensePresentations: defensePresentations,
                creaturePresentations: {
                  for (final c in creatures)
                    c.id: (name: c.name, image: mapCreatureCardAsset(c)),
                },
                focusResults: true,
                onMarkerTap: (marker) => _showMarker(marker, catalog, progression, encounters, creatureById),
              ),
            ),
          ],
        );
      },
    ),
  );

  Future<void> _showMarker(
      LocationRecord marker, G1CatalogData catalog, ProgressionData progression,
      G1EncounterData encounters, Map<String, EnemyIndexEntry> creatures) async {
    if (marker.targetType == MapTargetType.defense) {
      final defenses = await DefenseRepository.loadG1();
      final defense = defenses.variants
          .where((v) => v.id == marker.targetId)
          .firstOrNull;
      if (!mounted || defense == null) return;
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (sheetContext) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  defense.name.resolve(_language),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Text(
                  _mt(
                    'Approximate defense location.',
                    'Ubicación aproximada de defensa.',
                    'Приблизительное место обороны.',
                    'Local aproximado da defesa.',
                  ),
                ),
                FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => DefenseDetailScreen(
                          defenseId: defense.id,
                          initialVariantId: defense.id,
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.shield),
                  label: Text(
                    _mt(
                      'View defense',
                      'Ver defensa',
                      'Открыть оборону',
                      'Ver defesa',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      return;
    }
    final encounter = encounters.records[marker.id];
    if (encounter != null) {
      final rows = (encounter['rows'] as List).cast<Map>();
      final creature = creatures[marker.targetId];
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(20),
            children: [
              Text(creature?.name ?? _mt('Creature encounter', 'Encuentro de criatura', 'Встреча существа', 'Encontro com criatura'),
                style: Theme.of(context).textTheme.titleLarge),
              Text(_mt(
                'Approximate encounter area. The exact position and current availability are unverified.',
                'Área aproximada del encuentro. La posición exacta y la disponibilidad actual no están verificadas.',
                'Приблизительная область встречи. Точное положение и доступность не подтверждены.',
                'Área aproximada do encontro. A posição exata e a disponibilidade atual não foram verificadas.',
              )),
              if (marker.type == 'static_bird_perch')
                Text(_mt('Crow perch', 'Percha de cuervo', 'Место посадки вороны', 'Poleiro de corvo')),
              if (marker.type == 'static_interactable_queen_lair')
                Text(_mt('Queen lair · activation depends on conditions', 'Guarida de reina · activación según condiciones', 'Логово королевы · активация зависит от условий', 'Covil da rainha · ativação depende das condições')),
              for (final row in rows)
                if (rows.length > 1 || marker.conditional || row['ng'] != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text([
                      if (row['count'] != null) '${_mt('Spawn count', 'Cantidad programada', 'Число существ', 'Quantidade programada')} · ${row['count']}',
                      if (row['variant'] == true) _mt('Character variant', 'Variante de personaje', 'Вариант персонажа', 'Variante de personagem'),
                      if (row['condition'] != null && row['condition'].toString() != '{}')
                        _mt('Conditional activation', 'Activación condicional', 'Условная активация', 'Ativação condicional'),
                      if (row['ng'] != null)
                        '${_mt('NG+ condition, comparison unverified', 'Condición NG+, comparación sin verificar', 'Условие NG+, сравнение не подтверждено', 'Condição NG+, comparação não verificada')} · ${(row['ng'] as Map)['nativeCompareValue']}',
                      ..._conditionValues(row),
                    ].join(' · ')),
                  ),
            ],
          ),
        ),
      );
      return;
    }
    final site = catalog.siteById(marker.id);
    if (site == null) return;
    final sources = (site['sources'] as List).cast<Map>();
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(20),
          children: [
            Text(_t('Approximate native source',
                'Ubicación aproximada', 'Приблизительный источник'),
                style: Theme.of(context).textTheme.titleLarge),
            Text(_t(
              'Level-relative coordinates; availability and exact runtime position are unverified.',
              'Coordenadas relativas al nivel; disponibilidad y posición exacta en el juego sin verificar.',
              'Координаты относительно уровня; доступность и точное положение не подтверждены.',
            )),
            if (marker.ngPlusMin != null)
              Text(ngMinimum(_language, marker.ngPlusMin),
                  style: const TextStyle(color: Color(0xFFCA5AFF))),
            for (final source in sources)
              Builder(builder: (context) {
                final item = catalog.itemById(source['itemId'].toString());
                if (item == null) return const SizedBox.shrink();
                return ListTile(
                  leading: _g1Icon(item, size: 40),
                  title: Text(G1CatalogData.name(item, _language)),
                  subtitle: Text(
                    progression.site(marker.id).where((c) =>
                        c['itemId']?.toString().split(':').last == source['itemId']).isNotEmpty
                      ? ngMinimum(_language, progression.site(marker.id).firstWhere((c) =>
                          c['itemId']?.toString().split(':').last == source['itemId'])['minNgPlus'])
                      : _t('No verified NG+ minimum', 'Sin mínimo NG+ verificado', 'Минимум NG+ не подтверждён'),
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    Navigator.of(this.context).push(MaterialPageRoute<void>(
                      builder: (_) => G1EquipmentLibraryScreen(
                        initialItemId: item['id'].toString(),
                      ),
                    ));
                  },
                );
              }),
          ],
        ),
      ),
    );
  }
}
