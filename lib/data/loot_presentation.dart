import '../models/enemy.dart';

/// Player-facing labels for legacy loot entries stored as English strings.
String localizedLootName(LocalizedText name, String language) {
  const labels = <String, LocalizedText>{
    'Ant Head': LocalizedText(
      en: 'Ant Head',
      es: 'Cabeza de hormiga',
      ru: 'Голова муравья',
      ptBr: 'Cabeça de formiga',
    ),
    'Ant Part': LocalizedText(
      en: 'Ant Part',
      es: 'Parte de hormiga',
      ru: 'Часть муравья',
      ptBr: 'Parte de formiga',
    ),
    'Red Ant Head': LocalizedText(
      en: 'Red Ant Head',
      es: 'Cabeza de hormiga roja',
      ru: 'Голова красного муравья',
      ptBr: 'Cabeça de formiga vermelha',
    ),
    'Red Ant Part': LocalizedText(
      en: 'Red Ant Part',
      es: 'Parte de hormiga roja',
      ru: 'Часть красного муравья',
      ptBr: 'Parte de Formiga Vermelha',
    ),
  };
  final translated = switch (language) {
    'es' => name.es,
    'ru' => name.ru,
    'pt' || 'pt-BR' => name.ptBr,
    _ => name.en,
  };
  return translated ??
      labels[name.en]?.resolve(language) ??
      name.resolve(language);
}
