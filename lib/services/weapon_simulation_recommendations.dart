import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/weapon_route_eligibility.dart';
import 'g1_weapon_simulator.dart';
import 'g2_variant_profile.dart';
import 'g2_weapon_simulator.dart';
import 'recommendation_model_codec.dart';
import 'weapon_recommendations_v2.dart';

/// Loads only the selected encounter. Coverage describes static evidence and
/// keeps unresolved identities separate from the executable models.
class WeaponSimulationRepository {
  static Future<G2VariantProfiles>? _variantProfiles;
  static final _affinityMedia = <String, Future<Map<String, dynamic>>>{};

  static Future<G2VariantProfiles> variantProfiles() =>
      _variantProfiles ??= () async {
        final json =
            jsonDecode(
                  await rootBundle.loadString(
                    'assets/data/weapon_models_v2/g2_variant_profiles.json',
                  ),
                )
                as Map<String, dynamic>;
        return G2VariantProfiles(json);
      }();

  static Future<Map<String, dynamic>> variant(
    String game,
    String id, {
    String? encounterId,
    String? infusionId,
  }) async {
    final profile = game == 'g2'
        ? (await variantProfiles()).resolve(
            id,
            encounterId: encounterId,
            infusionId: infusionId,
          )
        : null;
    Map<String, dynamic>? base;
    if (profile != null &&
        encounterId != null &&
        profile.data['baseModelReuseCandidate'] == true) {
      base = await encounter(game, id);
      if (profile.matchesBaseModel(base)) {
        return {
          ...base,
          'sourceVariant': profile,
          'variant': true,
          'variantModelVerified': true,
        };
      }
    }
    String? medium;
    if (profile?.data['lineageVerified'] == true) {
      final context =
          base ??
          await _affinityMedia.putIfAbsent('$game:$id', () async {
            final model = await encounter(game, id);
            return {'medium': model['medium'], 'movement': model['movement']};
          });
      final candidate = context['medium'];
      final movement = context['movement'];
      final variantMovement = profile!.movement;
      final sameMovement =
          movement is Map &&
          variantMovement.isNotEmpty &&
          variantMovement.entries.every((e) => movement[e.key] == e.value);
      final canUseMedium = candidate == 'surface'
          ? (variantMovement['MaxWalkSpeed'] is num &&
                    (variantMovement['MaxWalkSpeed'] as num) > 0) ||
                (variantMovement['MaxFlySpeed'] is num &&
                    (variantMovement['MaxFlySpeed'] as num) > 0)
          : candidate == 'underwater' &&
                variantMovement['MaxSwimSpeed'] is num &&
                (variantMovement['MaxSwimSpeed'] as num) > 0;
      if (sameMovement && canUseMedium) medium = candidate as String;
    }
    return {
      'medium': 'unknown',
      'sourceVariant': profile,
      'variant': true,
      if (medium == 'surface' || medium == 'underwater')
        'affinityMedium': medium,
    };
  }

  static Future<Map<String, dynamic>>? _coverage;
  static final _constants = <String, Future<Map<String, dynamic>>>{};
  static Future<Map<String, dynamic>> constants(String game) =>
      _constants.putIfAbsent(
        game,
        () async =>
            jsonDecode(
                  await rootBundle.loadString(
                    'assets/data/weapon_models_v2/$game/constants.json',
                  ),
                )
                as Map<String, dynamic>,
      );
  static Future<Map<String, dynamic>> coverage() =>
      _coverage ??= _loadCoverage();
  static Future<Map<String, dynamic>> _loadCoverage() async =>
      jsonDecode(
            await rootBundle.loadString(
              'assets/data/weapon_models_v2/coverage.json',
            ),
          )
          as Map<String, dynamic>;

