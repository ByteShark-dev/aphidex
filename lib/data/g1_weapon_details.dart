import 'dart:convert';

import 'package:flutter/services.dart';

/// Perfiles de ataque de G1. Los identificadores de tabla quedan fuera de la UI.
class G1WeaponDetails {
  G1WeaponDetails(this.weapons);
  final Map<String, dynamic> weapons;
  static Future<G1WeaponDetails>? _future;
  static G1WeaponDetails? cached;

  static Future<G1WeaponDetails> load() => _future ??= () async {
    final json =
        jsonDecode(
              await rootBundle.loadString(
                'assets/data/g1_weapon_details_v1.json',
              ),
            )
            as Map<String, dynamic>;
    return cached = G1WeaponDetails(json['weapons'] as Map<String, dynamic>);
  }();

  Map? weapon(String id) => weapons[id] as Map?;
}
