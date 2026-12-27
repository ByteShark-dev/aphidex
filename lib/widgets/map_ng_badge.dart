import 'package:flutter/material.dart';

import '../i18n/ui_text.dart';
import '../models/location.dart';

enum MapNgState { none, exclusive, conditional, mixed }

const mapNgExclusiveColor = Color(0xffca5aff);

MapNgState mapNgState(Iterable<LocationRecord> markers) {
  final rows = markers.toList(growable: false);
  if (!rows.any((m) => m.hasNgCondition)) return MapNgState.none;
  if (rows.any((m) => !m.hasNgCondition || m.ngPlusMixed)) {
    return MapNgState.mixed;
  }
  return rows.every((m) => m.ngPlusExclusive)
      ? MapNgState.exclusive
      : MapNgState.conditional;
}

class MapNgBadge extends StatelessWidget {
  const MapNgBadge({super.key, required this.state, this.minimum});
  final MapNgState state;
  final int? minimum;

  @override
  Widget build(BuildContext context) {
    if (state == MapNgState.none) return const SizedBox.shrink();
    final language = Localizations.localeOf(context).languageCode;
    final label = switch (state) {
      MapNgState.exclusive => uiText(
        language,
        'NG+ only',
        'Solo NG+',
        'Только NG+',
        'Somente NG+',
      ),
      MapNgState.conditional => uiText(
        language,
        'NG+ condition',
        'Condición NG+',
        'Условие NG+',
        'Condição NG+',
      ),
      MapNgState.mixed => uiText(
        language,
        'Includes NG+ sources',
        'Incluye fuentes NG+',
        'Есть источники NG+',
        'Inclui fontes NG+',
      ),
      MapNgState.none => '',
    };
    return Semantics(
      label: label,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: state == MapNgState.exclusive
                ? const Color(0xffca5aff)
                : const Color(0xff45265a),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xffca5aff)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (state == MapNgState.mixed)
                  const Icon(Icons.circle, size: 8, color: Colors.cyanAccent),
                Image.asset(
                  'assets/g1/ngplus_tinted_toast.png',
                  width: 14,
                  height: 14,
                ),
                Text(
                  minimum == null ? 'NG+' : 'NG+$minimum',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: state == MapNgState.exclusive
                        ? Colors.black
                        : Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