  static Future<Map<String, dynamic>> encounter(
    String game,
    String id, [
    String? medium,
  ]) async {
    final all = (await coverage())[game] as Map;
    final resolution = (await coverage())['coverageResolution'] as Map;
    final details =
        (resolution['${game}Gaps'] as Map)[medium == null ? id : '$id@$medium'];
    final variant = (resolution['${game}Variants'] as Map)[id];
    final evidence = <String, dynamic>{
      'coverageDetails': details,
      'variantDetails': variant,
      'nativeEvidence': resolution[game == 'g1' ? 'g1Native' : 'g2Special'],
    };
    final contexts = (all['contexts'] as Map)[id] as Map?;
    if (contexts != null && medium == null) {
      return {
        ...evidence,
        'medium': 'unknown',
        'contextRequired': true,
        'availableMedia': contexts.keys.toList(),
      };
    }
    final modelId = contexts == null ? id : contexts[medium];
    if (modelId is! String ||
        (all['gaps'] as Map).containsKey(modelId) ||
        (contexts == null && !(all['models'] as List).contains(id))) {
      return {
        ...evidence,
        'medium': 'unknown',
        'gaps':
            (all['gaps'] as Map)[medium == null ? id : '$id@$medium'] ??
            ['no_resolved_source_profile'],
      };
    }
    final bytes = await rootBundle.load(
      'assets/data/weapon_models_v2/$game/$modelId.axm',
    );
    final model = decodeRecommendationModel(bytes);
    model['constants'] = await constants(game);
    model.addAll(evidence);
    model['game'] = game;
    model['modelId'] = modelId;
    model['weaponGaps'] = all['weaponGaps'];
    return model;
  }
}

typedef SimulationRequest = ({
  Map<String, dynamic> encounter,
  WeaponOptions options,
  WeaponRecommendationMode mode,
  String medium,
  int ng,
  List<WeaponChoice> profiles,
  bool perfect,
});

List<WeaponEstimate> simulateWeaponRecommendations(SimulationRequest request) =>
    const WeaponSimulationEngine().recommend(
      encounter: request.encounter,
      options: practicalWeaponOptions(request.options),
      mode: request.mode,
      medium: request.medium,
      ng: request.ng,
      profiles: request.profiles,
      perfect: request.perfect,
    );

/// Runs the timed model for the actual configuration. Sensitivities represent
/// alternative assumptions, never probabilities or measured game outcomes.
class WeaponSimulationEngine {
  const WeaponSimulationEngine();

  /// Modificador directo de la fuente para un tipo. No es daño final y no
  /// incorpora efectos globales, condiciones, estados ni acumulaciones.
  double? directVariantModifier(G2VariantProfile profile, String damageType) =>
      profile.directDamageModifier(damageType);

