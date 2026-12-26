import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/enemy_index_entry.dart';
import 'enemy_repository.dart';

/// Una relación de catálogo o de un perfil nativo estático. Los valores
/// condicionales no representan inmunidad ni resistencia efectiva universal.
class CreatureEffectRelation {
  const CreatureEffectRelation(
    this.creatureId,
    this.scope,
    this.variantId,
    this.kind,
    this.percent,
    this.origin,
    this.conditional,
  );
  final String creatureId, scope, variantId, kind, origin;
  final double? percent;
  final bool conditional;

  factory CreatureEffectRelation.fromRow(List row) => CreatureEffectRelation(
    row[0] as String,
    row[1] as String,
    row[2] as String,
    row[3] as String,
    (row[4] as num?)?.toDouble(),
    row[5] as String,
    row[6] as bool,
  );

  String get game => creatureId.startsWith('g1_') ? 'g1' : 'g2';
}

class CreatureEffectRelations {
  const CreatureEffectRelations(this.effects);
  final Map<String, dynamic> effects;

  List<CreatureEffectRelation> forEffect(String id) =>
      ((effects[id] as List?) ?? const [])
          .cast<List>()
          .map(CreatureEffectRelation.fromRow)
          .toList(growable: false);
}

class CreatureEffectRelationsRepository {
  static Future<CreatureEffectRelations>? _cache;
  static Future<CreatureEffectRelations> load() => _cache ??= () async {
    final data =
        jsonDecode(
              await rootBundle.loadString(
                'assets/data/creature_effect_relations_v1.json',
              ),
            )
            as Map<String, dynamic>;
    if (data['schema'] != 1) {
      throw const FormatException('Invalid effect relations');
    }
    return CreatureEffectRelations(
      (data['effects'] as Map).cast<String, dynamic>(),
    );
  }();

  static Future<
    ({
      List<CreatureEffectRelation> relations,
      Map<String, EnemyIndexEntry> creatures,
    })
  >
  forDisplay(String id, String language) async {
    final relations = (await load()).forEffect(id);
    final games = relations.map((r) => r.game).toSet();
    final entries = await Future.wait([
      for (final game in games) EnemyRepository.loadGame(game, language),
    ]);
    return (
      relations: relations,
      creatures: {
        for (final group in entries)
          for (final entry in group) entry.id: entry,
      },
    );
  }
}
