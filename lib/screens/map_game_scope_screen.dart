import 'package:flutter/material.dart';

import '../controllers/game_selection_controller.dart';
import '../i18n/app_localizations.dart';
import '../models/game_pick.dart';
import '../widgets/game_brand_mark.dart';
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

  Widget _worldLabel(BuildContext context, GamePick game, String label) =>
      Semantics(
        label: label,
        child: ExcludeSemantics(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GameBrandMark(
                gamePick: game,
                height: 20,
                useBlackAsset: Theme.of(context).brightness == Brightness.light,
              ),
              const SizedBox(width: 6),
              Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
            ],
          ),
        ),
      );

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
              SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                  child: SegmentedButton<GamePick>(
                    segments: [
                      ButtonSegment(
                        value: GamePick.g1,
                        label: _worldLabel(
                          context,
                          GamePick.g1,
                          l10n.groundedOne,
                        ),
                      ),
                      ButtonSegment(
                        value: GamePick.g2,
                        label: _worldLabel(
                          context,
                          GamePick.g2,
                          l10n.groundedTwo,
                        ),
                      ),
                    ],
                    selected: {world},
                    onSelectionChanged: (selection) =>
                        setState(() => _world = selection.first),
                  ),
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
