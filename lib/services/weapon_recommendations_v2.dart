import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/local_storage.dart';
import '../data/weapon_presentation.dart';

enum WeaponRecommendationMode { base, equipment, maximum }

class WeaponChoice {
  const WeaponChoice({
    required this.instanceId,
    required this.weapon,
    required this.level,
    required this.tier,
    required this.flavor,
    required this.ammo,
    required this.attackMode,
    required this.attackRoute,
    this.rolls = const [],
    this.equipped = false,
  });

  final String instanceId;
  final String weapon;
  final int level;
  final int tier;
  final String flavor;
  final String ammo;
  final String attackMode;
  final String attackRoute;
  final List<String> rolls;
  final bool equipped;

  WeaponChoice withEquipped(bool value) => WeaponChoice(
    instanceId: instanceId,
    weapon: weapon,
    level: level,
    tier: tier,
    flavor: flavor,
    ammo: ammo,
    attackMode: attackMode,
    attackRoute: attackRoute,
    rolls: rolls,
    equipped: value,
  );

  Map<String, dynamic> toJson() => {
    'id': instanceId,
    'weapon': weapon,
    'level': level,
    'tier': tier,
    'flavor': flavor,
    'ammo': ammo,
    'attackMode': attackMode,
    'attackRoute': attackRoute,
    'rolls': rolls,
    'equipped': equipped,
  };

  factory WeaponChoice.fromJson(Map<String, dynamic> json) => WeaponChoice(
    instanceId: json['id'] as String,
    weapon: json['weapon'] as String,
    level: json['level'] as int,
    tier: json['tier'] as int,
    flavor: json['flavor'] as String,
    ammo: json['ammo'] as String,
    attackMode: json['attackMode'] as String,
    attackRoute: json['attackRoute'] as String,
    rolls: List<String>.from(json['rolls'] as List? ?? const []),
    equipped: json['equipped'] == true,
  );
}

class WeaponOption {
  WeaponOption(this.data);
  final Map<String, dynamic> data;
  String get id => data['id'] as String;
  int get originalTier => data['original_tier'] as int;
  bool get infused => data['infused'] == true;
  List<int> get tiers => List<int>.from(data['valid_tiers'] as List);

  Map<String, dynamic> paths(int ng) {
    final all = data['level_paths_by_ng'] as Map;
    final key = ng >= 4
        ? '4'
        : ng >= 1
        ? '1'
        : '0';
    return (all[key] as Map? ?? const {}).cast<String, dynamic>();
  }

  List<String> flavors(int ng, int level) =>
      List<String>.from(paths(ng)['$level'] as List? ?? const []);

  List<Map<String, dynamic>> routes(String medium) {
    final all = data['routes_by_medium'] as Map;
    return (all[medium] as List? ?? const [])
        .whereType<Map>()
        .map((row) => row.cast<String, dynamic>())
        .toList(growable: false);
  }
}

class WeaponOptions {
  WeaponOptions(
    this.game,
    this.weapons,
    this.rolls,
    this.modeledRolls,
    this.ammoTiers,
    this.encounterIds,
  );
  final String game;
  final Map<String, WeaponOption> weapons;
  late final List<WeaponOption> weaponList = weapons.values.toList(
    growable: false,
  );
  final List<String> rolls;
  final Set<String> modeledRolls;
  final Map<String, int> ammoTiers;
  final Set<String> encounterIds;

  factory WeaponOptions.fromJson(Map<String, dynamic> json) => WeaponOptions(
    json['game'] as String,
    {
      for (final row in (json['weapons'] as List).whereType<Map>())
        row['id'] as String: WeaponOption(row.cast<String, dynamic>()),
    },
    List<String>.from(json['roll_pool'] as List),
    Set<String>.from(json['modeled_roll_pool'] as List),
    (json['ammo_tiers'] as Map? ?? const {}).cast<String, int>(),
    Set<String>.from(json['encounter_ids'] as List? ?? const []),
  );

  /// A missing route can be explicitly reselected in the editor. Identity,
  /// progression and saved effect values must remain representable.
  bool canOpenEditor(WeaponChoice choice, int ng) {
    final w = weapons[choice.weapon];
    if (w == null ||
        !w.tiers.contains(choice.tier) ||
        !w.flavors(ng, choice.level).contains(choice.flavor) ||
        (w.routes('surface').isEmpty && w.routes('underwater').isEmpty)) {
      return false;
    }
    if (w.infused) {
      return ng >= 4 &&
          choice.rolls.length == 2 &&
          choice.rolls.toSet().length == 2 &&
          choice.rolls.every(rolls.contains);
    }
    return choice.rolls.isEmpty;
  }

