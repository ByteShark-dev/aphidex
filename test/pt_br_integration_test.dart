import 'package:aphidex/data/progression_repository.dart';
import 'package:aphidex/i18n/app_localizations.dart';
import 'package:aphidex/models/enemy.dart';
import 'package:aphidex/i18n/data_management_strings.dart';
import 'package:aphidex/i18n/pt_br_overlay.dart';
import 'package:aphidex/i18n/pt_br_preview_values.dart';
import 'package:aphidex/widgets/global_damage_reduction.dart';
import 'package:aphidex/widgets/progression_sections.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pt-BR routes resolve reviewed text and preserve parameters', () {
    const language = 'pt-BR';
    expect(
      progressionText(language, 'Analyze', 'Analizar', 'Анализ'),
      'Analisar',
    );
    expect(ngMinimum(language, 3), 'Disponível desde NG+3');
    expect(
      DataManagementStrings.forLanguage(language)['title'],
      'Gerenciar dados',
    );
    expect(DataManagementStrings.forLanguage('es')['title'], 'Gestionar datos');
    expect(PtBrOverlay.template('map:clusterA11y', {'count': 1}), '1 marcador');
    expect(
      PtBrOverlay.template('map:clusterA11y', {'count': 2}),
      '2 marcadores',
    );
    expect(
      AppLocalizations(const Locale('pt', 'BR')).activeFiltersCountLabel(0),
      '0 filtros ativos',
    );
    expect(
      PtBrPreviewValues.labels['recommendation:g2/PaintGun/name'],
      'Lançador de tinta',
    );
    final progression = ProgressionData({'names': <String, dynamic>{}});
    expect(
      progression.name('grounded2:item:AccessoryFresh', language),
      isNotEmpty,
    );
  });

  testWidgets('global resistance notice renders localized content', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: GlobalDamageReductionNotice(
            bonus: BonusInfo(type: 'all', bonusPct: 50),
            language: 'pt-BR',
            healthThreshold: 75,
          ),
        ),
      ),
    );
    expect(find.textContaining('Redução global de dano'), findsOneWidget);
    expect(find.textContaining('Limiar de vida da fase'), findsOneWidget);
  });
}
