import 'package:flutter/material.dart';

import '../data/local_storage.dart';
import '../data/whats_new.dart';
import '../widgets/whats_new_screen.dart';
import 'tutorial_controller.dart';
import 'support_prompt_controller.dart';

class WhatsNewController {
  static const _opened = 'installation_opened_v1';
  static const _seen = 'whats_new_seen';
  static bool _showing = false;

  /// Run immediately after opening Hive, before startup creates preferences.
  static Future<void> initialize() async {
    if (LocalStorage.hasKey(_opened)) return;
    const legacyKeys = {
      'tutorial_completed',
      'favorites',
      'gold_cards',
      'language_pref',
      'theme_pref',
      'ui_game_pick',
      'selectedGroundedCharacterId',
      'selectedGrounded2CharacterId',
      'weapon_profiles_v2_g1',
      'weapon_profiles_v2_g2',
      'owned_armor_copies_v1_g1',
      'owned_armor_copies_v1_g2',
    };
    final existing = legacyKeys.any(LocalStorage.hasKey);
    if (!existing) {
      await LocalStorage.setString(_seen, currentWhatsNew.displayVersion);
    }
    await LocalStorage.setBool(_opened, true);
  }

  static Future<void> maybeShow(BuildContext context) async {
    if (_showing ||
        PromptSession.supportVisible ||
        !context.mounted ||
        !LocalStorage.getBool(TutorialController.completionKey) ||
        TutorialController.instance.isActive ||
        TutorialController.instance.isBusy ||
        (LocalStorage.getString(_seen) != null &&
            WhatsNewCatalog.compareDisplays(
                  LocalStorage.getString(_seen)!,
                  currentWhatsNew.displayVersion,
                ) >=
                0)) {
      return;
    }
    final editions = WhatsNewCatalog.forUpdate(
      currentWhatsNew,
      LocalStorage.getString(_seen),
      WhatsNewCatalog.editions,
    );
    if (editions.isEmpty) return;
    _showing = true;
    PromptSession.markBlockingPrompt();
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => WhatsNewDialog(editions: editions),
      );
      await LocalStorage.setString(_seen, currentWhatsNew.displayVersion);
    } finally {
      _showing = false;
    }
  }

  static Future<void> openHistory(BuildContext context) {
    PromptSession.markBlockingPrompt();
    return showDialog<void>(
      context: context,
      builder: (_) => const WhatsNewDialog(editions: WhatsNewCatalog.editions),
    );
  }
}
