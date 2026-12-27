import 'dart:convert';

import 'package:flutter/services.dart';

import '../i18n/pt_br_preview_values.dart';
import '../i18n/ui_text.dart';
import 'effect_catalog.dart';
import 'native_item_repository.dart';
import 'g1_weapon_details.dart';

/// Presentation of source IDs. Stored choices always retain their original IDs.
class WeaponPresentation {
  const WeaponPresentation._();

  static final _names = <String, Map<String, dynamic>>{};
  static final _icons = <String, Map<String, String>>{};

  static String? icon(String game, String id) =>
      _icons[game]?[id] ??
      NativeItemRepository.cached?.item(game, id)?['icon'] as String?;
  static final _loads = <String, Future<void>>{};
  static final _g2EditorialSpanish = <String>{};

  static Future<void> load(String game) => _loads.putIfAbsent(game, () async {
    final extraIcons = <String, String>{};
    if (game == 'g2') await NativeItemRepository.load();
    if (game == 'g2') {
      final equipment =
          jsonDecode(
                await rootBundle.loadString('assets/data/g2/equipment.json'),
              )
              as Map;
      _g2EditorialSpanish.addAll([
        for (final item in (equipment['items'] as List).whereType<Map>())
          if ((item['translationStatus'] as Map?)?['es'] ==
              'aphidex_translation')
            item['id'].toString(),
      ]);
      for (final item in (equipment['items'] as List).whereType<Map>()) {
        if (item['icon'] is String && (item['icon'] as String).isNotEmpty) {
          extraIcons[item['id'].toString()] = item['icon'] as String;
        }
      }
    } else if (game == 'g1') {
      final details = await G1WeaponDetails.load();
      for (final entry in details.weapons.entries) {
        final icon = (entry.value as Map)['icon'];
        if (icon is String && icon.isNotEmpty) extraIcons[entry.key] = icon;
      }
    }
    final path = game == 'g1'
        ? 'assets/data/g1_catalog_candidates_v2.json'
        : 'assets/data/g2/catalog_candidates_v2.json';
    final document = jsonDecode(await rootBundle.loadString(path)) as Map;
    _names[game] = {
      for (final item in (document['items'] as List).whereType<Map>())
        item['id'].toString(): item['name'],
    };
    _icons[game] = {
      for (final item in (document['items'] as List).whereType<Map>())
        if (item['icon'] is String && (item['icon'] as String).isNotEmpty)
          item['id'].toString(): item['icon'] as String,
      ...extraIcons,
    };
  });

  static String _t(String l, String en, String es, String ru, String pt) =>
      uiText(l, en, es, ru, pt);

  static String unknown(String l) =>
      _t(l, 'Unknown', 'Desconocido', 'Неизвестно', 'Desconhecido');

  /// Only exact same-game identities may override editorial labels.
  static String? nativeName(String game, String id, String language) {
    final data = NativeItemRepository.cached;
    final item = data?.item(game, id);
    if (item == null) return null;
    final name = data!.name(item, language);
    return name == null || name.isEmpty ? null : name;
  }

  // Preserve reviewed Spanish and editorial Russian. Other languages use
  // the exact same-game item identity when a native name is available.
  static String? preferredWeaponName(String game, String id, String language) {
    if (game != 'g2' ||
        language == 'ru' ||
        (language == 'es' && _g2EditorialSpanish.contains(id))) {
      return null;
    }
    return nativeName(game, id, language);
  }

