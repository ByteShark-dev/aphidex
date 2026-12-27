import '../i18n/ui_text.dart';

class CreatureDetailPresentation {
  const CreatureDetailPresentation._();

  static String patrol(String language) => uiText(
    language,
    'Patrol · approximate route',
    'Patrulla · recorrido aproximado',
    'Патруль · примерный маршрут',
    'Patrulha · percurso aproximado',
  );

  /// Translate the known attack label without interpreting other summaries.
  static String attackSummary(String value, String language) {
    final match = RegExp(r'^Bite:\s*(\d+(?:\.\d+)?)$').firstMatch(value);
    if (match == null) return value;
    final label = uiText(language, 'Bite', 'Mordisco', 'Укус', 'Mordida');
    return '$label: ${match.group(1)}';
  }
}
