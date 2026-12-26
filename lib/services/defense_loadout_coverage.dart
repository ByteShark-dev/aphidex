import 'dart:convert';

import '../models/defense_event.dart';
import 'weapon_recommendations_v2.dart';
import 'weapon_simulation_recommendations.dart';

/// Cantidades identificadas de un evento. Los grupos y el resumen pueden
/// solaparse, por lo que nunca se suman entre sí.
class DefensePopulation {
  DefensePopulation._(
    this.counts,
    this.declared,
    this.partial,
    this.consistent,
  );

  factory DefensePopulation.fromSources({
    required String game,
    required List<DefenseAttacker> attackers,
    required List<ScheduledGroup> groups,
    int? declared,
  }) {
    final counts = <String, int>{};
    var partial = groups.any((g) => g.compositionStatus != 'complete');
    void add(String? id, int count) {
      if (id == null || !id.startsWith('${game}_') || count <= 0) {
        partial = true;
        return;
      }
      counts.update(id, (n) => n + count, ifAbsent: () => count);
    }

    if (attackers.isNotEmpty) {
      for (final attacker in attackers) {
        add(attacker.publicId, attacker.count);
      }
    } else {
      for (final group in groups) {
        for (final creature in group.creatures) {
          add(creature.publicId, creature.count);
        }
      }
    }
    final known = counts.values.fold<int>(0, (a, b) => a + b);
    if (declared == null || declared != known) partial = true;
    return DefensePopulation._(
      Map.unmodifiable(counts),
      declared,
      partial,
      declared == null || (declared >= 0 && known <= declared),
    );
  }

  final Map<String, int> counts;
  final int? declared;
  final bool partial, consistent;
  int get known => counts.values.fold(0, (a, b) => a + b);
}

/// Resultados del motor para una identidad y su medio explícito.
class DefenseTargetResults {
  const DefenseTargetResults(
    this.id,
    this.medium,
    this.estimates,
    this.ranged, {
    this.flightCapable,
  });
  final String id, medium;
  final List<WeaponEstimate> estimates;
  final Map<String, bool> ranged;
  final bool? flightCapable;
}

String defenseConfigurationKey(WeaponEstimate r) => jsonEncode([
  r.weapon,
  r.level,
  r.tier,
  r.flavor,
  r.ammo,
  r.attackMode,
  r.attackRoute,
  (List<String>.of(r.rolls)..sort()),
  r.instanceId,
]);

bool _usable(WeaponEstimate r) =>
    r.group == 'simulated' &&
    r.robust &&
    r.fastest != null &&
    r.fastest!.isFinite &&
    r.fastest! > 0 &&
    r.slowest != null &&
    r.slowest!.isFinite &&
    r.slowest! >= r.fastest!;

WeaponChoice _choice(WeaponEstimate r) => WeaponChoice(
  instanceId: r.instanceId ?? '',
  weapon: r.weapon,
  level: r.level,
  tier: r.tier,
  flavor: r.flavor,
  ammo: r.ammo,
  attackMode: r.attackMode,
  attackRoute: r.attackRoute,
  rolls: r.rolls,
);

class DefenseLoadoutChoice {
  DefenseLoadoutChoice(this.estimate, this.targets, this.media, this.ranged);
  final WeaponEstimate estimate;
  final Set<String> targets, media;
  final Set<String> contexts = {};
  bool? ranged;
}

class DefenseCoverageResult {
  const DefenseCoverageResult(this.choices, this.covered, this.unmodeled);
  final List<DefenseLoadoutChoice> choices;
  final int covered;
  final Set<String> unmodeled;
}

/// Agrupa salidas existentes por configuración. La métrica cuenta enemigos
/// con una simulación válida, sin estimar daño de área ni tiempo del evento.
DefenseCoverageResult selectDefenseLoadout(
  DefensePopulation population,
  List<DefenseTargetResults> results,
) {
  if (!population.consistent || population.known == 0) {
    return const DefenseCoverageResult([], 0, {});
  }
  final candidates = <String, DefenseLoadoutChoice>{};
  final ranks = <String, int>{};
  final modeled = <String>{};
  for (final target in results) {
    if (!population.counts.containsKey(target.id)) continue;
    for (var rank = 0; rank < target.estimates.length; rank++) {
      final r = target.estimates[rank];
      if (!_usable(r)) continue;
      final key = defenseConfigurationKey(r);
      final candidate = candidates.putIfAbsent(
        key,
        () =>
            DefenseLoadoutChoice(r, <String>{}, <String>{}, target.ranged[key]),
      );
      if (candidate.ranged != target.ranged[key]) candidate.ranged = null;
      if (candidate.targets.add(target.id)) {
        candidate.media.add(target.medium);
        candidate.contexts.add(
          target.medium == 'underwater'
              ? 'underwater'
              : target.flightCapable == true
              ? 'flight_capable'
              : target.medium,
        );
        ranks.update(key, (n) => n + rank, ifAbsent: () => rank);
        modeled.add(target.id);
      }
    }
  }
  final chosen = <DefenseLoadoutChoice>[];
  final covered = <String>{};
  final weapons = <String>{};
  int weight(Iterable<String> ids) =>
      ids.fold(0, (n, id) => n + (population.counts[id] ?? 0));
  while (chosen.length < 3) {
    String? bestKey;
    var bestGain = 0;
    var bestDiversity = 0;
    var bestRank = 0;
    final contexts = {for (final c in chosen) ...c.contexts};
    final ranges = {
      for (final c in chosen)
        if (c.ranged != null) c.ranged,
    };
    for (final entry in candidates.entries) {
      final c = entry.value;
      if (weapons.contains(c.estimate.weapon)) continue;
      final gain = weight(c.targets.difference(covered));
      // Conserva una alternativa de alcance distinto si la ruta está
      // respaldada, aunque cubra los mismos objetivos.
      final alternateReach =
          chosen.isNotEmpty &&
          c.ranged != null &&
          ranges.isNotEmpty &&
          !ranges.contains(c.ranged);
      if (gain == 0 && !alternateReach) continue;
      final diversity =
          c.contexts.difference(contexts).length +
          (c.ranged != null && !ranges.contains(c.ranged) ? 1 : 0);
      final rank = ranks[entry.key]!;
      if (bestKey == null ||
          gain > bestGain ||
          (gain == bestGain &&
              (diversity > bestDiversity ||
                  (diversity == bestDiversity &&
                      (rank < bestRank ||
                          (rank == bestRank &&
                              entry.key.compareTo(bestKey) < 0)))))) {
        bestKey = entry.key;
        bestGain = gain;
        bestDiversity = diversity;
        bestRank = rank;
      }
    }
    if (bestKey == null) break;
    final selected = candidates[bestKey]!;
    chosen.add(selected);
    weapons.add(selected.estimate.weapon);
    covered.addAll(selected.targets);
  }
  return DefenseCoverageResult(
    chosen,
    weight(covered),
    population.counts.keys.toSet().difference(modeled),
  );
}

