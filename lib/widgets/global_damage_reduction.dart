import 'package:flutter/material.dart';

import '../models/enemy.dart';
import '../i18n/pt_br_overlay.dart';

/// La reducción global se presenta por separado sin modificar el catálogo.
BonusInfo? globalDamageReduction(Iterable<BonusInfo> bonuses) {
  for (final bonus in bonuses) {
    if (bonus.type == 'all' && bonus.bonusPct > 0) return bonus;
  }
  return null;
}

List<BonusInfo> specificResistances(Iterable<BonusInfo> bonuses) =>
    bonuses.where((b) => b.type != 'all' || b.bonusPct <= 0).toList();

class GlobalDamageReductionNotice extends StatelessWidget {
  const GlobalDamageReductionNotice({
    super.key,
    required this.bonus,
    required this.language,
    this.condition,
    this.healthThreshold,
  });

  final BonusInfo bonus;
  final String language;
  final String? condition;
  final int? healthThreshold;

  String t(String en, String es, String ru) => PtBrOverlay.surfacePresentation(
    'lib/widgets/global_damage_reduction.dart',
    language,
    en,
    switch (language) {
      'es' => es,
      'ru' => ru,
      _ => en,
    },
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      child: Card(
        color: colors.secondaryContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.outline),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Icon(
                  Icons.shield_outlined,
                  color: colors.onSecondaryContainer,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t(
                        'Resistant enemy',
                        '¡Enemigo resistente!',
                        'Устойчивый противник',
                      ),
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: colors.onSecondaryContainer,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      '${t('Global damage reduction', 'Reducción global del daño', 'Общее снижение урона')} · -${bonus.bonusPct}%',
                      style: TextStyle(
                        color: colors.onSecondaryContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (condition != null && condition!.isNotEmpty)
                      Text(
                        condition!,
                        style: TextStyle(color: colors.onSecondaryContainer),
                      ),
                    if (healthThreshold != null)
                      Text(
                        '${t('Phase health threshold', 'Umbral de salud de fase', 'Порог здоровья фазы')} · $healthThreshold%',
                        style: TextStyle(color: colors.onSecondaryContainer),
                      ),
                    Text(
                      t(
                        'Applies across damage types. Specific resistances are listed separately.',
                        'Abarca los tipos de daño. Las resistencias específicas se muestran por separado.',
                        'Действует на типы урона. Частные сопротивления указаны отдельно.',
                      ),
                      style: TextStyle(color: colors.onSecondaryContainer),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
