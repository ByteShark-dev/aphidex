import 'dart:io';

import 'package:aphidex/controllers/support_prompt_controller.dart';
import 'package:aphidex/data/content_repositories.dart';
import 'package:aphidex/data/creature_detail_presentation.dart';
import 'package:aphidex/data/equipment_attack_presentation.dart';
import 'package:aphidex/data/local_storage.dart';
import 'package:aphidex/data/weapon_presentation.dart';
import 'package:aphidex/i18n/app_localizations.dart';
import 'package:aphidex/models/equipment.dart';
import 'package:aphidex/screens/equipment_library_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('aphidex_support_');
    Hive.init(directory.path);
    await Hive.openBox('aphidex');
  });
  setUp(() async {
    await Hive.box('aphidex').clear();
    PromptSession.blockingPromptShown = false;
    PromptSession.supportVisible = false;
  });
  tearDownAll(() async {
    await Hive.box('aphidex').close();
    await directory.delete(recursive: true);
  });

  test(
    'eleven new useful closes, cooldown, opt-out and session exclusion',
    () async {
      final now = DateTime(2026, 12, 26, 12);
      bool eligible({bool blocked = false, DateTime? last}) =>
          SupportPromptController.eligible(
            count: LocalStorage.getInt(SupportPromptController.countKey),
            never: LocalStorage.getBool(SupportPromptController.neverKey),
            blocked: blocked,
            now: now,
            last: last,
          );
      for (var i = 0; i < 10; i++) {
        await SupportPromptController.recordClose();
      }
      expect(eligible(), isFalse);
      await SupportPromptController.recordClose();
      expect(eligible(), isTrue);
      expect(eligible(blocked: true), isFalse);
      expect(
        eligible(last: now.subtract(const Duration(hours: 23, minutes: 59))),
        isFalse,
      );
      expect(eligible(last: now.subtract(const Duration(hours: 24))), isTrue);
      await LocalStorage.setInt(SupportPromptController.countKey, 0);
      for (var i = 0; i < 10; i++) {
        await SupportPromptController.recordClose();
      }
      expect(eligible(), isFalse);
      await SupportPromptController.recordClose();
      await LocalStorage.setBool(SupportPromptController.neverKey, true);
      expect(eligible(), isFalse);
      await SupportPromptController.recordClose();
      expect(LocalStorage.getInt(SupportPromptController.countKey), 11);
    },
  );

  testWidgets(
    'support dialog fits four locales and does not overlap other prompts',
    (tester) async {
      for (final locale in ['es', 'en', 'ru', 'pt']) {
        for (final size in [const Size(360, 640), const Size(1024, 768)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await tester.pumpWidget(
            MaterialApp(
              locale: Locale(locale),
              supportedLocales: const [
                Locale('es'),
                Locale('en'),
                Locale('ru'),
                Locale('pt'),
              ],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => SupportPromptController.maybeShow(context),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          );
          await tester.runAsync(() async {
            await Hive.box('aphidex').clear();
            await LocalStorage.setInt(SupportPromptController.countKey, 11);
          });
          PromptSession.markBlockingPrompt();
          await tester.tap(find.text('Open'));
          await tester.pump();
          expect(find.byType(AlertDialog), findsNothing);
          PromptSession.blockingPromptShown = false;
          await tester.runAsync(() async {
            await tester.tap(find.text('Open'));
            await Future<void>.delayed(const Duration(milliseconds: 30));
          });
          await tester.pumpAndSettle();
          expect(find.byType(AlertDialog), findsOneWidget);
          final titles = {
            'es': '¿Te está gustando la app?',
            'en': 'Are you enjoying the app?',
            'ru': 'Вам нравится приложение?',
            'pt': 'Você está gostando do aplicativo?',
          };
          expect(find.text(titles[locale]!), findsOneWidget);
          expect(tester.takeException(), isNull);
          final later = {
            'es': 'Recuérdamelo después',
            'en': 'Remind me later',
            'ru': 'Напомнить позже',
            'pt': 'Lembrar depois',
          };
          await tester.ensureVisible(find.text(later[locale]!));
          await tester.tap(find.text(later[locale]!));
          await tester.pumpAndSettle();
          expect(find.byType(AlertDialog), findsNothing);
        }
      }
    },
  );

  testWidgets('offline help leaves the current screen and never launches', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) {
              context = c;
              return const Text('Current screen');
            },
          ),
        ),
      ),
    );
    var launched = false;
    final opened = await SupportHelp.open(
      context,
      isOnline: () async => false,
      openUrl: (_) async {
        launched = true;
        return true;
      },
    );
    await tester.pump();
    expect(opened, isFalse);
    expect(launched, isFalse);
    expect(find.text('Current screen'), findsOneWidget);
    expect(find.textContaining('Could not open help'), findsOneWidget);
    Uri? destination;
    expect(
      await SupportHelp.open(
        context,
        isOnline: () async => true,
        openUrl: (uri) async {
          destination = uri;
          return true;
        },
      ),
      isTrue,
    );
    expect(destination.toString(), SupportHelp.support);
    final attempts = <String>[];
    expect(
      await SupportHelp.open(
        context,
        isOnline: () async => true,
        openUrl: (uri) async {
          attempts.add(uri.toString());
          return uri.toString() == SupportHelp.repository;
        },
      ),
      isTrue,
    );
    expect(attempts, [SupportHelp.support, SupportHelp.repository]);
    expect(destination.toString(), isNot(contains('ko-fi')));
  });

  test(
    'native G2 labels apply to catalog and recommendation presentation',
    () async {
      await WeaponPresentation.load('g2');
      final catalog = await EquipmentRepository.load();
      final names = {
        'BowCricket': 'Arco de laúd de grillo',
        'BowCricketUnique': 'Discordia',
        'BowSpiderOrbUnique': 'Aguijonazo',
        'BowSpiderOrb': 'Aguijón de araña',
      };
      for (final entry in names.entries) {
        expect(
          WeaponPresentation.nativeName('g2', entry.key, 'es'),
          entry.value,
        );
        expect(
          catalog.items
              .singleWhere((i) => i.id == entry.key)
              .name
              .resolve('es'),
          entry.value,
        );
      }
      expect(WeaponPresentation.nativeName('g1', 'BowCricket', 'es'), isNull);
      expect(WeaponPresentation.nativeName('g2', 'BowCricket', 'ru'), isNull);
      expect(
        WeaponPresentation.nativeName('g2', 'BowCricket', 'pt'),
        'Alaúde de Grilo',
      );
      final bow = catalog.items.singleWhere((i) => i.id == 'BowCricket');
      final attacks = EquipmentAttackPresentation.profiles(bow.attacks);
      expect(attacks.length, lessThan(bow.attacks.length));
      expect(
        attacks.every(
          (a) => !(a.sourceTable ?? '').endsWith('/Table_AllItems'),
        ),
        isTrue,
      );
      final poison = attacks.singleWhere(
        (a) => a.sourceRow == 'BowArrowPoison',
      );
      expect(
        EquipmentAttackPresentation.ammunition(poison, bow.attacks),
        'ArrowPoison',
      );
      expect(
        EquipmentAttackPresentation.ammunition(
          const EquipmentAttack(sourceRow: 'BowArrowSplinterVenom'),
          bow.attacks,
        ),
        isNull,
      );
      expect(
        EquipmentAttackPresentation.profiles([
          const EquipmentAttack(sourceRow: 'empty'),
          const EquipmentAttack(sourceRow: 'attack', damage: 2),
          const EquipmentAttack(sourceRow: 'attack', damage: 2),
        ]),
        hasLength(1),
      );
    },
  );

  test(
    'patrol and bite labels retain source values without interpreting other text',
    () {
      expect(
        CreatureDetailPresentation.patrol('es'),
        contains('recorrido aproximado'),
      );
      expect(
        CreatureDetailPresentation.attackSummary('Bite: 1000', 'es'),
        'Mordisco: 1000',
      );
      expect(
        CreatureDetailPresentation.attackSummary('Bite: 1000', 'pt'),
        'Mordida: 1000',
      );
      expect(
        CreatureDetailPresentation.attackSummary('Other: 1', 'es'),
        'Other: 1',
      );
    },
  );
  testWidgets(
    'G2 equipment detail shows named ammunition and weapon reference',
    (tester) async {
      await tester.runAsync(() => EquipmentRepository.load());
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('es'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const EquipmentLibraryScreen(initialEquipmentId: 'BowCricket'),
        ),
      );
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      expect(find.text('Arco de laúd de grillo'), findsWidgets);
      expect(find.textContaining('Munición · Flecha venenosa'), findsOneWidget);
      expect(find.textContaining('Referencia del arma'), findsOneWidget);
      expect(find.textContaining('Stun:'), findsNothing);
      expect(find.text('Profile 1'), findsNothing);
    },
  );
}
