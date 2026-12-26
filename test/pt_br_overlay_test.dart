import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:aphidex/controllers/locale_controller.dart';
import 'package:aphidex/data/content_repositories.dart';
import 'package:aphidex/data/enemy_repository.dart';
import 'package:aphidex/i18n/app_localizations.dart';
import 'package:aphidex/i18n/pt_br_overlay.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('preview remains unavailable as a selectable locale', () {
    expect(LocaleController.supportedLanguageCodes, isNot(contains('pt')));
    expect(
      AppLocalizations.supportedLocales,
      isNot(contains(const Locale('pt', 'BR'))),
    );
    expect(
      LocaleController.resolveSupportedLocale(const Locale('pt', 'BR')),
      const Locale('en'),
    );
  });

  testWidgets('preview messages preserve counts and existing languages', (
    tester,
  ) async {
    final pt = AppLocalizations(const Locale('pt', 'BR'));
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            Text(pt.searchEnemyHint),
            Text(pt.activeFiltersCountLabel(0)),
            Text(pt.activeFiltersCountLabel(1)),
            Text(pt.activeFiltersCountLabel(2)),
          ],
        ),
      ),
    );
    expect(find.text('0 filtros ativos'), findsOneWidget);
    expect(find.text('1 filtro ativo'), findsOneWidget);
    expect(find.text('2 filtros ativos'), findsOneWidget);
    expect(pt.searchEnemyHint, isNot('searchEnemyHint'));
    expect(pt.boolLabel(true), 'Sim');
    expect(PtBrOverlay.template('map:clusterA11y', {'count': 1}), '1 marcador');
    expect(
      PtBrOverlay.template('map:clusterA11y', {'count': 2}),
      '2 marcadores',
    );
    expect(pt.weaponFamilyLabel('thrown_spear'), 'Lança arremessada');
    expect(
      pt.dangerLevelLabel('imposible_alta'),
      pt.dangerLevelLabel('imposible_superior'),
    );
    expect(
      AppLocalizations(const Locale('en')).searchEnemyHint,
      'Search enemy...',
    );
    expect(
      AppLocalizations(const Locale('es')).searchEnemyHint,
      'Buscar enemigo...',
    );
    expect(
      AppLocalizations(const Locale('ru')).searchEnemyHint,
      'Поиск врага...',
    );
  });

  test(
    'all preview index entries match their detail identities and names',
    () async {
      for (final game in ['g1', 'g2']) {
        final entries = await EnemyRepository.loadGame(game, 'pt-BR');
        expect(entries, isNotEmpty);
        for (final entry in entries) {
          final detail = await EnemyRepository.loadDetail(
            game,
            entry.id,
            'pt-BR',
          );
          expect(detail.id, entry.id);
          expect(detail.game, game);
          expect(detail.name.resolve('pt-BR'), entry.name, reason: entry.id);
        }
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'shared catalogs load preview without changing base identities',
    () async {
      final base = await EquipmentRepository.load();
      final preview = await EquipmentRepository.load(ptBrPreview: true);
      expect(
        preview.items.map((item) => item.id),
        base.items.map((item) => item.id),
      );
      expect(preview.items.any((item) => item.name.ptBr != null), isTrue);
      final defenses = await DefenseRepository.load(ptBrPreview: true);
      final mixr = await MixrRepository.load(ptBrPreview: true);
      expect(defenses, isNotEmpty);
      expect(mixr, isNotEmpty);
    },
  );

  test(
    'overlay rejects a changed source instead of applying stale text',
    () async {
      final overlay = await PtBrOverlay.load();
      expect(
        () => overlay.applyRows(
          {'name': 'new'},
          [
            {
              'path': ['name'],
              'source': 'old',
              'text': 'antigo',
            },
          ],
        ),
        throwsStateError,
      );
    },
  );
}
