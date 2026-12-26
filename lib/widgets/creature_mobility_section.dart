import 'package:flutter/material.dart';

import '../i18n/ui_text.dart';
import '../models/creature_combat_context.dart';
import '../services/creature_mobility.dart';
import '../services/weapon_simulation_recommendations.dart';

class MobilityLabel extends StatelessWidget {
  const MobilityLabel({super.key, required this.mobility});
  final CreatureMobility mobility;

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    String t(String en, String es, String ru, String pt) =>
        uiText(lang, en, es, ru, pt);
    final (asset, label) = switch (mobility.level) {
      MobilityLevel.verySlow => (
        'very_slow',
        t('Very slow', 'Muy lento', 'Очень медленный', 'Muito lento'),
      ),
      MobilityLevel.slow => ('slow', t('Slow', 'Lento', 'Медленный', 'Lento')),
      MobilityLevel.medium => (
        'medium',
        t('Medium', 'Medio', 'Средний', 'Médio'),
      ),
      MobilityLevel.fast => ('fast', t('Fast', 'Rápido', 'Быстрый', 'Rápido')),
      MobilityLevel.veryFast => (
        'very_fast',
        t('Very fast', 'Muy rápido', 'Очень быстрый', 'Muito rápido'),
      ),
      MobilityLevel.extremelyFast => (
        'extremely_fast',
        t(
          'Extremely fast',
          'Demasiado rápido',
          'Чрезвычайно быстрый',
          'Extremamente rápido',
        ),
      ),
    };
    final mode = switch (mobility.mode) {
      MobilityMode.ground => t('Ground running', 'Carrera terrestre', 'Бег по земле', 'Corrida terrestre'),
      MobilityMode.water => t('Swimming', 'Natación', 'Плавание', 'Natação'),
      MobilityMode.flight => t('Flight', 'Vuelo', 'Полёт', 'Voo'),
      MobilityMode.walk => t('Walking', 'Caminar', 'Шаг', 'Caminhada'),
      MobilityMode.sprint => t('Running', 'Carrera', 'Бег', 'Corrida'),
      MobilityMode.swim => t('Swimming', 'Natación', 'Плавание', 'Natação'),
      MobilityMode.swimSprint => t(
        'Fast swimming',
        'Natación rápida',
        'Быстрое плавание',
        'Natação rápida',
      ),
      MobilityMode.fly => t('Flying', 'Vuelo', 'Полёт', 'Voo'),
      MobilityMode.flySprint => t(
        'Fast flight',
        'Vuelo rápido',
        'Быстрый полёт',
        'Voo rápido',
      ),
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Image.asset(
        'assets/mobility/aphid_speed_$asset.png',
        width: 40,
        height: 40,
        cacheWidth: 80,
        cacheHeight: 80,
        excludeFromSemantics: true,
      ),
      title: Text(label),
      subtitle: Text(mode),
    );
  }
}

class CreatureMobilitySection extends StatefulWidget {
  const CreatureMobilitySection({super.key, required this.combat});
  final CreatureCombatContext combat;
  @override
  State<CreatureMobilitySection> createState() =>
      _CreatureMobilitySectionState();
}

class _CreatureMobilitySectionState extends State<CreatureMobilitySection> {
  late Future<List<CreatureMobility>> future = load();
  static final cache = <String, Future<List<CreatureMobility>>>{};

  Future<List<CreatureMobility>> load() {
    final c = widget.combat;
    return cache.putIfAbsent(c.identity, () async {
      if (c.enemy.game == 'g1') {
        return c.isVariant ? const [] : CreatureMobility.g1(c.enemy.id);
      }
      if (c.enemy.game != 'g2') return const [];
      final player =
          (await WeaponSimulationRepository.constants('g2'))['player'] as Map;
      if (c.isVariant) {
        final profile = (await WeaponSimulationRepository.variantProfiles())
            .resolve(
              c.enemy.id,
              encounterId: c.encounter?.id,
              infusionId: c.infusion?.id,
            );
        if (profile == null) return const [];
        return CreatureMobility.g2(
          profile.movement,
          profile.data['navigation'] as Map? ?? const {},
          player,
        );
      }
      final base = await WeaponSimulationRepository.encounter('g2', c.enemy.id);
      final media = base['contextRequired'] == true
          ? (base['availableMedia'] as List).cast<String>()
          : <String?>[null];
      final result = <CreatureMobility>[];
      for (final medium in media) {
        final model = medium == null
            ? base
            : await WeaponSimulationRepository.encounter(
                'g2',
                c.enemy.id,
                medium,
              );
        final movement = model['movement'] as Map? ?? const {};
        final navigation = {
          'bCanFly': model['fly'] == true,
          'bCanSwim': model['medium'] == 'underwater',
          'ground': model['fly'] != true && model['medium'] == 'surface',
        };
        result.addAll(CreatureMobility.g2(movement, navigation, player));
      }
      return result;
    });
  }

  @override
  void didUpdateWidget(covariant CreatureMobilitySection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.combat.identity != widget.combat.identity) future = load();
  }

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    return FutureBuilder<List<CreatureMobility>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SizedBox.shrink();
        }
        final rows = snapshot.data ?? const <CreatureMobility>[];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              uiText(
                lang,
                'Mobility',
                'Movilidad',
                'Подвижность',
                'Mobilidade',
              ),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (rows.isNotEmpty)
              Text(uiText(lang,
                'Levels compare the same movement mode with its reference.',
                'Cada nivel compara el mismo modo de movimiento con su referencia.',
                'Уровни сравнивают один режим движения с его эталоном.',
                'Cada nível compara o mesmo modo de movimento com sua referência.')),
            if (rows.isEmpty)
              Text(
                uiText(
                  lang,
                  'Comparable movement data unavailable',
                  'Sin datos de movimiento comparables',
                  'Нет сопоставимых данных движения',
                  'Dados de movimento comparáveis indisponíveis',
                ),
              ),
            for (final row in rows) MobilityLabel(mobility: row),
          ],
        );
      },
    );
  }
}
