import 'package:flutter/material.dart';

import '../i18n/ui_text.dart';
import '../models/enemy.dart';
import '../services/g1_attack_presentation.dart';

class G1AttackImpacts extends StatelessWidget {
  const G1AttackImpacts({
    super.key,
    required this.enemyId,
    required this.attack,
  });
  final String enemyId;
  final EnemyAttack attack;

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    return FutureBuilder<List<G1AttackPresentation>>(
      future: G1AttackPresentation.load(enemyId),
      builder: (context, snapshot) {
        final match = G1AttackPresentation.match(
          snapshot.data ?? const [],
          attack.name,
          lang,
        );
        if (match == null) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${uiText(lang, 'Scheduled impacts', 'Impactos programados', 'Запланированные попадания', 'Impactos programados')} · ${match.hitTimes.length}',
            ),
            Text(
              '${uiText(lang, 'Times from attack start', 'Tiempos desde el inicio del ataque', 'Время от начала атаки', 'Tempos desde o início do ataque')} · ${match.hitTimes.map((v) => '${v.toStringAsFixed(2)} s').join(' / ')}',
            ),
          ],
        );
      },
    );
  }
}