/// Carga modelos exactos del catálogo. No sustituye variantes ni elige medios
/// ambiguos. Reutiliza un conjunto acotado de configuraciones ya evaluadas.
Future<DefenseCoverageResult> loadDefenseCoverage({
  required String game,
  required DefensePopulation population,
  required WeaponRecommendationMode mode,
  required List<WeaponChoice> profiles,
  bool Function()? active,
}) async {
  if (!population.consistent || population.known == 0) {
    return const DefenseCoverageResult([], 0, {});
  }
  final options = await WeaponRecommendationRepository.options(game);
  final results = <DefenseTargetResults>[];
  final pool = <String, WeaponChoice>{};
  final targets = population.counts.keys.toList()
    ..sort((a, b) => population.counts[b]!.compareTo(population.counts[a]!));
  for (final id in targets) {
    if (active != null && !active()) break;
    final model = await WeaponSimulationRepository.encounter(game, id);
    if (active != null && !active()) break;
    final medium = model['medium'];
    if (medium is! String ||
        medium == 'unknown' ||
        model['contextRequired'] == true ||
        model['plans'] is! List) {
      continue;
    }
    Future<List<WeaponEstimate>> simulate(
      WeaponRecommendationMode selected,
      List<WeaponChoice> choices,
    ) => runWeaponSimulation((
      encounter: model,
      options: options,
      mode: selected,
      medium: medium,
      ng: 0,
      profiles: choices,
      perfect: false,
    ));
    var estimates = await simulate(
      mode != WeaponRecommendationMode.equipment && pool.isNotEmpty
          ? WeaponRecommendationMode.equipment
          : mode,
      mode == WeaponRecommendationMode.equipment
          ? profiles
          : pool.values.toList(),
    );
    if (mode != WeaponRecommendationMode.equipment &&
        pool.isNotEmpty &&
        !estimates.any(_usable)) {
      // Una nueva búsqueda solo cuando las configuraciones actuales no sirven.
      estimates = await simulate(mode, const []);
    }
    if (active != null && !active()) break;
    final range = <String, Set<bool>>{};
    for (final plan in (model['plans'] as List).whereType<Map>()) {
      if (plan['ranged'] is! bool) continue;
      final key = jsonEncode([
        plan['weapon'],
        plan['ammo'],
        plan['mode'],
        plan['route'],
        plan['flavor'],
      ]);
      range.putIfAbsent(key, () => <bool>{}).add(plan['ranged'] as bool);
    }
    final ranges = <String, bool>{};
    for (final r in estimates) {
      final threshold = game == 'g1' ? 5 : 3;
      final flavor = r.level <= threshold ? 'base' : r.flavor;
      final key = jsonEncode([
        r.weapon,
        r.ammo,
        r.attackMode,
        r.attackRoute,
        flavor,
      ]);
      final values = range[key];
      if (values != null && values.length == 1) {
        ranges[defenseConfigurationKey(r)] = values.single;
      }
    }
    if (mode != WeaponRecommendationMode.equipment) {
      // Conserva las primeras configuraciones válidas del motor y una ruta
      // alternativa de alcance cuando esté respaldada. No busca un óptimo.
      final valid = estimates.where(_usable).toList();
      final additions = <WeaponEstimate>[
        ...valid.take(12),
        ...[false, true].expand(
          (ranged) => valid
              .where((r) => ranges[defenseConfigurationKey(r)] == ranged)
              .take(1),
        ),
      ];
      final localKeys = <String>{...pool.keys};
      for (final r in additions) {
        final key = defenseConfigurationKey(r);
        localKeys.add(key);
        if (pool.length < 24) pool.putIfAbsent(key, () => _choice(r));
      }
      estimates = estimates
          .where((r) => localKeys.contains(defenseConfigurationKey(r)))
          .toList();
    }
    results.add(
      DefenseTargetResults(
        id,
        medium,
        estimates,
        ranges,
        flightCapable: model['fly'] as bool?,
      ),
    );
  }
  return selectDefenseLoadout(population, results);
}
