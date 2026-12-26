import 'package:flutter/material.dart';

import '../controllers/game_selection_controller.dart';
import '../i18n/app_localizations.dart';
import '../models/game_pick.dart';
import 'g1_equipment_map_screen.dart';
import 'map_screen.dart';

/// The map has one active world even when the global scope includes both games.
class MapGameScopeScreen extends StatefulWidget {
  const MapGameScopeScreen({super.key, this.active = true});
  final bool active;

  @override
  State<MapGameScopeScreen> createState() => _MapGameScopeScreenState();
}

class _MapGameScopeScreenState extends State<MapGameScopeScreen> {
  GamePick _world = GameSelectionController.instance.lastConcreteGame;

  @override
  Widget build(BuildContext context) {
    final controller = GameSelectionController.instance;
    final l10n = context.l10n;
    return ValueListenableBuilder<GamePick>(
      valueListenable: controller.gamePick,
      builder: (context, scope, _) {
        if (scope != GamePick.all) _world = scope;
        final world = scope == GamePick.all ? _world : scope;
        return Column(
          children: [
            if (scope == GamePick.all)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: SegmentedButton<GamePick>(
                  segments: [
                    ButtonSegment(
                      value: GamePick.g1,
                      label: Text(l10n.groundedOne),
                    ),
                    ButtonSegment(
                      value: GamePick.g2,
                      label: Text(l10n.groundedTwo),
                    ),
                  ],
                  selected: {world},
                  onSelectionChanged: (selection) =>
                      setState(() => _world = selection.first),
                ),
              ),
            Expanded(
              child: scope == GamePick.all
                  ? IndexedStack(
                      index: world == GamePick.g1 ? 0 : 1,
                      children: [
                        const G1MapScreen(embedded: true),
                        MapScreen(
                          embedded: true,
                          active: widget.active && world == GamePick.g2,
                        ),
                      ],
                    )
                  : world == GamePick.g1
                  ? const G1MapScreen(embedded: true)
                  : MapScreen(embedded: true, active: widget.active),
            ),
          ],
        );
      },
    );
  }
}