  /// Editing must never substitute another item when the current progression
  /// cannot represent a saved copy. Both combat media are valid editor routes.
  bool canEdit(WeaponChoice choice, int ng) =>
      valid(choice, ng, 'surface') || valid(choice, ng, 'underwater');

  bool valid(WeaponChoice choice, int ng, String medium) {
    final w = weapons[choice.weapon];
    if (w == null ||
        !w.tiers.contains(choice.tier) ||
        !w.flavors(ng, choice.level).contains(choice.flavor)) {
      return false;
    }
    if (w.infused &&
        (ng < 4 ||
            choice.rolls.length != 2 ||
            choice.rolls.toSet().length != 2 ||
            !choice.rolls.every(rolls.contains))) {
      return false;
    }
    if (!w.infused && choice.rolls.isNotEmpty) return false;
    return w
        .routes(medium)
        .any(
          (r) =>
              r['ammo'] == choice.ammo &&
              r['attack_mode'] == choice.attackMode &&
              r['attack_route'] == choice.attackRoute,
        );
  }
}

class WeaponEstimate {
  WeaponEstimate.simulated(
    WeaponChoice choice, {
    required this.cases,
    required this.wins,
    required this.fastest,
    required this.slowest,
    this.group = 'simulated',
  }) : weapon = choice.weapon,
       level = choice.level,
       tier = choice.tier,
       flavor = choice.flavor,
       ammo = choice.ammo,
       attackMode = choice.attackMode,
       attackRoute = choice.attackRoute,
       rolls = choice.rolls,
       instanceId = choice.instanceId.isEmpty ? null : choice.instanceId;

  factory WeaponEstimate.fromRow(
    List<dynamic> row,
    WeaponOptions options,
    String medium,
  ) {
    final weapon = options.weaponList[row[0] as int];
    final route = weapon.routes(medium)[row[4] as int];
    return WeaponEstimate._(
      weapon.id,
      row[1] as int,
      row[2] as int,
      row[3] as String,
      route['ammo'] as String,
      route['attack_mode'] as String,
      route['attack_route'] as String,
      row[5] == 1 ? 'conditional_results' : 'results',
      row[6] as int,
      row[7] as int,
      (row[8] as num?)?.toDouble(),
      (row[9] as num?)?.toDouble(),
      row.length > 10 ? List<String>.from(row[10] as List) : const [],
    );
  }

  WeaponEstimate._(
    this.weapon,
    this.level,
    this.tier,
    this.flavor,
    this.ammo,
    this.attackMode,
    this.attackRoute,
    this.group,
    this.cases,
    this.wins,
    this.fastest,
    this.slowest,
    this.rolls,
  );

  final String weapon, flavor, ammo, attackMode, attackRoute, group;
  final int level, tier, cases, wins;
  final double? fastest, slowest;
  final List<String> rolls;
  String? instanceId;
  bool get robust => cases > 0 && wins == cases;

  bool matches(WeaponChoice c) =>
      weapon == c.weapon &&
      level == c.level &&
      tier == c.tier &&
      flavor == c.flavor &&
      ammo == c.ammo &&
      attackMode == c.attackMode &&
      attackRoute == c.attackRoute &&
      (List<String>.of(rolls)..sort()).join('|') ==
          (List<String>.of(c.rolls)..sort()).join('|');
}

class WeaponRecommendationRepository {
  static final _options = <String, Future<WeaponOptions>>{};
  static final _encounters = <String, Future<Map<String, dynamic>>>{};
  static Future<WeaponOptions> options(String game) =>
      _options.putIfAbsent(game, () async {
        await WeaponPresentation.load(game);
        return WeaponOptions.fromJson(
          jsonDecode(
                await rootBundle.loadString(
                  'assets/data/recommendations_v2/$game/options.json',
                ),
              )
              as Map<String, dynamic>,
        );
      });

  static Future<Map<String, dynamic>> encounter(String game, String id) =>
      _encounters.putIfAbsent('$game:$id', () async {
        if (!(await options(game)).encounterIds.contains(id)) {
          return {'medium': 'unknown'};
        }
        try {
          return jsonDecode(
                await rootBundle.loadString(
                  'assets/data/recommendations_v2/$game/$id.json',
                ),
              )
              as Map<String, dynamic>;
        } on FlutterError {
          return {'medium': 'unknown'};
        }
      });

  static String _key(String game) => 'weapon_profiles_v2_$game';
  static List<WeaponChoice> profiles(String game) {
    final raw = LocalStorage.getString(_key(game));
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .whereType<Map>()
          .map((row) => WeaponChoice.fromJson(row.cast<String, dynamic>()))
          .toList();
    } on FormatException {
      return [];
    } on TypeError {
      return [];
    }
  }

  static Future<void> save(String game, List<WeaponChoice> choices) =>
      LocalStorage.setString(
        _key(game),
        jsonEncode(choices.map((c) => c.toJson()).toList()),
      );
}

