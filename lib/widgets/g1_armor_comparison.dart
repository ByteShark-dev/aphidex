import 'package:flutter/material.dart';

import '../data/g1_armor_repository.dart';
import '../data/g1_catalog_repository.dart';
import '../i18n/ui_text.dart';

class G1ArmorComparison extends StatefulWidget {
  const G1ArmorComparison({super.key, this.initialItemId});
  final String? initialItemId;
  @override
  State<G1ArmorComparison> createState() => _G1ArmorComparisonState();
}

class _G1ArmorComparisonState extends State<G1ArmorComparison> {
  String? left, right;
  late final future = Future.wait<Object>([
    G1ArmorRepository.load(),
    G1CatalogRepository.load(),
  ]);

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    String t(String en, String es, String ru, String pt) =>
        uiText(lang, en, es, ru, pt);
    return FutureBuilder<List<Object>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Text(
            t(
              'Armor data unavailable',
              'Datos de armadura no disponibles',
              'Данные брони недоступны',
              'Dados de armadura indisponíveis',
            ),
          );
        }
        if (!snapshot.hasData) return const LinearProgressIndicator();
        final armor = snapshot.data![0] as G1ArmorCatalog;
        final catalog = snapshot.data![1] as G1CatalogData;
        final names = {
          for (final item in catalog.items)
            if (armor.piece(item['id'].toString()) != null &&
                armor.piece(item['id'].toString())!['petEquipment'] != true)
              item['id'].toString(): G1CatalogData.name(item, lang),
        };
        if (names.length < 2) return const SizedBox.shrink();
        final a = names.containsKey(left)
            ? left!
            : names.containsKey(widget.initialItemId)
            ? widget.initialItemId!
            : names.keys.first;
        final b = names.containsKey(right)
            ? right!
            : names.keys.firstWhere((id) => id != a);
        Widget column(String id, ValueChanged<String?> change) {
          final p = armor.piece(id)!['protection'] as Map;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: id,
                key: ValueKey(id),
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
                  for (final e in names.entries)
                    DropdownMenuItem(
                      value: e.key,
                      child: Text(e.value, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: change,
              ),
              Text(
                '${t('Flat reduction', 'Reducción fija', 'Фиксированное снижение', 'Redução fixa')} · ${p['flat']}',
              ),
              Text(
                '${t('Percentage reduction', 'Reducción porcentual', 'Процентное снижение', 'Redução percentual')} · ${((p['fraction'] as num) * 100).toStringAsFixed(2)}%',
              ),
              Text(
                '${t('Durability', 'Durabilidad', 'Прочность', 'Durabilidade')} · ${p['durability']}',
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
              Text(
                t(
                  'Base fields only. Effective protection by upgrade level is unverified.',
                  'Solo campos base. La protección efectiva por nivel no está verificada.',
                  'Только базовые поля. Защита по уровням улучшения не проверена.',
                  'Apenas campos base. A proteção por nível de melhoria não foi verificada.',
                ),
              ),
              ExpansionTile(
                title: Text(
                  t(
                    'Catalog set candidates',
                    'Conjuntos candidatos del catálogo',
                    'Предполагаемые комплекты каталога',
                    'Conjuntos candidatos del catálogo',
                  ),
                ),
                children: [
                  for (final set in armor.sets)
                    Text(
                      (set as List)
                          .map((id) => names[id])
                          .whereType<String>()
                          .join(' · '),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
