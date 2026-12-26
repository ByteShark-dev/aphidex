import 'package:aphidex/controllers/locale_controller.dart';
import 'package:aphidex/i18n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pt-BR remains disabled and resolves to the existing fallback', () {
    expect(
      AppLocalizations.supportedLocales.map((locale) => locale.languageCode),
      ['es', 'en', 'ru'],
    );
    expect(
      LocaleController.resolveSupportedLocale(const Locale('pt', 'BR')),
      const Locale('en'),
    );
    expect(
      AppLocalizations(
        LocaleController.resolveSupportedLocale(const Locale('pt', 'BR')),
      ).settingsTitle,
      'Settings',
    );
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
