import 'package:flutter/material.dart';

import '../data/enemy_repository.dart';
import '../data/g2_taming_repository.dart';
import '../i18n/ui_text.dart';
import '../models/location.dart';
import '../screens/enemy_detail_screen.dart';
import '../screens/map_screen.dart';

String _t(BuildContext context, String en, String es, String ru, String pt) =>
    uiText(Localizations.localeOf(context).languageCode, en, es, ru, pt);

/// A guide for one mount. All item links and map points use their native IDs.
class G2TamingSection extends StatelessWidget {
  const G2TamingSection({super.key, required this.creatureId});
  final String creatureId;

  @override
  Widget build(BuildContext context) => FutureBuilder<G2TamingData>(
    initialData: G2TamingRepository.cached,
    future: G2TamingRepository.load(),
    builder: (context, snapshot) {
      final data = snapshot.data;
      final recipe = data?.recipe(creatureId);
      if (data == null || recipe == null) return const SizedBox.shrink();
      final lang = Localizations.localeOf(context).languageCode;
      final unlock = recipe['unlock'] as Map;
      final acquisition = recipe['acquisition'] as Map;
      final egg = recipe['eggId'] as String;
      Widget item(String id, [int? count]) => ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        leading: Image.asset(
          data.item(id)['icon'] as String,
          width: 40,
          height: 40,
          cacheWidth: 80,
          cacheHeight: 80,
        ),
        title: Text(data.name(id, lang)),
        trailing: count == null ? null : Text('×$count'),
      );
      void openMap() => MapNavigation.open(
        context,
        MapOpenRequest(
          target: MapTarget(MapTargetType.egg, creatureId),
          filter: MapFilter(type: MapTargetType.egg, targetId: creatureId),
          focus: const MapFocus(preferredLayer: MapLayer.surface),
        ),
      );
      Future<void> openCreature() async {
        final entries = await EnemyRepository.loadGame('g2', lang);
        final entry = entries
            .where((e) => e.id == acquisition['creatureId'])
            .firstOrNull;
        if (!context.mounted || entry == null) return;
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => EnemyDetailScreen(summary: entry),
          ),
        );
      }

      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _t(
                  context,
                  'Taming guide',
                  'Guía de domesticación',
                  'Руководство по приручению',
                  'Guia de domesticação',
                ),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(
                _t(
                  context,
                  'Egg source',
                  'Obtención del huevo',
                  'Где взять яйцо',
                  'Obtenção do ovo',
                ),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              item(egg),
              if (acquisition['kind'] == 'map_points') ...[
                Text(
                  _t(
                    context,
                    'Possible egg locations. Eggs may appear at different times.',
                    'Posibles ubicaciones de huevos. Pueden aparecer en distintos momentos.',
                    'Возможные места появления яиц. Они могут появляться в разное время.',
                    'Possíveis locais dos ovos. Eles podem aparecer em momentos diferentes.',
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: openMap,
                  icon: const Icon(Icons.map_outlined),
                  label: Text(
                    _t(
                      context,
                      'View egg locations',
                      'Ver ubicaciones de huevos',
                      'Показать места яиц',
                      'Ver locais dos ovos',
                    ),
                  ),
                ),
              ] else if (acquisition['kind'] == 'creature_loot') ...[
                Text(
                  _t(
                    context,
                    'Papa Toe Biter · 4 eggs · 100% drop',
                    'Papá chinche · 4 huevos · 100% de botín',
                    'Папа водяной клоп · 4 яйца · добыча 100%',
                    'Papai Barata-d’Água · 4 ovos · saque 100%',
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => MapNavigation.open(
                    context,
                    MapOpenRequest(
                      target: MapTarget(
                        MapTargetType.creature,
                        acquisition['creatureId'] as String,
                      ),
                      filter: MapFilter(
                        type: MapTargetType.creature,
                        targetId: acquisition['creatureId'] as String,
                      ),
                      focus: const MapFocus(preferredLayer: MapLayer.surface),
                    ),
                  ),
                  icon: const Icon(Icons.map_outlined),
                  label: Text(
                    _t(
                      context,
                      'View creature location',
                      'Ver ubicación de la criatura',
                      'Показать место существа',
                      'Ver local da criatura',
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: openCreature,
                  icon: const Icon(Icons.pets),
                  label: Text(
                    _t(
                      context,
                      'View creature',
                      'Ver criatura',
                      'Открыть существо',
                      'Ver criatura',
                    ),
                  ),
                ),
              ],
              const Divider(),
              Text(
                _t(
                  context,
                  'Unlock',
                  'Desbloqueo',
                  'Разблокировка',
                  'Desbloqueio',
                ),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              for (final id in (unlock['chipItemIds'] as List).cast<String>())
                item(id),
              Text(
                '${_t(context, 'Raw Science cost', 'Coste de ciencia bruta', 'Стоимость в грубой науке', 'Custo de Ciência Bruta')} · ${unlock['cost']}',
              ),
              const Divider(),
              Text(
                _t(
                  context,
                  'Hatchery ingredients',
                  'Ingredientes de la incubadora',
                  'Ингредиенты инкубатора',
                  'Ingredientes da incubadora',
                ),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              for (final ingredient
                  in (recipe['ingredients'] as List).cast<Map>())
                item(
                  ingredient['itemId'] as String,
                  ingredient['count'] as int,
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// Entry point from the existing Buggies category.
class G2TamingGuideScreen extends StatelessWidget {
  const G2TamingGuideScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _t(
            context,
            'Taming guide',
            'Guía de domesticación',
            'Руководство по приручению',
            'Guia de domesticação',
          ),
        ),
      ),
      body: FutureBuilder<List<Widget>>(
        future: () async {
          final data = await G2TamingRepository.load();
          final entries = await EnemyRepository.loadGame('g2', lang);
          return [
            for (final r in (data.raw['records'] as List).cast<Map>())
              for (final e in entries.where((e) => e.id == r['creatureId']))
                Builder(
                  builder: (context) => ListTile(
                    leading: Image.asset(
                      data.item(r['eggId'] as String)['icon'] as String,
                      width: 40,
                      height: 40,
                      cacheWidth: 80,
                      cacheHeight: 80,
                    ),
                    title: Text(e.name),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => EnemyDetailScreen(summary: e),
                      ),
                    ),
                  ),
                ),
          ];
        }(),
        builder: (context, snapshot) =>
            ListView(children: snapshot.data ?? const []),
      ),
    );
  }
}
