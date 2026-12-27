import 'ui_text.dart';

/// Short guidance for the controls shown in the current interface.
class TutorialCopy {
  const TutorialCopy._();

  // Each tuple contains English, Spanish, Russian and Brazilian Portuguese.
  static const _titles = <String, (String, String, String, String)>{
    'search': (
      'Search enemies fast',
      'Busca criaturas',
      'Поиск существ',
      'Buscar criaturas',
    ),
    'gamePicker': (
      'Choose the game',
      'Elige el juego',
      'Выбор игры',
      'Escolher o jogo',
    ),
    'profile': ('Your profile', 'Tu perfil', 'Ваш профиль', 'Seu perfil'),
    'filters': (
      'Filter the list',
      'Filtra la lista',
      'Фильтры списка',
      'Filtrar a lista',
    ),
    'sort': (
      'Sort the list',
      'Ordena la lista',
      'Сортировка списка',
      'Ordenar a lista',
    ),
    'settings': (
      'Open settings',
      'Abre ajustes',
      'Настройки',
      'Abrir configurações',
    ),
    'equipmentLibrary': ('Equipment', 'Equipo', 'Снаряжение', 'Equipamento'),
    'map': ('Maps', 'Mapas', 'Карты', 'Mapas'),
    'codex': (
      'Open the codex',
      'Abre la enciclopedia',
      'Энциклопедия',
      'Abrir o códice',
    ),
    'detailSummary': (
      'Creature summary',
      'Resumen de criatura',
      'Обзор существа',
      'Resumo da criatura',
    ),
    'detailVariant': (
      'Switch variants',
      'Cambia de variante',
      'Переключение вариантов',
      'Alternar variantes',
    ),
    'detailCombat': (
      'Combat tab',
      'Pestaña Combate',
      'Вкладка боя',
      'Aba Combate',
    ),
    'detailRecommendations': (
      'Weapon recommendations',
      'Recomendaciones de armas',
      'Рекомендации оружия',
      'Recomendações de armas',
    ),
    'detailEffects': (
      'Combat effects',
      'Efectos de combate',
      'Эффекты боя',
      'Efeitos de combate',
    ),
    'detailEffect': (
      'Explore an effect',
      'Consulta un efecto',
      'Подробнее об эффекте',
      'Consultar um efeito',
    ),
    'detailLoot': ('Loot tab', 'Pestaña Botín', 'Вкладка добычи', 'Aba Saque'),
    'detailLocation': (
      'Location tab',
      'Pestaña Ubicación',
      'Вкладка местоположения',
      'Aba Localização',
    ),
    'codexCard': (
      'Effect details',
      'Detalle del efecto',
      'Сведения об эффекте',
      'Detalhes do efeito',
    ),
    'codexEquipment': (
      'Related equipment',
      'Equipo relacionado',
      'Связанное снаряжение',
      'Equipamento relacionado',
    ),
  };

