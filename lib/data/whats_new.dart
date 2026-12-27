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
  List<String> highlightsFor(String version) => version == '1.5.1'
      ? [
          uiText(
            language,
            'Brazilian Portuguese is now available.',
            'Disponible el portugués de Brasil.',
            'Доступен португальский язык (Бразилия).',
            'Disponível em português do Brasil.',
          ),
          uiText(
            language,
            'Explore the Grounded 1 catalog and encounter maps.',
            'Explora el catálogo y los mapas de encuentros de Grounded 1.',
            'Изучайте каталог и карты встреч Grounded 1.',
            'Explore o catálogo e os mapas de encontros de Grounded 1.',
          ),
          uiText(
            language,
            'The updated recommender explains its estimates.',
            'El recomendador renovado explica sus estimaciones.',
            'Обновлённые рекомендации объясняют оценки.',
            'O recomendador atualizado explica suas estimativas.',
          ),
          uiText(
            language,
            'Creature pages show mobility and stun resistance where verified.',
            'Las fichas muestran movilidad y resistencia al aturdimiento cuando hay datos verificados.',
            'В карточках показаны подвижность и сопротивление оглушению при наличии данных.',
            'As fichas mostram mobilidade e resistência ao atordoamento quando verificadas.',
          ),
          uiText(
            language,
            'Explore the Grounded 2 taming guide for eggs, ingredients and unlocks.',
            'Consulta la guía de domesticación de Grounded 2 con huevos, ingredientes y desbloqueos.',
            'В руководстве по приручению Grounded 2 доступны яйца, ингредиенты и разблокировки.',
            'Consulte o guia de domesticação de Grounded 2 com ovos, ingredientes e desbloqueios.',
          ),
          uiText(
            language,
            'Loot displays item icons and individual roll chances.',
            'El botín muestra iconos y probabilidades por tirada.',
            'В добыче показаны значки предметов и шансы отдельных бросков.',
            'O saque mostra ícones e chances por rolagem.',
          ),
        ]
      : const [];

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
