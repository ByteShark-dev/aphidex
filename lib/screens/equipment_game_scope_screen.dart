import 'dart:async';

import 'package:flutter/material.dart';

import '../controllers/game_selection_controller.dart';
import '../i18n/app_localizations.dart';
import '../models/game_pick.dart';
import '../widgets/game_selector.dart';
import 'equipment_library_screen.dart';
import 'g1_equipment_map_screen.dart';

/// Keeps the existing game-specific catalogs and their detail routes intact.
class EquipmentGameScopeScreen extends StatelessWidget {
  const EquipmentGameScopeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = GameSelectionController.instance;
    final l10n = context.l10n;
    return ValueListenableBuilder<GamePick>(
      valueListenable: controller.gamePick,
      builder: (context, game, _) => DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: Text(switch (l10n.languageCode) {
              'es' => 'Equipo',
              'ru' => 'Снаряжение',
              'pt' || 'pt-BR' => 'Equipamento',
              _ => 'Equipment',
            }),
            actions: [
              GameSelector(
                selected: game,
                onSelected: (pick) => unawaited(controller.select(pick)),
              ),
            ],
            bottom: game == GamePick.all
                ? TabBar(
                    tabs: [
                      Tab(text: l10n.groundedOne),
                      Tab(text: l10n.groundedTwo),
                    ],
                  )
                : null,
          ),
          body: switch (game) {
            GamePick.g1 => const G1EquipmentLibraryScreen(
              embedded: true,
              showHeader: false,
            ),
            GamePick.g2 => const EquipmentLibraryScreen(
              embedded: true,
              showHeader: false,
            ),
            GamePick.all => const TabBarView(
              children: [
                G1EquipmentLibraryScreen(embedded: true, showHeader: false),
                EquipmentLibraryScreen(embedded: true, showHeader: false),
              ],
            ),
          },
        ),
      ),
    );
  }
}
