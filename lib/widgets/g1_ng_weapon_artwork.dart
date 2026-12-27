import 'package:flutter/material.dart';

import '../i18n/ui_text.dart';

/// Exact recipe unlock rows in the G1 native technology shop.
const g1NgWeaponRecipeLevels = <String, int>{
  'KatanaSour': 1,
  'WarhammerSpicy': 1,
  'GreatswordMint': 1,
  'BattleAxeSpicy': 2,
  'SourMallet': 2,
  'GreatswordSour': 2,
  'BattleAxeMint': 3,
  'SpicyMallet': 3,
  'KatanaMint': 3,
  'WarhammerSour': 3,
};

class G1NgWeaponArtwork extends StatelessWidget {
  const G1NgWeaponArtwork({
    super.key,
    required this.id,
    required this.child,
    this.background = false,
  });
  final String id;
  final Widget child;
  final bool background;

  @override
  Widget build(BuildContext context) {
    final level = g1NgWeaponRecipeLevels[id];
    if (level == null) return child;
    final language = Localizations.localeOf(context).languageCode;
    final label = uiText(
      language,
      'Recipe unlock',
      'Desbloqueo de receta',
      'Открытие рецепта',
      'Desbloqueio da receita',
    );
    return Tooltip(
      message: '$label · NG+$level',
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (background)
            Positioned.fill(
              child: Opacity(
                opacity: .12,
                child: Image.asset(
                  'assets/g1/ngplus_tinted_toast.png',
                  fit: BoxFit.contain,
                  cacheWidth: 128,
                  excludeFromSemantics: true,
                ),
              ),
            ),
          child,
          Positioned(
            right: -3,
            bottom: -3,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                color: Color(0xff231828),
                shape: BoxShape.circle,
              ),
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Image.asset(
                  'assets/g1/ngplus_tinted_toast.png',
                  width: 19,
                  height: 19,
                  cacheWidth: 38,
                  cacheHeight: 38,
                  excludeFromSemantics: true,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
