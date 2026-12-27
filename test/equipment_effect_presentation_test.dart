import 'dart:convert';
import 'dart:io';

import 'package:aphidex/data/content_repositories.dart';
import 'package:aphidex/data/equipment_effect_presentation.dart';
import 'package:aphidex/i18n/app_localizations.dart';
import 'package:aphidex/models/equipment.dart';
import 'package:aphidex/screens/equipment_library_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final catalog =
      jsonDecode(File('assets/data/g2/equipment.json').readAsStringSync())
          as Map<String, dynamic>;
  final items = (catalog['items'] as List).cast<Map>();
  List<EquipmentEffectRelation> relations(Map item) =>
      (item['effectRelations'] as List? ?? const [])
          .cast<Map>()
          .map(
            (row) =>
                EquipmentEffectRelation.fromJson(row.cast<String, dynamic>()),
          )
          .toList();

  test('G2 effects omit technical rows and preserve meaningful mechanics', () {
    expect(items, hasLength(220));
    for (final language in ['en', 'es', 'ru', 'pt-BR']) {
      final all = items.expand(
        (item) => EquipmentEffectPresentation.views(
          relations(item),
          language,
          legacyEffects: (item['effects'] as List? ?? const []).cast<String>(),
        ),
      );
      expect(all, isNotEmpty);
      for (final view in all) {
        expect(view.id, isNot('none'));
        expect(view.id, isNot(startsWith('apply_')));
        expect(view.label, isNot(contains('_')));
        expect(view.detail, isNot(contains('_')));
        expect(view.detail, isNot(contains('source_defined')));
      }
      expect(all.any((v) => v.id == 'trigger_extra_attack'), isTrue);
      expect(
        all.any((v) => v.id == 'team_change' && v.detail.contains('15 s')),
        isTrue,
      );
      expect(all.any((v) => v.id == 'summon_status_effect'), isTrue);
    }
  });

  for (final (locale, language, heal, kill, crit, lowHealth) in [
    (
      const Locale('en'),
      'en',
      'Healing',
      'On elimination · 10%',
      'Critical hit chance',
      'When damaged at low health · 5%',
    ),
    (
      const Locale('es'),
      'es',
      'Curación',
      'Al eliminar · 10%',
      'Probabilidad de golpe crítico',
      'Al recibir daño con poca salud · 5%',
    ),
    (
      const Locale('ru'),
      'ru',
      'Лечение',
      'При устранении · 10%',
      'Шанс критического удара',
      'При получении урона при низком здоровье · 5%',
    ),
    (
      const Locale('pt', 'BR'),
      'pt',
      'Cura',
      'Ao eliminar · 10%',
      'Chance de acerto crítico',
      'Ao sofrer dano com pouca saúde · 5%',
    ),
  ]) {
    test('Muerte carmesí effect semantics in $language', () {
      final item = items.singleWhere((r) => r['id'] == 'EarwigSicklesUnique');
      final views = EquipmentEffectPresentation.views(
        relations(item),
        language,
      );
      expect(views.singleWhere((v) => v.id == 'health_percentage').label, heal);
      expect(
        views.singleWhere((v) => v.id == 'health_percentage').detail,
        kill,
      );
      expect(
        views.singleWhere((v) => v.id == 'critical_hit_chance').label,
        crit,
      );
      expect(
        views.singleWhere((v) => v.id == 'critical_hit_chance').detail,
        lowHealth,
      );
      expect(views.any((v) => v.detail.contains('100%')), isFalse);
    });

    testWidgets('G2 equipment sheet renders localized effects in $language', (
      tester,
    ) async {
      await tester.runAsync(() => EquipmentRepository.load());
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const EquipmentLibraryScreen(
            initialEquipmentId: 'EarwigSicklesUnique',
          ),
        ),
      );
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      expect(find.text(heal), findsWidgets);
      expect(find.text(kill), findsOneWidget);
      expect(find.text(crit), findsOneWidget);
      expect(find.text(lowHealth), findsOneWidget);
      expect(find.textContaining('Aplicar eliminación efecto'), findsNothing);
      expect(find.textContaining('source_defined'), findsNothing);
      expect(find.textContaining('while_equipped'), findsNothing);
    });
  }
}
