import 'dart:convert';
import 'dart:io';

import 'package:aphidex/data/enemy_repository.dart';
import 'package:aphidex/data/native_item_repository.dart';
import 'package:aphidex/data/loot_presentation.dart';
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
  setUpAll(() async {
    await NativeLootRepository.load();
    await NativeItemRepository.load();
    await ProgressionRepository.load();
    for (final pair in [
      ('g1', 'g1_red_worker_ant'),
      ('g2', 'g2_red_worker_ant'),
      ('g2', 'g2_ogrr_northern_scorpion'),
      ('g2', 'g2_axl'),
      ('g2', 'g2_orc_cockroach_queen'),
    ]) {
      for (final language in ['en', 'es', 'ru', 'pt-BR']) {
        enemies['${pair.$2}/$language'] = await EnemyRepository.loadDetail(
          pair.$1,
          pair.$2,
          language,
        );
      }
    }
  });

  test('resolve exact identities across both real creature catalogs', () {
    final native = NativeLootRepository.cached!;
    final items = NativeItemRepository.cached!;
    var checked = 0;
    for (final game in ['g1', 'g2']) {
      var gameChecked = 0;
      final directory = Directory('assets/data/creatures/en/details');
      for (final file in directory.listSync().whereType<File>()) {
        if (!file.path.split('/').last.startsWith('${game}_') ||
            !file.path.endsWith('.json')) {
          continue;
        }
        final detail = jsonDecode(file.readAsStringSync()) as Map;
        final creature = detail['id'] as String;
        final ids = {
          for (final profile in native.profiles(game, creature))
            for (final row in (profile['rows'] as List).cast<Map>())
              row['id'] as String,
        };
        for (final entry in [
          ...?detail['loot'] as List?,
          ...?detail['advancedLootTable'] as List?,
        ]) {
          final label = entry['item'] as String;
          final rowId =
              "grounded${game == 'g1' ? 1 : 2}:item:${label.replaceAll(' ', '')}";
          final mapped = items.legacyLootId(game, label);
          final resolved = items.lootIdForCreature(game, creature, label, ids);
          if (ids.contains(rowId)) {
            expect(
              resolved,
              mapped != null && ids.contains(mapped) ? mapped : rowId,
              reason: '$creature: $label',
            );
          }
          if (mapped != null && ids.contains(mapped)) {
            expect(resolved, mapped, reason: '$creature: $label');
          }
          if (resolved != null) {
            expect(ids, contains(resolved), reason: '$creature: $label');
          }
          gameChecked++;
        }
      }
      expect(gameChecked, greaterThan(100));
      checked += gameChecked;
    }
    expect(checked, greaterThan(2000));
    expect(
      items.lootIdForCreature(
        'g2',
        'g2_ogrr_northern_scorpion',
        'Scorpion Northern Chunk',
        {'grounded2:item:ScorpionNorthernChunk'},
      ),
      'grounded2:item:ScorpionNorthernChunk',
    );
    expect(
      items.lootIdForCreature(
        'g2',
        'g2_ogrr_northern_scorpion',
        'scorpion northern chunk',
        {'grounded2:item:ScorpionNorthernChunk'},
      ),
      isNull,
    );
    expect(
      items.lootIdForCreature(
        'g2',
        'g2_ogrr_northern_scorpion',
        'Scorpion Northern Chunk',
        {'grounded2:item:ScorpionStripedChunk'},
      ),
      isNull,
    );
  });

  Widget screen(Enemy enemy, Locale locale) => MaterialApp(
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

  for (final locale in [
    const Locale('en'),
    const Locale('es'),
    const Locale('ru'),
    const Locale('pt', 'BR'),
  ]) {
    testWidgets('O.R.C. Receiver uses its native identity in $locale', (
      tester,
    ) async {
      final language = locale.languageCode == 'pt'
          ? 'pt-BR'
          : locale.languageCode;
      await tester.pumpWidget(
        screen(enemies['g2_orc_cockroach_queen/$language']!, locale),
      );
      await tester.pumpAndSettle();
      final item = NativeItemRepository.cached!.item('g2', 'ORCChip')!;
      final name =
          NativeItemRepository.cached!.name(item, locale.languageCode) ??
          NativeItemRepository.cached!.name(item, 'en')!;
      expect(find.text(name), findsNWidgets(3));
      expect(find.text('O.R.C.Chip'), findsNothing);
      expect(find.bySemanticsLabel('O.R.C.Chip'), findsNothing);
      final last = find.byType(LinearProgressIndicator).last;
      await tester.ensureVisible(last);
      await tester.pumpAndSettle();
      expect(last.hitTestable(), findsOneWidget);
    });
    testWidgets(
      'Axl keeps separate native conditions without legacy rolls in $locale',
      (tester) async {
        final language = locale.languageCode == 'pt'
            ? 'pt-BR'
            : locale.languageCode;
        await tester.pumpWidget(screen(enemies['g2_axl/$language']!, locale));
        await tester.pumpAndSettle();
        final items = NativeItemRepository.cached!;
        final item = items.item('g2', 'TarantulaTalon')!;
        final name =
            items.name(item, locale.languageCode) ?? items.name(item, 'en')!;
        final card = find.ancestor(
          of: find.text(name),
          matching: find.byType(Card),
        );
        expect(card, findsOneWidget);
        expect(
          find.descendant(
            of: card,
            matching: find.byType(LinearProgressIndicator),
          ),
          findsNWidgets(4),
        );
        final additional = switch (locale.languageCode) {
          'es' => 'Entrada adicional del catálogo',
          'ru' => 'Дополнительная запись каталога',
          'pt' => 'Entrada adicional do catálogo',
          _ => 'Additional catalog entry',
        };
        expect(
          find.descendant(of: card, matching: find.text(additional)),
          findsNothing,
        );
        await tester.ensureVisible(
          find
              .descendant(
                of: card,
                matching: find.byType(LinearProgressIndicator),
              )
              .last,
        );
        await tester.pumpAndSettle();
        expect(
          find
              .descendant(
                of: card,
                matching: find.byType(LinearProgressIndicator),
              )
              .last
              .hitTestable(),
          findsOneWidget,
        );
      },
    );
    for (final creature in [
      ('g1', 'g1_red_worker_ant'),
      ('g2', 'g2_red_worker_ant'),
      ('g2', 'g2_ogrr_northern_scorpion'),
    ]) {
      testWidgets('complete ${creature.$2} loot in $locale', (tester) async {
        final language = locale.languageCode == 'pt'
            ? 'pt-BR'
            : locale.languageCode;
        final enemy = enemies['${creature.$2}/$language']!;
        await tester.pumpWidget(screen(enemy, locale));
        await tester.pumpAndSettle();
        final items = NativeItemRepository.cached!;
        final scorpion = creature.$2 == 'g2_ogrr_northern_scorpion';
        final ids = scorpion
            ? [
                'ScorpionNorthernChunk',
                'ScorpionNorthernClaw',
                'ScorpionNorthernStinger',
                'OgrrGland',
              ]
            : ['AntHead', 'AntPart'];
        final profiles = NativeLootRepository.cached!.profiles(
          creature.$1,
          creature.$2,
        );
        final profileCount = profiles.length;
        for (final id in ids) {
          final item = items.item(creature.$1, id)!;
          final nativeId = 'grounded${creature.$1 == 'g1' ? 1 : 2}:item:$id';
          final profileIds = {
            for (final profile in profiles)
              for (final row in (profile['rows'] as List).cast<Map>())
                row['id'] as String,
          };
          final editorial =
              [
                for (final entry in enemy.loot) entry.item,
                for (final entry in enemy.advancedLootTable) entry.item,
              ].where(
                (entry) =>
                    items.lootIdForCreature(
                      creature.$1,
                      creature.$2,
                      entry.en ?? '',
                      profileIds,
                    ) ==
                    nativeId,
              );
          String? fallback;
          for (final entry in editorial) {
            final label = localizedLootName(entry, locale.languageCode);
            if (locale.languageCode == 'en' || label != entry.en) {
              fallback = label;
              break;
            }
          }
          final name =
              items.name(item, locale.languageCode) ??
              fallback ??
              items.name(item, 'en')!;
          expect(find.text(name), findsNWidgets(profileCount), reason: id);
        }
        for (final legacy
            in scorpion
                ? [
                    'Ogrr Gland',
                    'Scorpion Northern Chunk',
                    'Scorpion Northern Claw',
                    'Scorpion Northern Stinger',
                  ]
                : ['Ant Head', 'Ant Part']) {
          expect(find.text(legacy), findsNothing);
          expect(find.bySemanticsLabel(legacy), findsNothing);
        }
        final rolls = switch (locale.languageCode) {
          'es' => 'Tiradas',
          'ru' => 'Броски',
          'pt' => 'Rolagens',
          _ => 'Rolls',
        };
        expect(find.text('$rolls · 3'), findsNWidgets(profileCount));
        expect(find.byType(ExpansionTile), findsNothing);
        final bars = find.byType(LinearProgressIndicator);
        expect(bars, findsWidgets);
        // The whole section is built, including the content below the fold.
        await tester.ensureVisible(bars.last);
        await tester.pumpAndSettle();
        expect(bars.last.hitTestable(), findsOneWidget);
        if (scorpion) {
          final chunk = items.item('g2', 'ScorpionNorthernChunk')!;
          final label =
              items.name(chunk, locale.languageCode) ??
              items.name(chunk, 'en')!;
          final card = find.ancestor(
            of: find.text(label),
            matching: find.byType(Card),
          );
          expect(card, findsOneWidget);
          expect(find.descendant(of: card, matching: bars), findsNWidgets(4));
          expect(
            find.descendant(of: card, matching: find.text('$rolls · 3')),
            findsOneWidget,
          );
        }
      });
    }
  }
}