  static const _bodies = <String, (String, String, String, String)>{
    'search': (
      'Find a creature by name with this search bar.',
      'Encuentra una criatura por nombre con esta barra.',
      'Найдите существо по имени в строке поиска.',
      'Encontre uma criatura pelo nome nesta barra.',
    ),
    'gamePicker': (
      'Switch between Grounded 1, Grounded 2 and both games. Shared entries are grouped.',
      'Cambia entre Grounded 1, Grounded 2 y ambos juegos. Las entradas compartidas se agrupan.',
      'Выберите Grounded 1, Grounded 2 или обе игры. Общие записи объединены.',
      'Alterne entre Grounded 1, Grounded 2 e ambos os jogos. As entradas comuns ficam agrupadas.',
    ),
    'profile': (
      'Open your profile to view characters, cards and defeat counts.',
      'Abre tu perfil para ver personajes, tarjetas y eliminaciones.',
      'Откройте профиль, чтобы увидеть персонажей, карточки и число побед.',
      'Abra seu perfil para ver personagens, cartas e contagens de derrotas.',
    ),
    'filters': (
      'Combine filters such as tier, class, danger, favorites and gold cards.',
      'Combina filtros de nivel, clase, peligro, favoritos y tarjetas doradas.',
      'Сочетайте фильтры уровня, класса, опасности, избранного и золотых карточек.',
      'Combine filtros de nível, classe, perigo, favoritos e cartas douradas.',
    ),
    'sort': (
      'Choose the sorting field and ascending or descending order.',
      'Elige el criterio y el orden ascendente o descendente.',
      'Выберите критерий и порядок сортировки.',
      'Escolha o critério e a ordem crescente ou decrescente.',
    ),
    'settings': (
      'Change the theme or language, manage local data, or restart this tutorial in Settings.',
      'En Ajustes puedes cambiar el tema o idioma, gestionar datos locales y repetir el tutorial.',
      'В настройках можно изменить тему и язык, управлять локальными данными и повторить обучение.',
      'Nas configurações você pode mudar o tema ou idioma, gerenciar dados locais e repetir o tutorial.',
    ),
    'equipmentLibrary': (
      'Open Equipment in the main navigation. Choose a game to browse weapons, armor and trinkets and manage your gear.',
      'Abre Equipo en la navegación principal. Elige un juego para consultar armas, armaduras y amuletos y gestionar tu equipo.',
      'Откройте «Снаряжение» в главной навигации. Выберите игру для просмотра оружия, брони и талисманов и управления снаряжением.',
      'Abra Equipamento na navegação principal. Escolha um jogo para consultar armas, armaduras e berloques e gerenciar seu equipamento.',
    ),
    'map': (
      'Open Map from the main navigation. Grounded 1 uses a schematic map. Grounded 2 has Surface and Abyss. To see creature locations, open its Location tab.',
      'Abre Mapa desde la navegación principal. Grounded 1 usa un mapa esquemático. Grounded 2 tiene Superficie y Abismo. Para ver una criatura, abre su pestaña Ubicación.',
      'Откройте карты в главной навигации. В Grounded 1 карта схематическая, в Grounded 2 есть Поверхность и Бездна. Места существа доступны во вкладке местоположения.',
      'Abra Mapas na navegação principal. Grounded 1 usa um mapa esquemático. Grounded 2 tem Superfície e Abismo. Para ver uma criatura, abra a aba Localização.',
    ),
    'codex': (
      'Open the codex to look up damage types, elements and status effects.',
      'Abre la enciclopedia para consultar tipos de daño, elementos y estados.',
      'Откройте энциклопедию для просмотра типов урона, стихий и состояний.',
      'Abra o códice para consultar tipos de dano, elementos e efeitos de estado.',
    ),
    'detailSummary': (
      'Summary shows the creature, danger and tier. When available, check HP, weaknesses and resistances here. The tabs stay visible as you scroll.',
      'Resumen muestra la criatura, el peligro y el nivel. Aquí verás HP, debilidades y resistencias cuando estén disponibles. Las pestañas siguen visibles al desplazarte.',
      'В обзоре видны существо, опасность и уровень. Здесь же доступны здоровье, слабости и сопротивления, если известны. Вкладки остаются при прокрутке.',
      'O resumo mostra a criatura, o perigo e o nível. Consulte vida, fraquezas e resistências quando disponíveis. As abas continuam visíveis ao rolar.',
    ),
    'detailVariant': (
      'Choose a game or variant when available. The sheet updates to the selected version.',
      'Elige un juego o variante cuando esté disponible. La ficha se actualiza con la versión elegida.',
      'Выберите игру или вариант, если они доступны. Карточка обновится для выбранной версии.',
      'Escolha um jogo ou variante quando disponível. A ficha é atualizada para a versão selecionada.',
    ),
    'detailCombat': (
      'Combat shows available attacks and defenses. Check stun, perfect-block estimates, cooldown and movement labels when supported by the data.',
      'Combate muestra ataques y defensas disponibles. Consulta el aturdimiento, las estimaciones de bloqueos perfectos, el tiempo de espera y la movilidad cuando haya datos.',
      'Во вкладке боя показаны доступные атаки и защита. При наличии данных смотрите оглушение, оценку идеальных блоков, задержку и скорость.',
      'Combate mostra ataques e defesas disponíveis. Consulte atordoamento, estimativas de bloqueios perfeitos, recarga e mobilidade quando houver dados.',
    ),
    'detailRecommendations': (
      'Expand weapon recommendations. Base, My equipment and Maximum compare available or hypothetical setups, tiers and ammunition. Times are estimates, not guaranteed results.',
      'Expande las recomendaciones. Base, Mi equipo y Máxima comparan configuraciones disponibles o hipotéticas, niveles y munición. Los tiempos son estimaciones sin garantía.',
      'Разверните рекомендации. «База», «Моё снаряжение» и «Максимум» сравнивают доступные или гипотетические сборки, уровни и боеприпасы. Время — оценка без гарантии.',
      'Expanda as recomendações. Base, Meu equipamento e Máxima comparam configurações disponíveis ou hipotéticas, níveis e munição. Os tempos são estimativas sem garantia.',
    ),
    'detailEffects': (
      'Review the available weaknesses, resistances and effects in Combat. Select an effect icon to learn more.',
      'Consulta debilidades, resistencias y efectos disponibles en Combate. Selecciona un icono de efecto para saber más.',
      'Посмотрите доступные слабости, сопротивления и эффекты в бою. Выберите значок эффекта для подробностей.',
      'Consulte fraquezas, resistências e efeitos disponíveis em Combate. Selecione um ícone de efeito para saber mais.',
    ),
    'detailEffect': (
      'Effect icons open explanations while browsing. Continue to see an example in the codex.',
      'Al consultar la ficha, los iconos de efecto abren explicaciones. Continúa para ver un ejemplo en la enciclopedia.',
      'При просмотре карточки значки эффектов открывают пояснения. Продолжите, чтобы увидеть пример в энциклопедии.',
      'Ao consultar a ficha, os ícones de efeito abrem explicações. Continue para ver um exemplo no códice.',
    ),
    'detailLoot': (
      'Loot shows item icons, quantities and chances when known. Separate rolls and conditions such as waves or NG+ have their own labels.',
      'Botín muestra iconos, cantidades y probabilidades cuando se conocen. Las tiradas y condiciones como oleadas o NG+ se distinguen por separado.',
      'В добыче видны значки предметов, количества и вероятности, если они известны. Броски и условия, включая волны и NG+, отмечены отдельно.',
      'Saque mostra ícones, quantidades e chances quando conhecidas. Sorteios e condições como ondas ou NG+ aparecem separados.',
    ),
    'detailLocation': (
      'In Location, use the map link when available to see the creature or encounter. Markers and routes may be approximate.',
      'En Ubicación, usa el enlace al mapa cuando esté disponible para ver la criatura o encuentro. Los marcadores y recorridos pueden ser aproximados.',
      'Во вкладке местоположения откройте карту, если ссылка доступна. Метки и маршруты могут быть приблизительными.',
      'Em Localização, use o link do mapa quando disponível para ver a criatura ou encontro. Marcadores e trajetos podem ser aproximados.',
    ),
    'codexCard': (
      'The codex explains the selected effect and its available details.',
      'La enciclopedia explica el efecto elegido y sus detalles disponibles.',
      'Энциклопедия объясняет выбранный эффект и доступные сведения.',
      'O códice explica o efeito selecionado e os detalhes disponíveis.',
    ),
    'codexEquipment': (
      'See related equipment when a verified link is available.',
      'Consulta el equipo relacionado cuando exista un vínculo verificado.',
      'Посмотрите связанное снаряжение, если связь подтверждена.',
      'Veja equipamentos relacionados quando houver um vínculo verificado.',
    ),
  };

  static String _localize(
    Map<String, (String, String, String, String)> values,
    String id,
    String language,
  ) {
    final value = values[id]!;
    return uiText(language, value.$1, value.$2, value.$3, value.$4);
  }

  static String title(String id, String language) =>
      _localize(_titles, id, language);
  static String body(String id, String language) =>
      _localize(_bodies, id, language);
}
