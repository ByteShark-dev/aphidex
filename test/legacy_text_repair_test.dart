import 'package:aphidex/i18n/app_localizations.dart';
import 'package:aphidex/i18n/legacy_text_repair.dart';
import 'package:aphidex/models/enemy.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('UI and data preserve legitimate Unicode', () {
    final l10n = AppLocalizations(const Locale('en'));
    for (final text in [
      'NÃO',
      'Atenção',
      'SÃO PAULO',
      'cafe\u0301 🧪',
      '“Ёж” • Niño – • Ã',
      '10\u00a0kg',
    ]) {
      expect(l10n.dangerLevelLabel(text), text);
      expect(LocalizedText.fromJson({'en': text}).resolve('en'), text);
    }
  });

  test('legacy Latin-1 and CP1252 sequences repair in mixed text', () {
    const raw = 'NÃO: cafÃ© â€™ â€“ ÐŸÑ€ ðŸ™‚';
    const fixed = 'NÃO: café ’ – Пр 🙂';
    expect(repairLegacyLocalizedText(raw), fixed);
    expect(repairLegacyLocalizedText(fixed), fixed);
    expect(repairLegacyLocalizedText('cafÃƒÂ©'), 'café');
  });

  test('incomplete and invalid bytes never create U+FFFD', () {
    const text = 'NÃO · Ãb · â€ · ðŸ · ï¿½';
    expect(repairLegacyLocalizedText(text), text);
  });
}
