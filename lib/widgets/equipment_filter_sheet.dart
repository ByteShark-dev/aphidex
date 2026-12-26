import 'package:flutter/material.dart';

import '../data/equipment_filters.dart';
import '../data/equipment_presentation.dart';
import '../i18n/ui_text.dart';
import '../models/equipment.dart';

class EquipmentFilterSheet extends StatefulWidget {
  const EquipmentFilterSheet({
    super.key,
    required this.catalog,
    required this.initial,
    required this.language,
  });
  final EquipmentCatalog catalog;
  final EquipmentFilters initial;
  final String language;

  @override
  State<EquipmentFilterSheet> createState() => _EquipmentFilterSheetState();
}

class _EquipmentFilterSheetState extends State<EquipmentFilterSheet> {
  late String domain = widget.initial.domain;
  late String tier = widget.initial.tier;
  late String damage = widget.initial.damage;
  late String hands = widget.initial.hands;
  late String compatible = widget.initial.compatible;
  late String acquisition = widget.initial.acquisition;
  String t(String en, String es, String ru, String pt) =>
      uiText(widget.language, en, es, ru, pt);

  Widget field(
    String label,
    String value,
    Map<String, String> choices,
    ValueChanged<String> change,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      items: [
        DropdownMenuItem(
          value: '',
          child: Text(t('Any', 'Cualquiera', 'Любой', 'Qualquer')),
        ),
        for (final entry in choices.entries)
          DropdownMenuItem(value: entry.key, child: Text(entry.value)),
      ],
      onChanged: (value) => setState(() => change(value ?? '')),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final items = widget.catalog.items;
    final tiers = items.map((v) => v.tier).whereType<int>().toSet().toList()
      ..sort();
    final damageTypes = {
      for (final item in items)
        for (final attack in item.attacks) ...[
          if (attack.physical != null && attack.physical!.isNotEmpty)
            attack.physical!,
          if (attack.element != null && attack.element!.isNotEmpty)
            attack.element!,
        ],
    }.toList()..sort();
    final methods = {
      for (final item in items) ...item.acquisition.methods,
    }.toList()..sort();
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              t(
                'Equipment filters',
                'Filtros de equipo',
                'Фильтры снаряжения',
                'Filtros de equipamento',
              ),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            field(
              t('Category', 'Categoría', 'Категория', 'Categoria'),
              domain,
              {
                for (final d in EquipmentDomain.values)
                  d.name: EquipmentPresentation.typeLabel(
                    d.name,
                    widget.language,
                  ),
              },
              (v) => domain = v,
            ),
            field(t('Tier', 'Tier', 'Уровень', 'Tier'), tier, {
              for (final v in tiers) '$v': '$v',
            }, (v) => tier = v),
            field(
              t('Damage type', 'Tipo de daño', 'Тип урона', 'Tipo de dano'),
              damage,
              {
                for (final v in damageTypes)
                  v: EquipmentPresentation.effectLabel(v, widget.language),
              },
              (v) => damage = v,
            ),
            field(t('Hands', 'Manos', 'Хват', 'Mãos'), hands, {
              'one': t('One handed', 'Una mano', 'Одноручное', 'Uma mão'),
              'two': t('Two handed', 'Dos manos', 'Двуручное', 'Duas mãos'),
            }, (v) => hands = v),
            field(
              t(
                'Compatibility',
                'Compatibilidad',
                'Совместимость',
                'Compatibilidade',
              ),
              compatible,
              {
                'shield': t(
                  'Weapons compatible with shields',
                  'Armas compatibles con escudos',
                  'Оружие со щитом',
                  'Armas compatíveis com escudos',
                ),
              },
              (v) => compatible = v,
            ),
            field(
              t('Acquisition', 'Adquisición', 'Получение', 'Aquisição'),
              acquisition,
              {
                for (final v in methods)
                  v: EquipmentPresentation.acquisitionMethod(
                    v,
                    widget.language,
                  ),
                'unresolved': t(
                  'Unverified',
                  'Sin verificar',
                  'Не подтверждено',
                  'Não verificado',
                ),
              },
              (v) => acquisition = v,
            ),
            Row(
              children: [
                TextButton(
                  onPressed: () =>
                      Navigator.pop(context, const EquipmentFilters()),
                  child: Text(t('Clear', 'Limpiar', 'Сбросить', 'Limpar')),
                ),
                const Spacer(),
                FilledButton(
                  onPressed: () => Navigator.pop(
                    context,
                    EquipmentFilters(
                      domain: domain,
                      tier: tier,
                      damage: damage,
                      hands: hands,
                      compatible: compatible,
                      acquisition: acquisition,
                    ),
                  ),
                  child: Text(t('Apply', 'Aplicar', 'Применить', 'Aplicar')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
