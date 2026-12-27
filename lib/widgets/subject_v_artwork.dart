import 'package:flutter/material.dart';

import '../i18n/ui_text.dart';

/// The verified unique equipment associated with the Subject V workbench.
const subjectVEquipmentIds = <String>{
  'SwordAntRedUnique',
  'BowSpiderOrbUnique',
  'StaffSpicyTier2Unique',
  'SpearLarvaUnique',
  'StaffSourTier3Unique',
  'EarwigSicklesUnique',
  'BowCricketUnique',
  'WarhammerSpicyUnique',
  'FistsWoollyUnique',
  'SwordToenailUnique',
  'StaffMintTier3Unique',
  'TickClubUnique',
  'ShieldLadybugUnique',
  'UnqiueTazTArm',
};

class SubjectVArtwork extends StatelessWidget {
  const SubjectVArtwork({
    super.key,
    required this.game,
    required this.id,
    required this.child,
  });
  final String game, id;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (game != 'g2' || !subjectVEquipmentIds.contains(id)) return child;
    final language = Localizations.localeOf(context).languageCode;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          right: -2,
          bottom: -2,
          child: Semantics(
            label: uiText(
              language,
              'Subject V association',
              'Asociado a Sujeto V',
              'Связано с Объектом V',
              'Associado ao Sujeito V',
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xff182321),
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: const Color(0xffa9c6a7)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Image.asset(
                  'assets/g2/subjectv/T_UI_RecipeListIcon_SubjectV.png',
                  width: 18,
                  height: 18,
                  cacheWidth: 36,
                  cacheHeight: 36,
                  excludeFromSemantics: true,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Cropped to the source alpha bounds, with the original aspect ratio.
class SubjectVWave extends StatelessWidget {
  const SubjectVWave({super.key});
  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/g2/subjectv/T_UI_Wave_SubjectV.png',
    width: 30,
    height: 22,
    fit: BoxFit.contain,
    cacheWidth: 60,
    cacheHeight: 34,
    excludeFromSemantics: true,
  );
}
