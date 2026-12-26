import 'dart:convert';

import 'package:flutter/services.dart';

class GarterSnakeRouteRepository {
  static const targetId = 'g2_garter_snake';
  static Future<List<Offset>>? _cache;

  static Future<List<Offset>> load() => _cache ??= () async {
    final json =
        jsonDecode(
              await rootBundle.loadString(
                'assets/data/g2_garter_snake_route_v1.json',
              ),
            )
            as Map<String, dynamic>;
    if (json['targetId'] != targetId ||
        json['layer'] != 'surface' ||
        json['shouldLoop'] != false) {
      throw const FormatException('Invalid snake route');
    }
    return (json['points'] as List)
        .map((point) {
          final xy = point as List;
          final x = (xy[0] as num).toDouble(), y = (xy[1] as num).toDouble();
          if (!x.isFinite || !y.isFinite || x < 0 || x > 1 || y < 0 || y > 1) {
            throw const FormatException('Invalid route coordinate');
          }
          return Offset(x, y);
        })
        .toList(growable: false);
  }();
}