  // Catalog names are available in English, Spanish and pt-BR for these
  // ammunition IDs. These Russian labels are editorial translations.
  static const _ruAmmo = <String, String>{
    'Arrow': 'Стрела',
    'ArrowCrow': 'Перьевая стрела',
    'ArrowMint': 'Мятная стрела',
    'ArrowPoison': 'Ядовитая стрела',
    'ArrowSalt': 'Соляная стрела',
    'ArrowSour': 'Кислая стрела',
    'ArrowSpicy': 'Острая стрела',
    'ArrowSplinter': 'Стрела из щепок',
    'ArrowSplinterPoison': 'Сверхъядовитая стрела',
    'ArrowEMP': 'Стрела-разрушитель',
    'ArrowGas': 'Газовая стрела',
    'ArrowPollen': 'Пыльцевая стрела',
    'ArrowSplinterGas': 'Сверхгазовая стрела',
    'ArrowUnderwater': 'Гарпунный дротик',
    'GreatArrowCrow': 'Большая стрела',
    'GreatArrowMint': 'Большая мятная стрела',
    'GreatArrowSour': 'Большая кислая стрела',
    'GreatArrowSpicy': 'Большая острая стрела',
    'GreatArrowVenom': 'Большая ядовитая стрела',
    'SplinterShot': 'Выстрел щепками',
    'SplinterShotMint': 'Мятный выстрел',
    'SplinterShotSour': 'Кислый выстрел',
    'SplinterShotSpicy': 'Острый выстрел',
  };

  static String item(String game, String id, String l) {
    final infused = RegExp(
      r'^Infused(Axe|BombGlove|Bow|Club|Crossbow|Dagger|Greatsword|Hammer|Scythe|Spear|Sword)(\d*)$',
    ).firstMatch(id);
    if (infused != null) {
      final names = <String, String>{
        'Axe': _t(
          l,
          'Infused axe',
          'Hacha infundida',
          'Наполненный топор',
          'Machado imbuído',
        ),
        'BombGlove': _t(
          l,
          'Infused bomb glove',
          'Guante bomba infundido',
          'Наполненная бомбовая перчатка',
          'Luva-bomba imbuída',
        ),
        'Bow': _t(
          l,
          'Infused bow',
          'Arco infundido',
          'Наполненный лук',
          'Arco imbuído',
        ),
        'Club': _t(
          l,
          'Infused club',
          'Garrote infundido',
          'Наполненная дубина',
          'Clava imbuída',
        ),
        'Crossbow': _t(
          l,
          'Infused crossbow',
          'Ballesta infundida',
          'Наполненный арбалет',
          'Besta imbuída',
        ),
        'Dagger': _t(
          l,
          'Infused dagger',
          'Daga infundida',
          'Наполненный кинжал',
          'Adaga imbuída',
        ),
        'Greatsword': _t(
          l,
          'Infused greatsword',
          'Mandoble infundido',
          'Наполненный двуручный меч',
          'Espadão imbuído',
        ),
        'Hammer': _t(
          l,
          'Infused hammer',
          'Martillo infundido',
          'Наполненный молот',
          'Martelo imbuído',
        ),
        'Scythe': _t(
          l,
          'Infused scythe',
          'Guadaña infundida',
          'Наполненная коса',
          'Foice imbuída',
        ),
        'Spear': _t(
          l,
          'Infused spear',
          'Lanza infundida',
          'Наполненное копьё',
          'Lança imbuída',
        ),
        'Sword': _t(
          l,
          'Infused sword',
          'Espada infundida',
          'Наполненный меч',
          'Espada imbuída',
        ),
      };
      final suffix = infused.group(2)!;
      return '${names[infused.group(1)]!}${suffix.isEmpty ? '' : ' · T$suffix'}';
    }
    if (game == 'g2') {
      final native = preferredWeaponName(game, id, l);
      if (native != null) return native;
    }
    if (l == 'ru' && _ruAmmo.containsKey(id)) return _ruAmmo[id]!;
    final raw = _names[game]?[id];
    if (l == 'pt' || l == 'pt-BR') {
      final overlay = PtBrPreviewValues.labels['item:$game/$id/name'];
      if (overlay != null) return overlay;
    }
    if (raw is Map) {
      final value = raw[(l == 'pt' ? 'pt-BR' : l)] ?? raw['en'];
      if (value is String && value.isNotEmpty && value != id) return value;
    }
    return unknown(l);
  }

  static String mode(String value, String l) => switch (value) {
    'normal' => _t(l, 'Normal', 'Normal', 'Обычная', 'Normal'),
    'charged' => _t(l, 'Charged', 'Cargado', 'Заряженная', 'Carregado'),
    'perfect' => _t(
      l,
      'Perfect charge',
      'Carga perfecta',
      'Идеальная зарядка',
      'Carga perfeita',
    ),
    _ => unknown(l),
  };