  List<WeaponEstimate> recommend({
    required Map<String, dynamic> encounter,
    required WeaponOptions options,
    required WeaponRecommendationMode mode,
    required String medium,
    int ng = 0,
    List<WeaponChoice> profiles = const [],
    bool perfect = false,
  }) {
    // Los perfiles estáticos de variante carecen de impactos retargeteados.
    if ((encounter['variant'] == true &&
            encounter['variantModelVerified'] != true) ||
        encounter['medium'] != medium ||
        encounter['plans'] is! List ||
        (options.game == 'g2' && ng != 0)) {
      return [];
    }
    final plans = (encounter['plans'] as List)
        .cast<Map>()
        .map((p) => p.cast<String, dynamic>())
        .toList();
    final constants = (encounter['constants'] as Map).cast<String, dynamic>();
    final rollSets = encounter['rollSets'] as List? ?? const [];
    final byKey = <String, Map<String, dynamic>>{};
    String key(String w, String a, String m, String r, String f) =>
        '$w\u0000$a\u0000$m\u0000$r\u0000$f';
    for (final p in plans) {
      byKey[key(
            p['weapon'] as String,
            p['ammo'] as String,
            p['mode'] as String,
            p['route'] as String,
            p['flavor'] as String,
          )] =
          p;
    }
    final g1 = G1WeaponSimulator(constants);
    final g2 = G2WeaponSimulator(constants);
    WeaponEstimate evaluate(WeaponChoice c) {
      final threshold = options.game == 'g1' ? 5 : 3;
      final flavor = c.level <= threshold ? 'base' : c.flavor;
      final p =
          byKey[key(c.weapon, c.ammo, c.attackMode, c.attackRoute, flavor)];
      WeaponEstimate unavailable() => WeaponEstimate.simulated(
        c,
        cases: 0,
        wins: 0,
        fastest: null,
        slowest: null,
        group: 'unmodeled',
      );
      if (p == null) return unavailable();
      final times = <double>[];
      var cases = 0;
      if (options.game == 'g1') {
        final rollIndex = p['rollSet'] as int?;
        final rolls = rollIndex == null
            ? const <String, dynamic>{}
            : (rollSets[rollIndex] as Map).cast<String, dynamic>();
        if (c.rolls.any((r) => !rolls.containsKey(r))) return unavailable();
        final plan = {...p, 'rolls': rolls};
        for (final health
            in ng >= 2 ? ['additive', 'compound'] : ['additive']) {
          cases++;
          final t = g1.simulate(
            encounter,
            plan,
            level: c.level,
            ng: ng,
            healthPolicy: health,
            rolls: c.rolls,
          );
          if (t != null) times.add(t);
        }
      } else {
        final w = options.weapons[c.weapon]!;
        if (!(p['tiers'] as Map).containsKey('${c.tier}')) return unavailable();
        final upgraded = c.tier != w.originalTier;
        final ranged = p['ranged'] == true;
        final charge = c.attackMode == 'normal' && !ranged
            ? byKey[key(c.weapon, c.ammo, 'charged', c.attackRoute, flavor)]
            : null;
        for (final scenario in ['balanced', 'guard_pass']) {
          for (final rate in c.level == 0 ? [.05] : [.05, .1]) {
            for (final rule
                in upgraded ? ['absolute', 'cumulative'] : ['cumulative']) {
              for (final order
                  in upgraded
                      ? ['tier_then_forge', 'forge_then_tier']
                      : ['tier_then_forge']) {
                for (final scope
                    in upgraded && ranged ? ['per_hit', 'none'] : ['per_hit']) {
                  cases++;
                  final t = g2.simulate(
                    encounter,
                    p,
                    level: c.level,
                    tier: c.tier,
                    baseRate: rate,
                    tierRule: rule,
                    order: order,
                    projectileScope: scope,
                    scenario: scenario,
                    chargePlan: charge,
                  );
                  if (t != null) times.add(t);
                }
              }
            }
          }
        }
      }
      times.sort();
      return WeaponEstimate.simulated(
        c,
        group:
            c.attackMode == 'perfect' ||
                (options.game == 'g2' && c.flavor == 'WeaponUpgrade.Special')
            ? 'conditional'
            : 'simulated',
        cases: cases,
        wins: times.length,
        fastest: times.isEmpty ? null : times.first,
        slowest: times.isEmpty ? null : times.last,
      );
    }

    final out = <WeaponEstimate>[];
    if (mode == WeaponRecommendationMode.equipment) {
      for (final c in profiles) {
        if (options.valid(c, ng, medium)) out.add(evaluate(c));
      }
    } else {
      for (final w in options.weaponList) {
        if (w.infused && ng < 4) continue;
        final paths = w.paths(ng);
        final levels = paths.keys.map(int.parse).toList()..sort();
        if (levels.isEmpty) continue;
        final level = mode == WeaponRecommendationMode.maximum
            ? levels.last
            : levels.first;
        final tiers =
            mode == WeaponRecommendationMode.maximum && options.game == 'g2'
            ? [w.tiers.last]
            : [w.originalTier];
        for (final flavor in w.flavors(ng, level)) {
          for (final tier in tiers) {
            for (final route in w.routes(medium)) {
              final attack = route['attack_mode'] as String;
              if (attack == 'perfect' && (!perfect || options.game != 'g2')) {
                continue;
              }
              final c = WeaponChoice(
                instanceId: '',
                weapon: w.id,
                level: level,
                tier: tier,
                flavor: flavor,
                ammo: route['ammo'] as String,
                attackMode: attack,
                attackRoute: route['attack_route'] as String,
              );
              final r = evaluate(c);
              if (r.group != 'unmodeled') out.add(r);
            }
          }
        }
      }
    }
    out.sort((a, b) {
      if (a.robust != b.robust) return a.robust ? -1 : 1;
      final t = (a.slowest ?? double.infinity).compareTo(
        b.slowest ?? double.infinity,
      );
      if (t != 0) return t;
      final fast = (a.fastest ?? double.infinity).compareTo(
        b.fastest ?? double.infinity,
      );
      return fast != 0 ? fast : a.weapon.compareTo(b.weapon);
    });
    if (mode == WeaponRecommendationMode.equipment) return out;
    final seen = <String>{};
    return out.where((r) => seen.add(r.weapon)).toList(growable: false);
  }
}

