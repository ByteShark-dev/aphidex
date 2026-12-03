import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/generate_creature_assets.dart' as tool;

void main() {
  final source = Directory(tool.catalogRoot);
  late Directory temp;

  setUp(
    () => temp = Directory.systemTemp.createTempSync('aphidex-catalog-test-'),
  );
  tearDown(() => temp.deleteSync(recursive: true));

  test(
    'exports every canonical file byte for byte, including recent G2 entries',
    () {
      final catalog = tool.validateCatalog(source);
      expect(
        catalog.keys.where((key) => key.startsWith('en/details/g1_')).length,
        greaterThanOrEqualTo(80),
      );
      expect(
        catalog.keys.where((key) => key.startsWith('en/details/g2_')).length,
        greaterThanOrEqualTo(143),
      );
      for (final locale in tool.catalogLocales) {
        expect(
          catalog.containsKey('$locale/details/g2_centipede.json'),
          isTrue,
        );
        expect(
          catalog.containsKey('$locale/details/g2_termite_queen.json'),
          isTrue,
        );
      }
      final output = Directory('${temp.path}/export');
      tool.exportCatalog(source, output);
      final exported = tool.validateCatalog(output);
      expect(exported.keys, unorderedEquals(catalog.keys));
      for (final key in catalog.keys) {
        expect(
          exported[key]!.readAsBytesSync(),
          catalog[key]!.readAsBytesSync(),
          reason: key,
        );
      }
      expect(() => tool.exportCatalog(source, output), throwsFormatException);
      expect(
        () => tool.exportCatalog(
          source,
          Directory('${source.path}/not-a-real-locale'),
        ),
        throwsFormatException,
      );
    },
  );

  test('flags data edits that still pass the catalog schema', () {
    final output = Directory('${temp.path}/export');
    tool.exportCatalog(source, output);
    final path = 'en/details/g2_centipede.json';
    final file = File('${output.path}/$path');
    final changed = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    changed['tier'] = (changed['tier'] as int) + 1;
    file.writeAsStringSync(jsonEncode(changed));
    expect(tool.compareCatalog(source, output), {
      'added': <String>[],
      'removed': <String>[],
      'modified': [path],
    });
  });

  test('rejects lost entries and schema changes without touching source', () {
    final output = Directory('${temp.path}/export');
    tool.exportCatalog(source, output);
    final detail = File('${output.path}/en/details/g2_centipede.json');
    final original = detail.readAsStringSync();
    detail.deleteSync();
    expect(() => tool.validateCatalog(output), throwsFormatException);
    final changed = jsonDecode(original) as Map<String, dynamic>;
    changed['attacks'] = <String, dynamic>{};
    detail.writeAsStringSync(jsonEncode(changed));
    expect(() => tool.validateCatalog(output), throwsFormatException);
    detail.writeAsStringSync(original);
    final index = File('${output.path}/en/index_g2.json');
    final rows = jsonDecode(index.readAsStringSync()) as List;
    rows.removeWhere((dynamic row) => row['id'] == 'g2_centipede');
    index.writeAsStringSync(jsonEncode(rows));
    detail.deleteSync();
    expect(() => tool.validateCatalog(output), throwsFormatException);
  });

  test('validates creature card paths, files and derived card flags', () {
    final output = Directory('${temp.path}/export');
    tool.exportCatalog(source, output);
    final detailPath = '${output.path}/en/details/g1_black_ox_beetle.json';
    final detail = File(detailPath);
    final original = detail.readAsStringSync();

    final missingImage = jsonDecode(original) as Map<String, dynamic>;
    missingImage['cardNormal'] = 'assets/g1/creatures/cards/missing.webp';
    detail.writeAsStringSync(jsonEncode(missingImage));
    expect(() => tool.validateCatalog(output), throwsFormatException);

    final unsafePath = jsonDecode(original) as Map<String, dynamic>;
    unsafePath['cardNormal'] = 'assets/../outside.webp';
    detail.writeAsStringSync(jsonEncode(unsafePath));
    expect(() => tool.validateCatalog(output), throwsFormatException);

    final mismatchedFlags = jsonDecode(original) as Map<String, dynamic>;
    mismatchedFlags['hasGoldCreatureCard'] = false;
    detail.writeAsStringSync(jsonEncode(mismatchedFlags));
    expect(() => tool.validateCatalog(output), throwsFormatException);

    detail.writeAsStringSync(original);
    expect(() => tool.validateCatalog(output), returnsNormally);
  });
}
