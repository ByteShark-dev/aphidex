import 'dart:io';

import 'package:aphidex/data/enemy_repository.dart';
import 'package:aphidex/data/native_item_repository.dart';
import 'package:aphidex/data/loot_presentation.dart';
import 'package:aphidex/data/native_loot_repository.dart';
import 'package:aphidex/data/progression_repository.dart';
import 'package:aphidex/data/whats_new.dart';
import 'package:aphidex/i18n/app_localizations.dart';
import 'package:aphidex/models/enemy.dart';
import 'package:aphidex/screens/enemy_detail_screen.dart';
import 'package:aphidex/widgets/whats_new_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late Enemy g1;
  late Enemy g2;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('aphidex-loot-qa');
    Hive.init(directory.path);
    await Hive.openBox('aphidex');
    await NativeLootRepository.load();
    await NativeItemRepository.load();
    await ProgressionRepository.load();
    g1 = await EnemyRepository.loadDetail('g1', 'g1_red_worker_ant', 'en');
    g2 = await EnemyRepository.loadDetail('g2', 'g2_red_worker_ant', 'en');
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  Widget app(Widget child, Locale locale) => MaterialApp(
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: child,
  );

  Widget loot(Enemy enemy) => Scaffold(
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
  );

  test('native ant profiles retain independent rolls and identities', () async {
    final data = await NativeLootRepository.load();
    final items = await NativeItemRepository.load();
    for (final game in ['g1', 'g2']) {
      final profiles = data.profiles(game, '${game}_red_worker_ant');
      expect(profiles.length, game == 'g1' ? 1 : 2);
      for (final profile in profiles) {
        final rows = (profile['rows'] as List).cast<Map>();
        if (game == 'g2') {
          expect(rows.fold<int>(0, (n, r) => n + r['rolls'] as int), 7);
        }
        final parts = rows.where(
          (r) => r['id'].toString().endsWith(':AntPart') && r['chance'] == .01,
        );
        expect(parts.single['rolls'], 3);
        for (final id in ['AntHead', 'AntPart']) {
          final row = rows.firstWhere(
            (r) => r['id'].toString().endsWith(':$id'),
          );
          expect(
            File(
              items.item(game, row['id'] as String)!['icon'] as String,
            ).existsSync(),
            isTrue,
          );
        }
      }
    }
    expect(data.profiles('g2', 'g1_red_worker_ant'), isEmpty);
  });

  for (final game in ['g1', 'g2']) {
    for (final locale in [
      const Locale('en'),
      const Locale('es'),
      const Locale('ru'),
      const Locale('pt', 'BR'),
    ]) {
      testWidgets(
        'real $game ant loot shows icons, bars and named quantities in $locale',
        (tester) async {
          await tester.pumpWidget(app(loot(game == 'g1' ? g1 : g2), locale));
          await tester.pumpAndSettle();
          final items = NativeItemRepository.cached!;
          final head = items.item(game, 'AntHead')!;
          final part = items.item(game, 'AntPart')!;
          final language = locale.languageCode;
          final enemy = game == 'g1' ? g1 : g2;
          String editorial(String name) => localizedLootName(
            enemy.loot.firstWhere((e) => e.item.en == name).item,
            language,
          );
          final headName =
              items.name(head, language) ??
              editorial(game == 'g1' ? 'Red Ant Head' : 'Ant Head');
          final partName =
              items.name(part, language) ??
              editorial(game == 'g1' ? 'Red Ant Part' : 'Ant Part');
          // G2 has separate normal and wave profiles.
          expect(find.text(headName), findsNWidgets(game == 'g2' ? 2 : 1));
          expect(find.text(partName), findsNWidgets(game == 'g2' ? 2 : 1));
          final rolls = switch (language) {
            'es' => 'Tiradas',
            'ru' => 'Броски',
            'pt' => 'Rolagens',
            _ => 'Rolls',
          };
          expect(find.text('$rolls · 3'), findsNWidgets(game == 'g2' ? 2 : 1));
          expect(find.byType(LinearProgressIndicator), findsWidgets);
          final lastBar = find.byType(LinearProgressIndicator).last;
          await tester.ensureVisible(lastBar);
          await tester.pumpAndSettle();
          expect(lastBar.hitTestable(), findsOneWidget);
          expect(find.byType(ExpansionTile), findsNothing);
          final paths = tester.widgetList<Image>(find.byType(Image)).map((w) {
            final provider = w.image;
            return provider is ResizeImage &&
                    provider.imageProvider is AssetImage
                ? (provider.imageProvider as AssetImage).assetName
                : '';
          }).toSet();
          expect(paths, contains(head['icon']));
          expect(paths, contains(part['icon']));
          expect(find.textContaining(' / '), findsNothing);
          if (game == 'g2') {
            final wave = switch (language) {
              'es' => 'Perfil de oleada',
              'ru' => 'Профиль волны',
              'pt' => 'Perfil de onda',
              _ => 'Wave profile',
            };
            expect(find.text(wave), findsOneWidget);
          }
        },
      );
    }
  }

  testWidgets('section navigation remains reachable after scrolling', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(EnemyDetailScreen(enemy: g2), const Locale('en')),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.text('Summary').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Loot').hitTestable().first);
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsWidgets);
    expect(find.text('Combat').hitTestable(), findsOneWidget);
  });

  for (final locale in [
    const Locale('en'),
    const Locale('es'),
    const Locale('ru'),
    const Locale('pt', 'BR'),
  ]) {
    testWidgets('news includes highlights and fixes in $locale', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(
          const Scaffold(
            body: WhatsNewDialog(editions: [whatsNew150, currentWhatsNew]),
          ),
          locale,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        WhatsNewText(locale.languageCode).highlightsFor('1.5.1'),
        hasLength(2),
      );
      final taming = WhatsNewText(
        locale.languageCode,
      ).highlightsFor('1.5.1')[1];
      expect(find.text('1.5.0.28'), findsOneWidget);
      expect(find.text('1.5.1.29'), findsWidgets);
      expect(find.text('• $taming'), findsOneWidget);
      expect(find.textContaining('Grounded 1'), findsOneWidget);
      expect(
        find.text('• ${WhatsNewText(locale.languageCode).fixes}'),
        findsOneWidget,
      );
      expect(
        find.text(WhatsNewText(locale.languageCode).closing),
        findsOneWidget,
      );
    });
  }
}
