import 'package:flutter/material.dart';

import '../data/progression_repository.dart';
import 'native_item_label.dart';
import 'g1_ng_weapon_artwork.dart';
import '../i18n/pt_br_overlay.dart';
import '../i18n/ui_text.dart';

String progressionText(String language, String en, String es, String ru) =>
    PtBrOverlay.surfacePresentation(
      'lib/widgets/progression_sections.dart',
      language,
      en,
      switch (language) {
        'es' => es,
        'ru' => ru,
        _ => en,
      },
    );

String ngMinimum(String language, Object? level) =>
    progressionText(
      language,
      'Available from NG+',
      'Disponible desde NG+',
      'Доступно с NG+',
    ) +
    level.toString();

class RecipeUnlockSection extends StatelessWidget {
  const RecipeUnlockSection({
    super.key,
    required this.game,
    required this.itemId,
    required this.language,
    this.onLocation,
    this.onDefense,
    this.hideWhenUnknown = false,
    this.knownSiteIds = const {},
  });

  final String game;
  final String itemId;
  final String language;
  final ValueChanged<Map>? onLocation;
  final ValueChanged<String>? onDefense;
  final bool hideWhenUnknown;
  final Set<String> knownSiteIds;

  String t(String en, String es, String ru) =>
      progressionText(language, en, es, ru);

  @override
  Widget build(BuildContext context) {
    final cached = ProgressionRepository.cached;
    if (cached != null) return _content(context, cached);
    return FutureBuilder<ProgressionData>(
      future: ProgressionRepository.load(),
      builder: (context, snapshot) => snapshot.hasData
          ? _content(context, snapshot.data!)
          : const SizedBox.shrink(),
    );
  }

  Widget _content(BuildContext context, ProgressionData data) {
    final rows = data.recipes(game, itemId);
    if (rows.isEmpty) {
      if (hideWhenUnknown) return const SizedBox.shrink();
      return Text(
        t(
          'Recipe unlock not verified.',
          'Desbloqueo de receta sin verificar.',
          'Способ открытия рецепта не подтверждён.',
        ),
      );
    }
    String name(Object? id) => data.name(id.toString(), language);
    // The G1 recipe note unlocks KatanaSpicy through the Coaltana defense.
    String? defenseFor(Map method) =>
        game == 'g1' &&
            itemId == 'grounded1:item:KatanaSpicy' &&
            method['sourceItemId'] == 'grounded1:item:RecipeSpicyKatana'
        ? 'g1_spicy_coaltana_event'
        : null;
    String method(Map m) => switch (m['method']) {
      'analyze_resource' =>
        '${t('Analyze', 'Analizar', 'Проанализировать')} · ${name(m['sourceItemId'])}',
      'pickup_self_unlock' => t(
        'Acquire this item',
        'Obtener este objeto',
        'Получить этот предмет',
      ),
      'pickup_other_item_or_note' =>
        defenseFor(m) != null
            ? uiText(
                language,
                'Complete the Spicy Coaltana defense',
                'Completa la defensa de Brasatana picante',
                'Завершите оборону «Острая угольная катана»',
                'Conclua a defesa da Carvana Picante',
              )
            : '${t('Pick up document or item', 'Recoger documento u objeto', 'Подобрать документ или предмет')}${(data.raw['names'] as Map).containsKey(m['sourceItemId']) ? ' · ${name(m['sourceItemId'])}' : ''}',
      'brainpower' =>
        t('Research', 'Investigación', 'Исследование') +
            (m['researchPointThreshold'] != null
                ? ' · ${m['researchPointThreshold']}'
                : ''),
      'technology_shop' => [
        game == 'g1'
            ? 'BURG.L'
            : t('Science terminal', 'Terminal de ciencia', 'Научный терминал'),
        if (m['cost'] != null)
          '${m['cost']} ${t('science points', 'puntos de ciencia', 'научных очков')}',
        if ((m['requiredNewGamePlusTier'] as num? ?? 0) > 0)
          ngMinimum(language, m['requiredNewGamePlusTier']),
        if ((m['requiredTechTreeUnlocks'] as num? ?? 0) > 0)
          '${t('Required prior unlocks', 'Desbloqueos previos requeridos', 'Требуемые предыдущие открытия')} · ${m['requiredTechTreeUnlocks']}',
        for (final chip in (m['chipItemIds'] as List? ?? const [])) name(chip),
      ].join(' · '),
      _ => t('Unverified method', 'Método sin verificar', 'Метод не проверен'),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          t(
            'How to unlock the recipe',
            'Cómo desbloquear la receta',
            'Как открыть рецепт',
          ),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        if (game != 'g1')
          Text(
            t(
              'Alternative methods where listed. In-game availability is unverified.',
              'Métodos alternativos cuando se listan. Disponibilidad en partida sin verificar.',
              'Перечислены альтернативные способы. Доступность в игре не проверена.',
            ),
          ),
        for (final row in rows) ...[
          if (rows.length > 1)
            Text(
              '${t('Recipe option', 'Opción de receta', 'Вариант рецепта')} · ${rows.indexOf(row) + 1}',
            ),
          if ((row['methods'] as List).isEmpty)
            Text(
              t(
                'Unlock method unknown',
                'Método desconocido',
                'Способ открытия неизвестен',
              ),
            ),
          for (final m in (row['methods'] as List).cast<Map>()) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (m['sourceItemId'] is String) ...[
                  NativeItemIcon(
                    game: game,
                    itemId: m['sourceItemId'] as String,
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(child: Text('• ${method(m)}')),
              ],
            ),
            if (onDefense != null && defenseFor(m) != null)
              TextButton.icon(
                onPressed: () => onDefense!(defenseFor(m)!),
                icon: const Icon(Icons.shield_outlined),
                label: Text(
                  uiText(
                    language,
                    'View defense',
                    'Ver defensa',
                    'Открыть оборону',
                    'Ver defesa',
                  ),
                ),
              ),
            if (onLocation != null && m['sourceItemId'] is String)
              for (final loc in data.locations(
                game,
                m['sourceItemId'] as String,
              ))
                if (knownSiteIds.contains(loc['locationId']) ||
                    loc['targetId'] is String)
                  TextButton.icon(
                    onPressed: () => onLocation!(loc),
                    icon: const Icon(Icons.map_outlined),
                    label: Text(
                      t(
                        'Possible source on map',
                        'Fuente posible en el mapa',
                        'Возможный источник на карте',
                      ),
                    ),
                  ),
          ],
        ],
      ],
    );
  }
}

