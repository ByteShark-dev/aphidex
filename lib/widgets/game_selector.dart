import 'package:flutter/material.dart';

import '../i18n/app_localizations.dart';
import '../models/game_pick.dart';
import 'game_brand_mark.dart';

Color gameSelectionColor(GamePick pick) => switch (pick) {
  GamePick.g1 => const Color(0xFF3E5A37),
  GamePick.g2 => const Color(0xFF6A3638),
  GamePick.all => const Color(0xFF3E5558),
};

String gameSelectionLabel(AppLocalizations l10n, GamePick pick) =>
    switch (pick) {
      GamePick.g1 => l10n.groundedOne,
      GamePick.g2 => l10n.groundedTwo,
      GamePick.all => l10n.bothGames,
    };

/// Shared edition control. The caller owns the scope and its persistence.
class GameSelector extends StatelessWidget {
  const GameSelector({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final GamePick selected;
  final ValueChanged<GamePick> onSelected;

  Future<void> _open(BuildContext context) async {
    final pick = await showModalBottomSheet<GamePick>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => GameSelectionSheet(selected: selected),
    );
    if (pick != null) onSelected(pick);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final foreground =
        IconTheme.of(context).color ?? Theme.of(context).colorScheme.onSurface;
    return Semantics(
      button: true,
      onTap: () => _open(context),
      label: '${l10n.chooseGameTooltip}, ${gameSelectionLabel(l10n, selected)}',
      child: ExcludeSemantics(
        child: Tooltip(
          message: l10n.chooseGameTooltip,
          child: InkWell(
            onTap: () => _open(context),
            borderRadius: BorderRadius.circular(12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: GameBrandMark(
                        gamePick: selected,
                        height: 30,
                        useBlackAsset: foreground.computeLuminance() < .5,
                      ),
                    ),
                    Icon(Icons.arrow_drop_down, color: foreground),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class GameSelectionSheet extends StatelessWidget {
  const GameSelectionSheet({super.key, required this.selected});

  final GamePick selected;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.selectEditionTitle,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          for (final pick in [GamePick.g1, GamePick.g2, GamePick.all])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Semantics(
                selected: selected == pick,
                child: Material(
                  color: gameSelectionColor(pick),
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => Navigator.pop(context, pick),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          ExcludeSemantics(
                            child: GameBrandMark(gamePick: pick, height: 24),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              gameSelectionLabel(l10n, pick),
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (selected == pick)
                            const Icon(Icons.check_circle, color: Colors.white),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 2),
          Divider(color: colors.outlineVariant, height: 1),
        ],
      ),
    );
  }
}
