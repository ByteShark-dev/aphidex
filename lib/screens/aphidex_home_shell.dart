import 'package:flutter/material.dart';

import '../controllers/tutorial_controller.dart';
import '../data/local_storage.dart';
import '../i18n/pt_br_overlay.dart';
import '../startup/startup_bootstrap.dart';
import 'enemy_list_screen.dart';
import 'equipment_game_scope_screen.dart';
import 'map_game_scope_screen.dart';

class AphidexHomeShell extends StatefulWidget {
  const AphidexHomeShell({super.key, this.startupData, this.pagesOverride})
    : assert(pagesOverride == null || pagesOverride.length == 3);

  final StartupBootstrapData? startupData;
  final List<Widget>? pagesOverride;

  @override
  State<AphidexHomeShell> createState() => _AphidexHomeShellState();
}

class _AphidexHomeShellState extends State<AphidexHomeShell> {
  static const _sectionKey = 'ui_primary_section_v1';
  late int _index;
  final Set<int> _visited = {};

  @override
  void initState() {
    super.initState();
    _index = LocalStorage.getInt(_sectionKey).clamp(0, 2);
    _visited.add(_index);
  }

  void _select(int value) {
    setState(() {
      _index = value;
      _visited.add(value);
    });
    LocalStorage.setInt(_sectionKey, value);
  }

  @override
  Widget build(BuildContext context) {
    final labels = _labels(Localizations.localeOf(context).languageCode);
    final destinations = <NavigationDestination>[
      NavigationDestination(
        icon: const Icon(Icons.pest_control),
        label: labels[0],
      ),
      NavigationDestination(
        icon: KeyedSubtree(
          key: TutorialController.instance.keyFor(
            tutorialAnchorPrimaryEquipment,
          ),
          child: const Icon(Icons.shield),
        ),
        label: labels[1],
      ),
      NavigationDestination(
        icon: KeyedSubtree(
          key: TutorialController.instance.keyFor(tutorialAnchorPrimaryMap),
          child: const Icon(Icons.map),
        ),
        label: labels[2],
      ),
    ];
    final pages =
        widget.pagesOverride ??
        <Widget>[
          EnemyListScreen(
            preloadedEntries: widget.startupData?.initialEntries,
            preloadedLanguageCode: widget.startupData?.languageCode,
            preloadedGamePick: widget.startupData?.gamePick,
            restorePhoneDetailOnStartup: false,
            onInitialListInteractive: StartupBootstrap.startDeferredServices,
          ),
          const EquipmentGameScopeScreen(),
          MapGameScopeScreen(active: _index == 2),
        ];
    // Keep visited pages alive while deferring the first map/catalog load.
    final body = IndexedStack(
      index: _index,
      children: [
        for (var i = 0; i < pages.length; i++)
          if (_visited.contains(i)) pages[i] else const SizedBox.shrink(),
      ],
    );

    if (MediaQuery.sizeOf(context).width >= 840) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: _index,
              onDestinationSelected: _select,
              labelType: NavigationRailLabelType.all,
              destinations: [
                for (final item in destinations)
                  NavigationRailDestination(
                    icon: item.icon,
                    selectedIcon: item.selectedIcon,
                    label: Text(item.label),
                  ),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: body),
          ],
        ),
      );
    }
    return Scaffold(
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: _select,
        destinations: destinations,
      ),
    );
  }

  String _t(String language, String en, String es, String ru) =>
      PtBrOverlay.surfacePresentation(
        'lib/screens/aphidex_home_shell.dart',
        language,
        en,
        switch (language) {
          'es' => es,
          'ru' => ru,
          _ => en,
        },
      );

  List<String> _labels(String language) => [
    _t(language, 'Creatures', 'Criaturas', 'Существа'),
    _t(language, 'Equipment', 'Equipo', 'Снаряжение'),
    _t(language, 'Map', 'Mapa', 'Карта'),
  ];
}