  static String route(String value, String l) => switch (value) {
    'primary' => _t(
      l,
      'Primary attack',
      'Ataque principal',
      'Основная атака',
      'Ataque principal',
    ),
    'alternate' => _t(
      l,
      'Alternate attack',
      'Ataque alternativo',
      'Альтернативная атака',
      'Ataque alternativo',
    ),
    'projectile' => _t(
      l,
      'Projectile attack',
      'Ataque de proyectil',
      'Атака снарядом',
      'Ataque de projétil',
    ),
    'swimming' => _t(
      l,
      'Swimming attack',
      'Ataque al nadar',
      'Атака вплавь',
      'Ataque nadando',
    ),
    '' => unknown(l),
    _ => _t(
      l,
      'Attack sequence',
      'Secuencia de ataque',
      'Последовательность атак',
      'Sequência de ataque',
    ),
  };

  static String routeFor(String value, String l, Iterable<String> routes) {
    if (const {
      'primary',
      'alternate',
      'projectile',
      'swimming',
      '',
    }.contains(value)) {
      return route(value, l);
    }
    final distinct = routes.toSet().toList();
    final index = distinct.indexOf(value);
    return index < 0 ? route(value, l) : '${route(value, l)} #${index + 1}';
  }

  static String upgrade(String value, String l) {
    final raw = value.replaceFirst('WeaponUpgrade.', '');
    final names = <String, String>{
      'base': _t(l, 'Base', 'Base', 'База', 'Base'),
      'Default': _t(l, 'Standard', 'Estándar', 'Стандарт', 'Padrão'),
      'Mint': _t(l, 'Fresh', 'Fresco', 'Свежесть', 'Fresco'),
      'Salt': _t(l, 'Salty', 'Salado', 'Солёный', 'Salgado'),
      'Salty': _t(l, 'Salty', 'Salado', 'Солёный', 'Salgado'),
      'Sour': _t(l, 'Sour', 'Ácido', 'Кислый', 'Azedo'),
      'Spicy': _t(l, 'Spicy', 'Picante', 'Острый', 'Picante'),
      'Special': _t(l, 'Special', 'Especial', 'Особый', 'Especial'),
    };
    for (final key
        in names.keys.toList()..sort((a, b) => b.length.compareTo(a.length))) {
      if (!raw.startsWith(key)) continue;
      final suffix = raw.substring(key.length);
      final type = switch (suffix) {
        '' || 'General' => '',
        'Chop' => _t(l, 'Chopping', 'Corte', 'Рубящий', 'Corte'),
        'Slash' => _t(l, 'Slashing', 'Tajo', 'Режущий', 'Talho'),
        'Smash' => _t(
          l,
          'Smashing',
          'Aplastamiento',
          'Дробящий',
          'Esmagamento',
        ),
        'Stab' => _t(l, 'Stabbing', 'Estocada', 'Колющий', 'Estocada'),
        _ => unknown(l),
      };
      return type.isEmpty ? names[key]! : '${names[key]} · $type';
    }
    return unknown(l);
  }

  // Only exact, unambiguous effect aliases are used. Other rolls keep a
  // numbered unknown label in the editor so distinct choices remain usable.
  static const _rollEffects = <String, String>{
    'ChargeTimeDown': 'attack_charge_time_multiplier',
    'CritDamage': 'critical_damage',
    'CritChance': 'critical_hit_chance',
    'Hauling': 'max_hauling',
    'LifeSteal': 'life_steal',
    'MaxHealth': 'max_health',
    'MovementSpeed': 'move_speed',
    'StaminaRegen': 'stamina_regen_rate',
    'Thorns': 'trigger_thorns',
    'LootLuck': 'luck',
  };

  static String roll(String value, String l, {int? ordinal}) {
    final match = RegExp(r'^Tier([123])(.+)$').firstMatch(value);
    final key = match?.group(2) ?? value;
    final id = _rollEffects[key] ?? key;
    final entry = effectCatalogEntryById(id);
    final label = entry?.nameFor(l) ?? unknown(l);
    final tier = match == null ? '' : 'T${match.group(1)} · ';
    return '$tier$label${entry == null && ordinal != null ? ' #$ordinal' : ''}';
  }
}
