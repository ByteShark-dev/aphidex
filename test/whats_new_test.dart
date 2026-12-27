import 'dart:io';

import 'package:aphidex/controllers/whats_new_controller.dart';
import 'package:aphidex/data/local_storage.dart';
import 'package:aphidex/data/whats_new.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  late Directory directory;
  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('aphidex_news_');
    Hive.init(directory.path);
    await Hive.openBox('aphidex');
  });
  tearDownAll(() async {
    await Hive.box('aphidex').close();
    await directory.delete(recursive: true);
  });
  setUp(() async => Hive.box('aphidex').clear());

  test('fresh installation does not show an update notice', () async {
    await WhatsNewController.initialize();
    expect(
      LocalStorage.getString('whats_new_seen'),
      currentWhatsNew.displayVersion,
    );
  });

  test(
    'legacy installation keeps progress and receives update notice',
    () async {
      await LocalStorage.setBool('tutorial_completed', true);
      await LocalStorage.setString('weapon_profiles_v2_g1', '[]');
      await WhatsNewController.initialize();
      expect(LocalStorage.getString('whats_new_seen'), isNull);
      expect(LocalStorage.getBool('tutorial_completed'), isTrue);
      expect(LocalStorage.getString('weapon_profiles_v2_g1'), '[]');
      await WhatsNewController.initialize();
      expect(LocalStorage.getString('whats_new_seen'), isNull);
    },
  );

  test('main notes retained through day 30 only with known release dates', () {
    final edition = WhatsNewEdition(
      '1.5.2',
      mainVersion: '1.5.1',
      mainPublished: DateTime(2026, 12, 1),
    );
    expect(edition.retainsMainNotes(DateTime(2026, 12, 31)), isTrue);
    expect(edition.retainsMainNotes(DateTime(2027, 1, 1)), isFalse);
    expect(edition.retainsMainNotes(null), isFalse);
    expect(edition.retainsMainNotes(DateTime(2026, 11, 30)), isFalse);
    expect(currentWhatsNew.retainsMainNotes(DateTime(2026, 12, 26)), isFalse);
  });
  test('split editions preserve semantic order and distinguish builds', () {
    expect(WhatsNewCatalog.editions.map((e) => e.displayVersion), [
      '1.5.0.28',
      '1.5.1.29',
    ]);
    expect(WhatsNewCatalog.compareVersions('1.5.10', '1.5.2'), greaterThan(0));
    expect(
      WhatsNewCatalog.compareDisplays('1.5.1.30', '1.5.1.29'),
      greaterThan(0),
    );
    expect(WhatsNewCatalog.compareDisplays('1.5.1', '1.5.1.29'), 0);
    expect(
      WhatsNewCatalog.forUpdate(
        currentWhatsNew,
        '1.5.0.28',
        WhatsNewCatalog.editions,
      ).map((e) => e.displayVersion),
      ['1.5.1.29'],
    );
    expect(
      WhatsNewCatalog.forUpdate(
        currentWhatsNew,
        '1.4.0',
        WhatsNewCatalog.editions,
      ).map((e) => e.displayVersion),
      ['1.5.0.28', '1.5.1.29'],
    );
    expect(
      WhatsNewCatalog.forUpdate(
        currentWhatsNew,
        '1.5.1',
        WhatsNewCatalog.editions,
      ),
      isEmpty,
    );
    expect(
      WhatsNewCatalog.forUpdate(
        currentWhatsNew,
        '1.5.1.29',
        WhatsNewCatalog.editions,
      ),
      isEmpty,
    );
  });
  test(
    'updates collect unseen notes and retain main notes only within window',
    () {
      const main = WhatsNewEdition('1.5.1');
      const patch = WhatsNewEdition(
        '1.5.2',
        mainVersion: '1.5.1',
        mainPublished: null,
      );
      final hotfix = WhatsNewEdition(
        '1.5.2',
        mainVersion: '1.5.1',
        mainPublished: DateTime(2026, 12, 1),
        published: DateTime(2026, 12, 31),
      );
      expect(
        WhatsNewCatalog.forUpdate(hotfix, '1.5.1', [
          main,
          hotfix,
        ]).map((e) => e.version),
        ['1.5.1', '1.5.2'],
      );
      expect(
        WhatsNewCatalog.forUpdate(patch, '1.5.1', [
          main,
          patch,
        ]).map((e) => e.version),
        ['1.5.2'],
      );
      expect(WhatsNewCatalog.forUpdate(main, '1.5.2', [main]), isEmpty);
    },
  );
}
