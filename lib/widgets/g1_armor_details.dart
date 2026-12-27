import 'package:flutter/material.dart';

import '../data/g1_armor_repository.dart';
import '../i18n/ui_text.dart';

String armorRouteName(String route, String lang) => switch (route) {
  'bulky' => uiText(lang, 'Bulky', 'Voluminosa', 'Прочная', 'Robusta'),
  'sleek' => uiText(lang, 'Sleek', 'Esbelta', 'Изящная', 'Elegante'),
  _ => '',
};

class G1ArmorDetails extends StatelessWidget {
  const G1ArmorDetails({super.key, required this.id, this.route});
  final String id;
  final String? route;

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    String t(String en, String es, String ru, String pt) =>
        uiText(lang, en, es, ru, pt);
    return FutureBuilder<G1ArmorCatalog>(
      future: G1ArmorRepository.load(),
      builder: (context, snapshot) {
        final catalog = snapshot.data;
        final piece = catalog?.piece(id);
        final protection = piece?['protection'] as Map?;
        if (catalog == null || piece == null || protection == null) {
          return const SizedBox.shrink();
        }
        final effects = <String>[
          ...(piece['equipped'] as List).cast<String>(),
          if (route == 'sleek') ...(piece['hidden'] as List).cast<String>(),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (piece['petEquipment'] == true)
              Text(
                t(
                  'Pet equipment',
                  'Equipo de mascota',
                  'Снаряжение питомца',
                  'Equipamento de pet',
                ),
              ),
            Text(
              t(
                'Base protection',
                'Protección base',
                'Базовая защита',
                'Proteção base',
              ),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              '${t('Flat reduction', 'Reducción fija', 'Фиксированное снижение', 'Redução fixa')} · ${protection['flat']}',
            ),
            Text(
              '${t('Percentage reduction', 'Reducción porcentual', 'Процентное снижение', 'Redução percentual')} · ${((protection['fraction'] as num) * 100).toStringAsFixed(2)}%',
            ),
            Text(
              '${t('Durability', 'Durabilidad', 'Прочность', 'Durabilidade')} · ${protection['durability']}',
            ),
            if (piece['canEnhance'] == true)
              Text(
                '${t('Upgrade paths', 'Rutas de mejora', 'Пути улучшения', 'Rotas de melhoria')} · ${(piece['routes'] as List).cast<String>().map((r) => armorRouteName(r, lang)).join(' / ')}',
              ),
            for (final effect in effects.toSet())
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(catalog.effectText(effect, 'names', lang)),
                subtitle: Text(
                  catalog.effectText(effect, 'descriptions', lang),
                ),
              ),
            Text(
              t(
                'Upgrade values and set bonuses are unverified.',
                'Valores de mejora y bonos de conjunto sin verificar.',
                'Значения улучшений и бонусы комплектов не проверены.',
                'Valores de melhoria e bônus de conjunto não verificados.',
              ),
            ),
          ],
        );
      },
    );
  }
}