class G1ProgressionLoot extends StatelessWidget {
  const G1ProgressionLoot({
    super.key,
    required this.creatureId,
    required this.language,
  });
  final String creatureId;
  final String language;

  @override
  Widget build(BuildContext context) => FutureBuilder<ProgressionData>(
    future: ProgressionRepository.load(),
    builder: (context, snapshot) {
      if (!snapshot.hasData) return const SizedBox.shrink();
      final data = snapshot.data!;
      final rows = data.loot(creatureId);
      if (rows.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            progressionText(
              language,
              'Possible NG+ loot',
              'Botín NG+ posible',
              'Возможная добыча NG+',
            ),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(
            progressionText(
              language,
              'Static loot entries. Creature spawn is not NG+ exclusive.',
              'Entradas estáticas. La aparición de la criatura no es exclusiva de NG+.',
              'Статические записи. Появление существа не является эксклюзивным для NG+.',
            ),
          ),
          for (final row in rows)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Image.asset(
                'assets/g1/ngplus_tinted_toast.png',
                width: 28,
                height: 28,
              ),
              title: NativeItemLabel(
                game: 'g1',
                language: language,
                itemId: row['itemId'] as String,
                fallback: data.name(row['itemId'] as String, language),
              ),
              subtitle: Text(ngMinimum(language, row['minNgPlus'])),
            ),
        ],
      );
    },
  );
}

class G1ProgressionOverview extends StatelessWidget {
  const G1ProgressionOverview({super.key, required this.language});
  final String language;

  @override
  Widget build(BuildContext context) => FutureBuilder<ProgressionData>(
    future: ProgressionRepository.load(),
    builder: (context, snapshot) {
      if (!snapshot.hasData) return const SizedBox.shrink();
      final raw =
          (snapshot.data!.raw['progressionG1'] as Map)['globalRaw'] as Map;
      String t(String en, String es, String ru) =>
          progressionText(language, en, es, ru);
      return ExpansionTile(
        leading: Image.asset(
          'assets/g1/ngplus_tinted_toast.png',
          width: 28,
          height: 28,
        ),
        title: const Text('NG+'),
        children: [
          Text(
            t(
              'Native parameters. Runtime formulas are unverified.',
              'Parámetros nativos. Fórmulas en partida sin verificar.',
              'Исходные параметры. Формулы в игре не проверены.',
            ),
          ),
          Text(
            '${t('Enemy health multiplier', 'Multiplicador de salud enemiga', 'Множитель здоровья врагов')} · ${raw['EnemyHealthMultiplier']}',
          ),
          Text(
            '${t('Enemy damage multiplier', 'Multiplicador de daño enemigo', 'Множитель урона врагов')} · ${raw['EnemyDamageMultiplier']}',
          ),
          Text(
            '${t('Enemy damage increment', 'Incremento de daño enemigo', 'Прибавка урона врагов')} · ${raw['EnemyDamageIncrement']}',
          ),
        ],
      );
    },
  );
}

class G1ItemProgression extends StatelessWidget {
  const G1ItemProgression({
    super.key,
    required this.itemId,
    required this.language,
  });
  final String itemId;
  final String language;

  @override
  Widget build(BuildContext context) => FutureBuilder<ProgressionData>(
    future: ProgressionRepository.load(),
    builder: (context, snapshot) {
      if (!snapshot.hasData) return const SizedBox.shrink();
      final conditions = (snapshot.data!.raw['siteConditionsG1'] as Map).values
          .cast<List>()
          .expand((rows) => rows.cast<Map>())
          .where((row) => row['itemId'] == itemId)
          .toList();
      final recipeLevel = g1NgWeaponRecipeLevels[itemId.split(':').last];
      if (recipeLevel != null) {
        return Row(
          children: [
            Image.asset(
              'assets/g1/ngplus_tinted_toast.png',
              width: 24,
              height: 24,
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(ngMinimum(language, recipeLevel))),
          ],
        );
      }
      if (conditions.isEmpty) return const SizedBox.shrink();
      return Row(
        children: [
          Image.asset(
            'assets/g1/ngplus_tinted_toast.png',
            width: 24,
            height: 24,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(ngMinimum(language, conditions.first['minNgPlus'])),
          ),
        ],
      );
    },
  );
}
