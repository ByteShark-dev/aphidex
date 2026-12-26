import '../i18n/ui_text.dart';

/// Dates are recorded only after the owner confirms the actual release.
class WhatsNewEdition {
  const WhatsNewEdition(
    this.version, {
    this.mainVersion,
    this.mainPublished,
    this.published,
  });
  final String version;
  final String? mainVersion;
  final DateTime? mainPublished;
  final DateTime? published;

  String get family => mainVersion ?? version;

  bool retainsMainNotes(DateTime? releaseDate) {
    final start = mainPublished;
    if (start == null || releaseDate == null) return false;
    final first = DateTime.utc(start.year, start.month, start.day);
    final last = DateTime.utc(
      releaseDate.year,
      releaseDate.month,
      releaseDate.day,
    );
    final days = last.difference(first).inDays;
    return days >= 0 && days <= 30;
  }
}

const currentWhatsNew = WhatsNewEdition('1.5.1');

/// Only published editorial entries belong here. Unknown publication dates
/// never establish a 30-day retention window.
class WhatsNewCatalog {
  static const editions = [currentWhatsNew];

  static int compareVersions(String a, String b) {
    final left = a.split('.').map(int.parse).toList();
    final right = b.split('.').map(int.parse).toList();
    for (var i = 0; i < 3; i++) {
      final result = left[i].compareTo(right[i]);
      if (result != 0) return result;
    }
    return 0;
  }

  static List<WhatsNewEdition> forUpdate(
    WhatsNewEdition installed,
    String? seen,
    List<WhatsNewEdition> entries,
  ) {
    final keepFamily =
        installed.mainVersion != null &&
        installed.retainsMainNotes(installed.published);
    return [
      for (final entry in entries)
        if (compareVersions(entry.version, installed.version) <= 0 &&
            (installed.mainVersion == null ||
                keepFamily ||
                entry.family != installed.family ||
                entry.version == installed.version) &&
            (seen == null ||
                compareVersions(entry.version, seen) > 0 ||
                (keepFamily && entry.version == installed.mainVersion)))
          entry,
    ];
  }
}

class WhatsNewText {
  const WhatsNewText(this.language);
  final String language;
  String get greeting => uiText(
    language,
    'Happy holidays!',
    '¡Felices fiestas!',
    'С праздниками!',
    'Boas festas!',
  );
  String get welcome => uiText(
    language,
    'Welcome to our Brazilian community!',
    '¡Bienvenida, comunidad de Brasil! 🇧🇷',
    'Добро пожаловать, бразильское сообщество! 🇧🇷',
    'Boas-vindas à comunidade brasileira! 🇧🇷',
  );
  String fixesFor(String version) => version == '1.5.1' ? fixes : '';
  String get fixes => uiText(
    language,
    'Owned weapon copies stay intact when you switch NG+. Equipment filters and combat panels have been corrected.',
    'Las copias de armas propias se conservan al cambiar de NG+. Corregimos los filtros de equipo y los paneles de combate.',
    'Копии оружия сохраняются при смене NG+. Исправлены фильтры снаряжения и панели боя.',
    'As cópias de armas ficam intactas ao mudar de NG+. Corrigimos os filtros de equipamento e os painéis de combate.',
  );
  String get closing => uiText(
    language,
    'We polished the bugs until they shone.',
    'Pulimos los bugs hasta dejarlos brillantes.',
    'Мы отполировали баги до блеска.',
    'Polimos os bugs até deixá-los brilhantes.',
  );
}
