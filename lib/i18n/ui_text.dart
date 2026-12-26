/// Short interface labels shared by the four published locales.
String uiText(String language, String en, String es, String ru, String pt) =>
    switch (language) {
      'es' => es,
      'ru' => ru,
      'pt' || 'pt-BR' => pt,
      _ => en,
    };