/// Keep expensive timed comparisons off the UI isolate.
Future<List<WeaponEstimate>> runWeaponSimulation(SimulationRequest request) =>
    compute(simulateWeaponRecommendations, request);

typedef InfusedRequest = ({
  Map<String, dynamic> encounter,
  WeaponOptions options,
  WeaponEstimate reference,
  String medium,
  int ng,
});
typedef InfusedAnalysis = ({String? grade, List<WeaponEstimate> examples});

/// Distinct-family pairs are hypotheses. Coexistence and drop probabilities
/// are not established by this model.
InfusedAnalysis analyzeInfusedWeapon(InfusedRequest request) {
  final e = request.encounter, r = request.reference;
  if (request.options.game != 'g1' ||
      request.ng < 4 ||
      request.options.weapons[r.weapon]?.infused != true) {
    return (grade: null, examples: []);
  }
  final maximum = const WeaponSimulationEngine().recommend(
    encounter: e,
    options: request.options,
    mode: WeaponRecommendationMode.maximum,
    medium: request.medium,
    ng: request.ng,
  );
  final robust = maximum.where((x) => x.robust && x.slowest != null).toList();
  final selected = robust.where((x) => x.weapon == r.weapon).firstOrNull;
  final ratio = selected == null || robust.isEmpty || robust.first.slowest! <= 0
      ? null
      : selected.slowest! / robust.first.slowest!;
  final grade = ratio == null
      ? null
      : ratio <= 1.10
      ? 'S'
      : ratio <= 1.25
      ? 'A'
      : ratio <= 1.50
      ? 'B'
      : 'C';
  final plans = (e['plans'] as List).cast<Map>();
  final p = plans
      .where(
        (p) =>
            p['weapon'] == r.weapon &&
            p['ammo'] == r.ammo &&
            p['mode'] == r.attackMode &&
            p['route'] == r.attackRoute &&
            p['flavor'] == (r.level <= 5 ? 'base' : r.flavor),
      )
      .firstOrNull;
  if (p == null || p['rollSet'] == null) return (grade: grade, examples: []);
  final rolls = ((e['rollSets'] as List)[p['rollSet'] as int] as Map)
      .cast<String, dynamic>();
  final names = rolls.keys.toList();
  String family(String s) => s.replaceFirst(RegExp(r'^Tier[0-9]+'), '');
  final sim = G1WeaponSimulator(
    (e['constants'] as Map).cast<String, dynamic>(),
  );
  final examples = <WeaponEstimate>[];
  for (var i = 0; i < names.length; i++) {
    for (var j = i + 1; j < names.length; j++) {
      if (family(names[i]) == family(names[j])) continue;
      final pair = [names[i], names[j]], times = <double>[];
      for (final health in ['additive', 'compound']) {
        final t = sim.simulate(
          e,
          {...p.cast<String, dynamic>(), 'rolls': rolls},
          level: r.level,
          ng: request.ng,
          healthPolicy: health,
          rolls: pair,
        );
        if (t != null) times.add(t);
      }
      times.sort();
      final c = WeaponChoice(
        instanceId: '',
        weapon: r.weapon,
        level: r.level,
        tier: r.tier,
        flavor: r.flavor,
        ammo: r.ammo,
        attackMode: r.attackMode,
        attackRoute: r.attackRoute,
        rolls: pair,
      );
      examples.add(
        WeaponEstimate.simulated(
          c,
          cases: 2,
          wins: times.length,
          fastest: times.isEmpty ? null : times.first,
          slowest: times.isEmpty ? null : times.last,
        ),
      );
    }
  }
  examples.sort(
    (a, b) => a.robust != b.robust
        ? (a.robust ? -1 : 1)
        : (a.slowest ?? double.infinity).compareTo(
            b.slowest ?? double.infinity,
          ),
  );
  return (grade: grade, examples: examples.take(5).toList());
}

Future<InfusedAnalysis> runInfusedAnalysis(InfusedRequest request) =>
    compute(analyzeInfusedWeapon, request);
