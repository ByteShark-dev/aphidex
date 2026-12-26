import '../i18n/pt_br_overlay.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../data/content_repositories.dart';
import '../data/g1_catalog_repository.dart';
import '../data/search_text.dart';
import '../data/progression_repository.dart';
import '../widgets/progression_sections.dart';
import '../widgets/weapon_recommendations_section_v2.dart';
import '../services/weapon_recommendations_v2.dart';
import '../i18n/ui_text.dart';
import '../models/location.dart';
import 'map_screen.dart';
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
                      'Native catalog candidates. In-game availability and unlocks are unverified.',
                      'Candidatos del catálogo nativo. Disponibilidad y desbloqueos en el juego sin verificar.',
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
              Text(item['nativeId'].toString(),
                  style: Theme.of(context).textTheme.bodySmall),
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
                        'Fuente nativa aproximada disponible en el mapa.',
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
              if (_g1Category(item) == 'armor')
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
  const G1MapScreen({super.key, this.embedded = false, this.initialItemId, this.initialSiteId});

  final bool embedded;
  final String? initialItemId;
  final String? initialSiteId;

  @override
  State<G1MapScreen> createState() => _G1MapScreenState();
}

class _G1MapScreenState extends State<G1MapScreen> {
  bool _ngOnly = false;
  late final Future<(MapCatalog, G1CatalogData, ProgressionData)> _data = _load();

  Future<(MapCatalog, G1CatalogData, ProgressionData)> _load() async => (
    await MapRepository.loadG1(),
    await G1CatalogRepository.load(),
    await ProgressionRepository.load(),
  );

  String get _language => Localizations.localeOf(context).languageCode;
  String _t(String en, String es, String ru) =>
      _g1Text(_language, en, es, ru);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      automaticallyImplyLeading: !widget.embedded,
      title: Text(_t('Grounded 1 Schematic Map',
          'Mapa esquemático de Grounded 1', 'Схематическая карта Grounded 1')),
    ),
    body: FutureBuilder<(MapCatalog, G1CatalogData, ProgressionData)>(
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
        final (map, catalog, progression) = snapshot.data!;
        final item = widget.initialItemId == null
            ? null
            : catalog.itemById(widget.initialItemId!);
        final selectedSiteIds =
            (item?['mapSiteIds'] as List?)?.cast<String>().toSet();
        final markers = map.markers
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
            .toList(growable: false);
        return Column(
          children: [
            Card(
              margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_t(
                  'Schematic native map. Equipment pins are approximate level-relative sources, not confirmed pickups or live locations. Five visual controls aid orientation.',
                  'Mapa nativo esquemático. Los pines de equipo son fuentes aproximadas relativas al nivel, no recogidas ni ubicaciones activas confirmadas. Cinco controles visuales ayudan a orientarse.',
                  'Схематическая карта из данных игры. Точки снаряжения приблизительны и не подтверждают получение предмета или его наличие. Пять контрольных точек помогают ориентироваться.',
                )),
              ),
            ),
            Text(_t('NG+ badge marks a possible source or component.',
                'La insignia NG+ señala una fuente posible o un componente.',
                'Метка NG+ обозначает возможный источник или его часть.')),
            FilterChip(
              avatar: Image.asset('assets/g1/ngplus_tinted_toast.png', width: 22, height: 22),
              label: Text(_t('Possible NG+ sources', 'Fuentes NG+ posibles', 'Возможные источники NG+')),
              selected: _ngOnly,
              onSelected: (value) => setState(() => _ngOnly = value),
            ),
            Expanded(
              child: buildMapCanvas(
                definition: map.maps[MapLayer.surface]!,
                markers: markers,
                focusResults: true,
                onMarkerTap: (marker) => _showMarker(marker, catalog, progression),
              ),
            ),
          ],
        );
      },
    ),
  );

  Future<void> _showMarker(
      LocationRecord marker, G1CatalogData catalog, ProgressionData progression) async {
    if (marker.type == 'static_visual_reference') {
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(_t(
              'Static visual orientation control; in-game activation unverified.',
              'Control visual de orientación estático; activación en el juego sin verificar.',
              'Статическая контрольная точка; появление в игре не подтверждено.',
            )),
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
                'Fuente nativa aproximada', 'Приблизительный источник'),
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
