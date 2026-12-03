import 'package:aphidex/controllers/player_display_name_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('keeps an emoji intact at the display-name limit', () {
    final prefix = 'a' * 23;
    const emoji = '🙂';
    expect(
      PlayerDisplayNameController.normalize('  $prefix${emoji}x  '),
      '$prefix$emoji',
    );
  });

  test('keeps a combining accent attached at the display-name limit', () {
    final prefix = 'a' * 23;
    const accented = 'e\u0301';
    expect(
      PlayerDisplayNameController.normalize('$prefix${accented}x'),
      '$prefix$accented',
    );
  });

  test('still trims whitespace and limits ASCII names to 24 characters', () {
    expect(PlayerDisplayNameController.normalize('  Explorer  '), 'Explorer');
    expect(PlayerDisplayNameController.normalize('a' * 25), 'a' * 24);
  });
}
