import 'package:aphidex/data/loot_presentation.dart';
import 'package:aphidex/models/enemy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'legacy ant loot uses localized names and preserves supplied translations',
    () {
      const legacy = LocalizedText(en: 'Ant Head');
      expect(localizedLootName(legacy, 'es'), 'Cabeza de hormiga');
      expect(localizedLootName(legacy, 'ru'), 'Голова муравья');
      expect(localizedLootName(legacy, 'pt'), 'Cabeça de formiga');
      const supplied = LocalizedText(en: 'Ant Head', es: 'Nombre del juego');
      expect(localizedLootName(supplied, 'es'), 'Nombre del juego');
    },
  );
}
