import '../i18n/ui_text.dart';

/// Dates are recorded only after the owner confirms the actual release.
class WhatsNewEdition {
  const WhatsNewEdition(
    this.version, {
    this.build,
    this.mainVersion,
    this.mainPublished,
    this.published,
  });
  final String version;
  final int? build;
  final String? mainVersion;
  final DateTime? mainPublished;
  final DateTime? published;

  String get family => mainVersion ?? version;
  String get displayVersion => build == null ? version : '$version.$build';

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

const whatsNew150 = WhatsNewEdition('1.5.0', build: 28);
const currentWhatsNew = WhatsNewEdition('1.5.1', build: 29);

/// Only published editorial entries belong here. Unknown publication dates
/// never establish a 30-day retention window.
class WhatsNewCatalog {
  static const editions = [whatsNew150, currentWhatsNew];

  static int compareVersions(String a, String b) {
    final left = a.split('.').map(int.parse).toList();
    final right = b.split('.').map(int.parse).toList();
    for (var i = 0; i < 3; i++) {
      final result = left[i].compareTo(right[i]);
      if (result != 0) return result;
    }
    return 0;
  }

  /// Older preferences contain only the three-part version. Treat them as
  /// already seen for that version when the build is unknown.
  static int compareDisplays(String a, String b) {
    final left = a.split('.');
    final right = b.split('.');
    final version = compareVersions(a, b);
    if (version != 0 || left.length < 4 || right.length < 4) return version;
    return int.parse(left[3]).compareTo(int.parse(right[3]));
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
        if (compareDisplays(entry.displayVersion, installed.displayVersion) <=
                0 &&
            (installed.mainVersion == null ||
                keepFamily ||
                entry.family != installed.family ||
                entry.version == installed.version) &&
            (seen == null ||
                compareDisplays(entry.displayVersion, seen) > 0 ||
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
  List<String> highlightsFor(String version) => switch (version) {
    '1.5.0' => [
      uiText(
        language,
        'Brazilian Portuguese, an expanded Grounded 1 catalog, maps, equipment and revamped recommendations.',
        'Portugués de Brasil, catálogo ampliado de Grounded 1, mapas, equipo y recomendador renovado.',
        'Бразильский португальский, расширенный каталог Grounded 1, карты, снаряжение и новые рекомендации.',
        'Português do Brasil, catálogo ampliado de Grounded 1, mapas, equipamentos e recomendações renovadas.',
      ),
    ],
    '1.5.1' => [
      uiText(
        language,
        'Improved creature pages, loot, maps and defenses.',
        'Fichas, botín, mapas y defensas mejorados.',
        'Улучшены карточки, добыча, карты и оборона.',
        'Melhorias nas fichas, saque, mapas e defesas.',
      ),
      uiText(
        language,
        'Grounded 2 taming guide with eggs and recipes.',
        'Guía de domesticación de Grounded 2 con huevos y recetas.',
        'Приручение в Grounded 2: яйца и рецепты.',
        'Guia de domesticação de Grounded 2 com ovos e receitas.',
      ),
    ],
    _ => const [],
  };

  String fixesFor(String version) => version == '1.5.1' ? fixes : '';
  String get fixes => uiText(
    language,
    'New Game+, location and flight fixes.',
    'Correcciones de New Game+, ubicaciones y vuelo.',
    'Исправления New Game+, местоположения и полёта.',
    'Correções de New Game+, locais e voo.',
  );
  String get closing => uiText(
    language,
    'We polished the bugs until they shone.',
    'Pulimos los bugs hasta dejarlos brillantes.',
    'Мы отполировали баги до блеска.',
    'Polimos os bugs até deixá-los brilhantes.',
  );
}
