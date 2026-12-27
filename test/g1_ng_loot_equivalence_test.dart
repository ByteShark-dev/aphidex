import 'package:aphidex/data/enemy_repository.dart';
import 'package:aphidex/data/native_item_repository.dart';
import 'package:aphidex/data/native_loot_repository.dart';
import 'package:aphidex/data/progression_repository.dart';
import 'package:aphidex/i18n/app_localizations.dart';
import 'package:aphidex/models/enemy.dart';
import 'package:aphidex/screens/enemy_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final enemies = <String, Enemy>{};
  const creatures = [
    'g1_black_ox_beetle',
    'g1_scarab',
    'g1_roly_poly',
    'g1_antlion',
  ];
  const locales = [
    Locale('en'),
    Locale('es'),
    Locale('ru'),
    Locale('pt', 'BR'),
  ];

  setUpAll(() async {
    await NativeLootRepository.load();
    await NativeItemRepository.load();
    await ProgressionRepository.load();
    for (final creature in creatures) {
      for (final locale in locales) {
        final language = locale.languageCode == 'pt'
            ? 'pt-BR'
            : locale.languageCode;
        enemies['$creature/$language'] = await EnemyRepository.loadDetail(
          'g1',
          creature,
          language,
        );
      }
    }
  });

  Widget app(Enemy enemy, Locale locale) => MaterialApp(
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: Scaffold(
      body: SingleChildScrollView(
        child: Builder(
          builder: (context) => CreatureLootSection(
            creatureId: enemy.id,
            game: enemy.game,
            loot: enemy.loot,
            advancedLoot: enemy.advancedLootTable,
            transformations: enemy.lootTransformations,
            l10n: AppLocalizations.of(context),
            languageCode: Localizations.localeOf(context).languageCode,
          ),
        ),
      ),
    ),
  );

  for (final locale in locales) {
    for (final creature in creatures) {
      testWidgets('$creature keeps verified NG+ rolls separate in $locale', (
        tester,
      ) async {
        final language = locale.languageCode == 'pt'
            ? 'pt-BR'
            : locale.languageCode;
        await tester.pumpWidget(app(enemies['$creature/$language']!, locale));
        await tester.pumpAndSettle();
        final items = NativeItemRepository.cached!;
        final additional = switch (locale.languageCode) {
          'es' => 'Entrada adicional del catálogo',
          'ru' => 'Дополнительная запись каталога',
          'pt' => 'Entrada adicional do catálogo',
          _ => 'Additional catalog entry',
        };
        final tiers = switch (creature) {
          'g1_black_ox_beetle' => {2: 1, 3: 1},
          'g1_scarab' => {1: 1, 2: 2, 3: 3},
          _ => <int, int>{},
        };
        for (final entry in tiers.entries) {
          final item = items.item(
            'g1',
            'AccessoryRandomTrinketTier${entry.key}',
          )!;
          final name =
              items.name(item, locale.languageCode) ?? items.name(item, 'en')!;
          final card = find.ancestor(
            of: find.text(name),
            matching: find.byType(Card),
          );
          expect(card, findsOneWidget, reason: name);
          expect(
            find.descendant(
              of: card,
              matching: find.byType(LinearProgressIndicator),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(of: card, matching: find.text(additional)),
            findsNothing,
          );
          expect(
            find.descendant(
              of: card,
              matching: find.text(
                'NG+ · ${switch (locale.languageCode) {
                  'es' => 'Mínimo',
                  'ru' => 'Минимум',
                  'pt' => 'Mínimo',
                  _ => 'Minimum',
                }} ${entry.value}',
              ),
            ),
            findsOneWidget,
          );
        }
        if (creature == 'g1_roly_poly' || creature == 'g1_antlion') {
          // The editorial NG+2 or variant condition differs from the native
          // NG+1 row. Keep that unresolved entry visible.
          expect(find.text(additional), findsWidgets);
        }
        final bars = find.byType(LinearProgressIndicator);
        expect(bars, findsWidgets);
        await tester.ensureVisible(bars.last);
        await tester.pumpAndSettle();
        expect(bars.last.hitTestable(), findsOneWidget);
      });
    }
  }
}
