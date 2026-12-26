import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/enemy.dart';
import 'weapon_simulation_recommendations.dart';

/// Enlaces editoriales explícitos con identidades del perfil nativo.
/// No se infieren correspondencias por semejanza de texto ni por posición.
class G1AttackPresentation {
  const G1AttackPresentation(this.names, this.hitTimes);
  final Map<String, dynamic> names;
  final List<double> hitTimes;

  static Future<Map<String, dynamic>>? _links;
  static final _cache = <String, Future<List<G1AttackPresentation>>>{};

  static Future<List<G1AttackPresentation>> load(String enemyId) =>
      _cache.putIfAbsent(enemyId, () async {
        _links ??= () async {
          return jsonDecode(
                await rootBundle.loadString(
                  'assets/data/g1_attack_presentation_links_v1.json',
                ),
              )
              as Map<String, dynamic>;
        }();
        final links = (await _links!)[enemyId] as Map?;
        if (links == null) return const [];
        final model = await WeaponSimulationRepository.encounter('g1', enemyId);
        final attacks = (model['attacks'] as List? ?? const []).cast<Map>();
        return [
          for (final attack in attacks)
            if (links[attack['id']] is Map &&
                (attack['hit'] as List? ?? const []).length > 1)
              G1AttackPresentation(
                (links[attack['id']] as Map).cast<String, dynamic>(),
                (attack['hit'] as List)
                    .cast<num>()
                    .map((v) => v.toDouble())
                    .toList(),
              ),
        ];
      });

  static G1AttackPresentation? match(
    List<G1AttackPresentation> profiles,
    LocalizedText name,
    String language,
  ) {
    final matches = profiles
        .where(
          (p) =>
              p.names[language == 'pt' ? 'pt-BR' : language] ==
              name.resolve(language),
        )
        .toList();
    return matches.length == 1 ? matches.single : null;
  }
}