class WeaponRecommendationEngine {
  const WeaponRecommendationEngine();

  /// Relative to the best robust, unrolled maximum in the same encounter.
  String? infusedGrade({
    required Map<String, dynamic> encounter,
    required WeaponOptions options,
    required String weapon,
    required String medium,
  }) {
    if (options.game != 'g1' ||
        encounter['medium'] != medium ||
        options.weapons[weapon]?.infused != true) {
      return null;
    }
    final rows = (encounter['4:maximum'] as List? ?? const [])
        .whereType<List>()
        .where((r) => r.length == 10 || r.length == 11)
        .map((r) => WeaponEstimate.fromRow(r, options, medium))
        .where(
          (r) =>
              r.group == 'results' &&
              r.robust &&
              r.slowest != null &&
              r.rolls.isEmpty,
        );
    double? best;
    double? selected;
    for (final row in rows) {
      final time = row.slowest!;
      if (best == null || time < best) best = time;
      if (row.weapon == weapon && (selected == null || time < selected)) {
        selected = time;
      }
    }
    if (best == null || selected == null || best <= 0) return null;
    final ratio = selected / best;
    return ratio <= 1.10
        ? 'S'
        : ratio <= 1.25
        ? 'A'
        : ratio <= 1.50
        ? 'B'
        : 'C';
  }

  /// Previously evaluated examples only, kept separate from owned equipment.
  List<WeaponEstimate> rollExamples({
    required Map<String, dynamic> encounter,
    required WeaponOptions options,
    required WeaponEstimate reference,
    required String medium,
  }) {
    if (options.game != 'g1' || encounter['medium'] != medium) return [];
    final rows = (encounter['4:owned'] as List? ?? const [])
        .whereType<List>()
        .where((r) => r.length == 11)
        .map((r) => WeaponEstimate.fromRow(r, options, medium))
        .where(
          (r) =>
              r.rolls.isNotEmpty &&
              r.weapon == reference.weapon &&
              r.level == reference.level &&
              r.flavor == reference.flavor &&
              r.ammo == reference.ammo &&
              r.attackMode == reference.attackMode &&
              r.attackRoute == reference.attackRoute,
        )
        .toList();
    rows.sort(
      (a, b) => (a.slowest ?? double.infinity).compareTo(
        b.slowest ?? double.infinity,
      ),
    );
    return rows;
  }

  List<WeaponEstimate> recommend({
    required Map<String, dynamic> encounter,
    required WeaponOptions options,
    required WeaponRecommendationMode mode,
    required String medium,
    int ng = 0,
    List<WeaponChoice> profiles = const [],
    bool perfect = false,
  }) {
    if (options.game == 'g2' && ng != 0) return [];
    if (encounter['contextRequired'] == true) return [];
    if (encounter['medium'] != medium) return [];
    final key =
        '$ng:${mode == WeaponRecommendationMode.maximum ? 'maximum' : 'base'}';
    if (medium == 'unknown') return [];
    final rows = <dynamic>[
      ...?encounter[key] as List?,
      if (mode == WeaponRecommendationMode.equipment)
        ...?encounter['$ng:owned'] as List?,
      if (mode == WeaponRecommendationMode.equipment)
        ...?encounter['$ng:maximum'] as List?,
    ];
    final estimates = rows
        .whereType<List>()
        .where((r) => r.length == 10 || r.length == 11)
        .map((r) => WeaponEstimate.fromRow(r, options, medium))
        .where((r) => r.cases > 0);
    final out = <WeaponEstimate>[];
    if (mode == WeaponRecommendationMode.equipment) {
      for (final profile in profiles) {
        if (!options.valid(profile, ng, medium)) continue;
        for (final row in estimates.where((r) => r.matches(profile))) {
          row.instanceId = profile.instanceId;
          out.add(row);
        }
      }
    } else {
      out.addAll(
        estimates.where(
          (r) =>
              r.group == 'results' ||
              (perfect &&
                  r.group == 'conditional_results' &&
                  r.attackMode == 'perfect'),
        ),
      );
    }
    out.sort((a, b) {
      if (a.robust != b.robust) return a.robust ? -1 : 1;
      final time = (a.slowest ?? double.infinity).compareTo(
        b.slowest ?? double.infinity,
      );
      return time != 0 ? time : a.weapon.compareTo(b.weapon);
    });
    if (mode == WeaponRecommendationMode.equipment) {
      final seen = <String>{};
      return out.where((r) => seen.add(r.instanceId!)).toList(growable: false);
    }
    final seen = <String>{};
    return out.where((r) => seen.add(r.weapon)).toList(growable: false);
  }
}
