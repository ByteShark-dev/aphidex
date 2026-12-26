import 'dart:io';

import 'package:hive/hive.dart';
import 'package:aphidex/controllers/locale_controller.dart';
import 'package:aphidex/i18n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'pt-BR is available for QA and unsupported languages retain fallback',
    () {
      expect(
        AppLocalizations.supportedLocales.map((locale) => locale.languageCode),
        ['es', 'en', 'ru', 'pt'],
      );
      expect(
        LocaleController.resolveSupportedLocale(const Locale('pt', 'BR')),
        const Locale('pt', 'BR'),
      );
      expect(
        LocaleController.resolveSupportedLocale(const Locale('fr')),
        const Locale('en'),
      );
      expect(
        AppLocalizations(const Locale('pt', 'BR')).settingsTitle,
        'Configurações',
      );
    },
  );

  test('Brazilian preference is restored and persisted', () async {
    final directory = await Directory.systemTemp.createTemp(
      'aphidex-ptbr-test-',
    );
    Hive.init(directory.path);
    final box = await Hive.openBox('aphidex');
    await box.put('language_pref', 'pt-BR');
    final controller = LocaleController.instance;
    expect(controller.preference.value, LanguagePref.ptBr);
    expect(controller.locale, const Locale('pt', 'BR'));
    await controller.setLanguage(LanguagePref.es);
    expect(box.get('language_pref'), 'es');
    await controller.setLanguage(LanguagePref.ptBr);
    expect(box.get('language_pref'), 'pt-BR');
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('published locales retain their own labels', () {
    for (final entry in {
      'es': 'Configuración',
      'en': 'Settings',
      'ru': 'Настройки',
    }.entries) {
      final locale = Locale(entry.key);
      expect(LocaleController.resolveSupportedLocale(locale), locale);
      expect(AppLocalizations(locale).settingsTitle, entry.value);
    }
  });
}
