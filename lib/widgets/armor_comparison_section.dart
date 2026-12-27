import 'package:flutter/material.dart';

import '../data/content_repositories.dart';
import '../i18n/pt_br_overlay.dart';
import '../i18n/ui_text.dart';
import '../models/equipment.dart';
import 'g1_armor_comparison.dart';

/// Solo campos base identificados en el catálogo. No calcula la reducción
/// efectiva ni extrapola niveles de mejora.
class ArmorProtectionSnapshot {
  const ArmorProtectionSnapshot(this.item, this.flat, this.fraction);
  final EquipmentItem item;
  final double flat, fraction;

  static ArmorProtectionSnapshot? fromItem(EquipmentItem item) {
    if (item.domain != EquipmentDomain.armor) return null;
    final protection = item.raw['protection'] as Map?;
    final flat = protection?['flatDamageReductionRaw'];
    final fraction =
        protection?['percentageDamageReduction'] ??
        protection?['percentageDamageReductionRaw'];
    if (flat is! num ||
        fraction is! num ||
        !flat.isFinite ||
        !fraction.isFinite ||
        flat < 0 ||
        fraction < 0 ||
        fraction > 1) {
      return null;
    }
    return ArmorProtectionSnapshot(item, flat.toDouble(), fraction.toDouble());
  }
}

class ArmorComparisonSection extends StatefulWidget {
  const ArmorComparisonSection({
    super.key,
    required this.game,
    this.initialItemId,
  });
  final String game;
  final String? initialItemId;

  @override
  State<ArmorComparisonSection> createState() => _ArmorComparisonSectionState();
}

class _ArmorComparisonSectionState extends State<ArmorComparisonSection> {
  String? left, right;

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    String t(String en, String es, String ru, String pt) =>
        uiText(lang, en, es, ru, pt);
    return ExpansionTile(
      title: Text(
        t(
          'Compare armor',
          'Comparar armaduras',
          'Сравнить броню',
          'Comparar armaduras',
        ),
      ),
      children: [
        if (widget.game == 'g1')
          G1ArmorComparison(initialItemId: widget.initialItemId)
        else
          FutureBuilder<EquipmentCatalog>(
            future: EquipmentRepository.load(
              ptBrPreview: PtBrOverlay.isPreview(lang),
            ),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Text(
                  t(
                    'Armor data unavailable.',
                    'Datos de armadura no disponibles.',
                    'Данные брони недоступны.',
                    'Dados de armadura indisponíveis.',
                  ),
                );
              }
              if (!snapshot.hasData) return const LinearProgressIndicator();
              final values = snapshot.data!.items
                  .map(ArmorProtectionSnapshot.fromItem)
                  .whereType<ArmorProtectionSnapshot>()
                  .toList();
              if (values.length < 2) {
                return Text(
                  t(
                    'Not enough verified base values.',
                    'No hay suficientes valores base verificados.',
                    'Недостаточно проверенных базовых значений.',
                    'Não há valores base verificados suficientes.',
                  ),
                );
              }
              final ids = values.map((v) => v.item.id).toSet();
              final a = ids.contains(left)
                  ? left!
                  : ids.contains(widget.initialItemId)
                  ? widget.initialItemId!
                  : values.first.item.id;
              final b = ids.contains(right)
                  ? right!
                  : values.firstWhere((v) => v.item.id != a).item.id;
              Widget column(String id, ValueChanged<String?> change) {
                final selected = values.firstWhere((v) => v.item.id == id);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: id,
                      key: ValueKey('armor-$id'),
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: t(
                          'Armor piece',
                          'Pieza de armadura',
                          'Часть брони',
                          'Peça de armadura',
                        ),
                      ),
                      items: [
                        for (final v in values)
                          DropdownMenuItem(
                            value: v.item.id,
                            child: Text(
                              v.item.name.resolve(lang),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: change,
                    ),
                    Text(
                      '${t('Base flat value', 'Valor plano base', 'Базовое значение', 'Valor fixo base')} · ${selected.flat}',
                    ),
                    if (selected.item.raw['durability'] is num)
                      Text(
                        '${t('Durability', 'Durabilidad', 'Прочность', 'Durabilidade')} · ${selected.item.raw['durability']}',
                      ),
                    Text(
                      '${t('Base percentage field', 'Campo porcentual base', 'Базовое процентное поле', 'Campo percentual base')} · ${(selected.fraction * 100).toStringAsFixed(2)}%',
                    ),
                  ],
                );
              }

              return Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    column(a, (v) => setState(() => left = v)),
                    const SizedBox(height: 12),
                    column(b, (v) => setState(() => right = v)),
                    const SizedBox(height: 8),
                    Text(
                      t(
                        'Base catalog fields only. Effective formula and per-level upgrade values are unverified.',
                        'Solo campos base del catálogo. La fórmula efectiva y los valores por nivel de mejora no están verificados.',
                        'Показаны базовые поля каталога. Формула и значения по уровням улучшения не проверены.',
                        'Apenas campos base do catálogo. A fórmula efetiva e os valores por nível de melhoria não foram verificados.',
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }
}
