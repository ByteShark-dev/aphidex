import 'package:flutter/material.dart';

import '../data/content_repositories.dart';
import '../data/g1_catalog_repository.dart';
import '../data/g1_armor_repository.dart';
import '../widgets/g1_armor_details.dart';
import '../data/owned_armor_repository.dart';
import '../data/search_text.dart';
import '../i18n/ui_text.dart';
import '../models/equipment.dart';
import '../widgets/armor_comparison_section.dart';

class OwnedArmorScreen extends StatefulWidget {
  const OwnedArmorScreen({super.key, required this.game, this.initialItemId});
  final String game;
  final String? initialItemId;

  @override
  State<OwnedArmorScreen> createState() => _OwnedArmorScreenState();
}

class _OwnedArmorScreenState extends State<OwnedArmorScreen> {
  late final String game = widget.game;
  late List<OwnedArmorCopy> copies = OwnedArmorRepository.load(game);
  Future<Map<String, String>>? catalog;
  bool initialized = false;

  String get language => Localizations.localeOf(context).languageCode;
  String t(String en, String es, String ru, String pt) =>
      uiText(language, en, es, ru, pt);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    catalog ??= loadCatalog(language);
  }

  Future<Map<String, String>> loadCatalog(String lang) async {
    if (game == 'g1') {
      final data = await G1CatalogRepository.load();
      final armor = await G1ArmorRepository.load();
      return {
        for (final item in data.items)
          if (armor.piece(item['id'].toString())?['petEquipment'] != true &&
              (item['category'] == 'armor' ||
                  (item['nativeCategories'] as List? ?? const []).contains(
                    'armor',
                  )))
            item['id'].toString(): G1CatalogData.name(item, lang),
      };
    }
    final data = await EquipmentRepository.load(
      ptBrPreview: lang == 'pt' || lang == 'pt-BR',
    );
    return {
      for (final item in data.items)
        if (item.domain == EquipmentDomain.armor)
          item.id: item.name.resolve(lang),
    };
  }

  Future<void> update(List<OwnedArmorCopy> next) async {
    await OwnedArmorRepository.save(game, next);
    if (mounted) setState(() => copies = next);
  }

  Future<void> selectItem(Map<String, String> items) async {
    var query = '';
    final id = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => StatefulBuilder(
        builder: (context, refresh) => FractionallySizedBox(
          heightFactor: .8,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: TextField(
                  decoration: InputDecoration(
                    labelText: t(
                      'Search armor',
                      'Buscar armadura',
                      'Поиск брони',
                      'Buscar armadura',
                    ),
                    prefixIcon: const Icon(Icons.search),
                  ),
                  onChanged: (value) => refresh(() => query = value),
                ),
              ),
              Expanded(
                child: ListView(
                  children: [
                    for (final item in items.entries)
                      if (matchesSearch(query, [item.key, item.value]))
                        ListTile(
                          title: Text(item.value),
                          onTap: () => Navigator.pop(context, item.key),
                        ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (id != null) await update([...copies, OwnedArmorRepository.create(id)]);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        t('Owned armor', 'Armadura propia', 'Своя броня', 'Armadura possuída'),
      ),
    ),
    body: FutureBuilder<Map<String, String>>(
      future: catalog,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Text(
              t(
                'Could not load armor',
                'No se pudo cargar la armadura',
                'Не удалось загрузить броню',
                'Não foi possível carregar a armadura',
              ),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final items = snapshot.data!;
        if (!initialized) {
          initialized = true;
          if (items.containsKey(widget.initialItemId)) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                update([
                  ...copies,
                  OwnedArmorRepository.create(widget.initialItemId!),
                ]);
              }
            });
          }
        }
        final grouped = <String, List<OwnedArmorCopy>>{};
        for (final copy in copies) {
          grouped.putIfAbsent(copy.itemId, () => []).add(copy);
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            FilledButton.icon(
              onPressed: () => selectItem(items),
              icon: const Icon(Icons.add),
              label: Text(
                t(
                  'Add armor piece',
                  'Añadir pieza',
                  'Добавить часть брони',
                  'Adicionar peça de armadura',
                ),
              ),
            ),
            ArmorComparisonSection(
              game: game,
              initialItemId: widget.initialItemId,
            ),
            for (final group in grouped.entries)
              ExpansionTile(
                title: Text(
                  items[group.key] ??
                      t(
                        'Unidentified armor piece',
                        'Pieza de armadura sin identificar',
                        'Неопознанная часть брони',
                        'Peça de armadura não identificada',
                      ),
                ),
                subtitle: Text('× ${group.value.length}'),
                children: [
                  for (final copy in group.value)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ListTile(
                          leading: Checkbox(
                            value: copy.equipped,
                            semanticLabel: t(
                              'Equipped',
                              'Equipado',
                              'Экипировано',
                              'Equipado',
                            ),
                            onChanged: (value) => update([
                              for (final row in copies)
                                if (row.id == copy.id)
                                  row.withEquipped(value ?? false)
                                else
                                  row,
                            ]),
                          ),
                          title: Text(
                            t(
                              'Personal copy',
                              'Copia propia',
                              'Личная копия',
                              'Cópia pessoal',
                            ),
                          ),
                          trailing: PopupMenuButton<String>(
                            onSelected: (action) => update(
                              action == 'duplicate'
                                  ? [
                                      ...copies,
                                      copy.duplicate(
                                        DateTime.now().microsecondsSinceEpoch
                                            .toString(),
                                      ),
                                    ]
                                  : copies
                                        .where((row) => row.id != copy.id)
                                        .toList(),
                            ),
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
                        if (game == 'g1')
                          FutureBuilder<G1ArmorCatalog>(
                            future: G1ArmorRepository.load(),
                            builder: (context, snapshot) {
                              final piece = snapshot.data?.piece(copy.itemId);
                              if (piece == null ||
                                  piece['canEnhance'] != true) {
                                return const SizedBox.shrink();
                              }
                              final routes = (piece['routes'] as List)
                                  .cast<String>();
                              void configure(int level, String? route) =>
                                  update([
                                    for (final row in copies)
                                      if (row.id == copy.id)
                                        row.withConfiguration(level, route)
                                      else
                                        row,
                                  ]);
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    DropdownButtonFormField<int>(
                                      key: ValueKey(
                                        'level-${copy.id}-${copy.level}',
                                      ),
                                      initialValue: copy.level.clamp(0, 9),
                                      decoration: InputDecoration(
                                        labelText: t(
                                          'Upgrade level',
                                          'Nivel de mejora',
                                          'Уровень улучшения',
                                          'Nível de melhoria',
                                        ),
                                      ),
                                      items: [
                                        for (var level = 0; level <= 9; level++)
                                          DropdownMenuItem(
                                            value: level,
                                            child: Text('+$level'),
                                          ),
                                      ],
                                      onChanged: (v) {
                                        if (v != null) {
                                          configure(
                                            v,
                                            v < 6 ? null : copy.route,
                                          );
                                        }
                                      },
                                    ),
                                    if (copy.level >= 6 && routes.isNotEmpty)
                                      DropdownButtonFormField<String>(
                                        key: ValueKey(
                                          'route-${copy.id}-${copy.route}',
                                        ),
                                        initialValue:
                                            routes.contains(copy.route)
                                            ? copy.route
                                            : null,
                                        decoration: InputDecoration(
                                          labelText: t(
                                            'Upgrade path',
                                            'Ruta de mejora',
                                            'Путь улучшения',
                                            'Rota de melhoria',
                                          ),
                                        ),
                                        items: [
                                          for (final route in routes)
                                            DropdownMenuItem(
                                              value: route,
                                              child: Text(
                                                armorRouteName(route, language),
                                              ),
                                            ),
                                        ],
                                        onChanged: (v) =>
                                            configure(copy.level, v),
                                      ),
                                    G1ArmorDetails(
                                      id: copy.itemId,
                                      route: copy.level >= 6
                                          ? copy.route
                                          : null,
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                      ],
                    ),
                ],
              ),
          ],
        );
      },
    ),
  );
}
