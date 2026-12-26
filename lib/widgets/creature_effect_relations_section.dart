import 'package:flutter/material.dart';

import '../data/creature_effect_relations.dart';
import '../data/enemy_repository.dart';
import '../i18n/ui_text.dart';
import '../models/enemy_index_entry.dart';
import '../screens/enemy_detail_screen.dart';

class CreatureEffectRelationsSection extends StatefulWidget {
  const CreatureEffectRelationsSection({super.key, required this.effectId});
  final String effectId;

  @override
  State<CreatureEffectRelationsSection> createState() =>
      _CreatureEffectRelationsSectionState();
}

class _CreatureEffectRelationsSectionState
    extends State<CreatureEffectRelationsSection> {
  Future<
    ({
      List<CreatureEffectRelation> relations,
      Map<String, EnemyIndexEntry> creatures,
    })
  >?
  future;
  String? language;
  final Map<String, int> limits = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final lang = Localizations.localeOf(context).languageCode;
    if (language != lang) {
      language = lang;
      if (future != null) {
        future = CreatureEffectRelationsRepository.forDisplay(
          widget.effectId,
          lang,
        );
      }
    }
  }

  @override
  void didUpdateWidget(covariant CreatureEffectRelationsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.effectId != widget.effectId && future != null) {
      future = CreatureEffectRelationsRepository.forDisplay(
        widget.effectId,
        language!,
      );
    }
  }

  String t(String en, String es, String ru, String pt) =>
      uiText(language!, en, es, ru, pt);

  String kind(String value) => switch (value) {
    'weakness' => t('Weakness', 'Debilidad', 'Слабость', 'Fraqueza'),
    'resistance' => t(
      'Resistance',
      'Resistencia',
      'Сопротивление',
      'Resistência',
    ),
    _ => t('Immunity', 'Inmunidad', 'Иммунитет', 'Imunidade'),
  };

  String origin(CreatureEffectRelation r) {
    final scope = switch (r.scope) {
      'encounter' => t('Encounter', 'Encuentro', 'Встреча', 'Encontro'),
      'infusion' => t('Infusion', 'Infusión', 'Усиление', 'Infusão'),
      _ => t('Base', 'Base', 'Базовый', 'Base'),
    };
    final source = switch (r.origin) {
      'catalog' => t('Catalog', 'Catálogo', 'Каталог', 'Catálogo'),
      'native_actor' => t(
        'Actor source',
        'Fuente del actor',
        'Источник актора',
        'Fonte do ator',
      ),
      'native_affinity' => t(
        'Affinity source',
        'Fuente de afinidad',
        'Источник сродства',
        'Fonte da afinidade',
      ),
      'native_ogreDefault' => t(
        'Default I.R.G.O. source',
        'Fuente I.R.G.O. predeterminada',
        'Источник I.R.G.O. по умолчанию',
        'Fonte padrão I.R.G.O.',
      ),
      _ => t(
        'Static source',
        'Fuente estática',
        'Статический источник',
        'Fonte estática',
      ),
    };
    return '$scope · $source';
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: Text(
      t(
        'Creature relations',
        'Relaciones de criaturas',
        'Связи существ',
        'Relações de criaturas',
      ),
    ),
    onExpansionChanged: (expanded) {
      if (expanded && future == null) {
        setState(() {
          future = CreatureEffectRelationsRepository.forDisplay(
            widget.effectId,
            language!,
          );
        });
      }
    },
    children: [if (future != null) _content(context)],
  );

  Widget _content(BuildContext context) => FutureBuilder(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Text(
          t(
            'Creature relations could not be loaded.',
            'No se pudieron cargar las relaciones de criaturas.',
            'Не удалось загрузить связи существ.',
            'Não foi possível carregar as relações de criaturas.',
          ),
        );
      }
      if (!snapshot.hasData) return const LinearProgressIndicator();
      final data = snapshot.data!;
      final rows = data.relations
          .where((r) => data.creatures.containsKey(r.creatureId))
          .toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t(
              'Catalog coverage may be incomplete.',
              'La cobertura del catálogo puede ser incompleta.',
              'Данные каталога могут быть неполными.',
              'A cobertura do catálogo pode estar incompleta.',
            ),
          ),
          if (rows.length != data.relations.length)
            Text(
              t(
                'Some creature entries could not be resolved.',
                'No se pudieron resolver algunas fichas de criaturas.',
                'Некоторые карточки существ не найдены.',
                'Algumas fichas de criaturas não foram encontradas.',
              ),
            ),
          if (data.relations.isEmpty)
            Text(
              t(
                'No recorded relations.',
                'Sin relaciones registradas.',
                'Связей не записано.',
                'Sem relações registradas.',
              ),
            ),
          for (final game in ['g1', 'g2'])
            if (rows.any((r) => r.game == game))
              ExpansionTile(
                title: Text(game == 'g1' ? 'Grounded' : 'Grounded 2'),
                children: [
                  for (final r
                      in rows
                          .where((r) => r.game == game)
                          .take(limits[game] ?? 20))
                    _relationTile(context, r, data.creatures[r.creatureId]!),
                  if (rows.where((r) => r.game == game).length >
                      (limits[game] ?? 20))
                    TextButton(
                      onPressed: () => setState(
                        () => limits[game] = (limits[game] ?? 20) + 20,
                      ),
                      child: Text(
                        t(
                          'Show more',
                          'Mostrar más',
                          'Показать ещё',
                          'Mostrar mais',
                        ),
                      ),
                    ),
                ],
              ),
        ],
      );
    },
  );

  Widget _relationTile(
    BuildContext context,
    CreatureEffectRelation r,
    EnemyIndexEntry entry,
  ) {
    final detail = r.scope == 'base'
        ? null
        : EnemyRepository.loadDetail(r.game, r.creatureId, language!);
    return FutureBuilder(
      future: detail,
      builder: (context, snapshot) {
        final enemy = snapshot.data;
        final variantName = r.scope == 'encounter'
            ? enemy?.encounterVariants
                  .where((v) => v.id == r.variantId)
                  .firstOrNull
                  ?.name
                  .resolve(language!)
            : r.scope == 'infusion'
            ? enemy?.infusions
                  .where((v) => v.id == r.variantId)
                  .firstOrNull
                  ?.name
                  .resolve(language!)
            : null;
        return ListTile(
          title: Text(entry.name),
          subtitle: Text(
            [
              kind(r.kind),
              if (r.percent != null)
                '${r.percent!.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')}%',
              origin(r),
              ?variantName,
              if (r.conditional)
                t('Conditional', 'Condicional', 'Условный', 'Condicional'),
            ].join(' · '),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => EnemyDetailScreen(
                summary: entry,
                initialGame: r.game,
                initialCombat: true,
                initialEncounterId: r.scope == 'encounter' ? r.variantId : null,
                initialInfusionId: r.scope == 'infusion' ? r.variantId : null,
              ),
            ),
          ),
        );
      },
    );
  }
}
