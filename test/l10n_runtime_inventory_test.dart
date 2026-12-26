import 'dart:convert';
import 'dart:io';

import 'package:aphidex/i18n/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('dynamic English l10n inventory matches executable Dart', () {
    final ui = AppLocalizations(const Locale('en'));
    final messages = <String, String>{
      'groupOrc': ui.groupOrc,
      'groupAngry': ui.groupAngry,
      'groupHarmless': ui.groupHarmless,
      'groupOgrr': ui.groupOgrr,
      'groupBuggies': ui.groupBuggies,
      'adsSettingsTitle': ui.adsSettingsTitle,
      'adsRemovedSubtitle': ui.adsRemovedSubtitle,
      'adsStorePendingSubtitle': ui.adsStorePendingSubtitle,
      'removeAdsAction': ui.removeAdsAction,
      'restorePurchasesAction': ui.restorePurchasesAction,
      'adsAlreadyRemovedMessage': ui.adsAlreadyRemovedMessage,
      'adsStoreUnavailableMessage': ui.adsStoreUnavailableMessage,
      'adsProductUnavailableMessage': ui.adsProductUnavailableMessage,
      'adsPurchaseFailedMessage': ui.adsPurchaseFailedMessage,
      'adsRestoreStartedMessage': ui.adsRestoreStartedMessage,
      'interstitialPitchTitle': ui.interstitialPitchTitle,
      'interstitialPitchKeepAdsAction': ui.interstitialPitchKeepAdsAction,
      'adLabel': ui.adLabel,
      'scannerTitle': ui.scannerTitle,
      'scannerTakePhotoAction': ui.scannerTakePhotoAction,
      'scannerPickImageAction': ui.scannerPickImageAction,
      'scannerNeedsInternet': ui.scannerNeedsInternet,
      'scannerPermissionDeniedMessage': ui.scannerPermissionDeniedMessage,
      'scannerAnalyzing': ui.scannerAnalyzing,
      'scannerPossibleCreaturesTitle': ui.scannerPossibleCreaturesTitle,
      'scannerDetectedLabelsTitle': ui.scannerDetectedLabelsTitle,
      'scannerDetectedWebTitle': ui.scannerDetectedWebTitle,
      'scannerNoDetectedLabels': ui.scannerNoDetectedLabels,
      'openAction': ui.openAction,
      'scannerNoMatchMessage': ui.scannerNoMatchMessage,
      'scannerSetupRequiredMessage': ui.scannerSetupRequiredMessage,
      'scannerTimeoutMessage': ui.scannerTimeoutMessage,
      'scannerImageTooLargeMessage': ui.scannerImageTooLargeMessage,
      'scannerNetworkErrorMessage': ui.scannerNetworkErrorMessage,
      'scannerServerBusyMessage': ui.scannerServerBusyMessage,
      'scannerAnalysisTemporaryMessage': ui.scannerAnalysisTemporaryMessage,
      'scannerRemoteTitle': ui.scannerRemoteTitle,
      'scannerRemoteAnalyzeAction': ui.scannerRemoteAnalyzeAction,
      'scannerRemotePrivacyNotice': ui.scannerRemotePrivacyNotice,
      'scannerRemoteBetaNotice': ui.scannerRemoteBetaNotice,
      'scannerApproximateResult': ui.scannerApproximateResult,
      'scannerMultipleCreaturesMessage': ui.scannerMultipleCreaturesMessage,
      'scannerAvailableInBothGames': ui.scannerAvailableInBothGames,
      'scannerNoTokensMessage': ui.scannerNoTokensMessage,
      'scannerDailyLimitReachedMessage': ui.scannerDailyLimitReachedMessage,
      'scannerManualSearchAction': ui.scannerManualSearchAction,
      'scannerTryAnotherImageAction': ui.scannerTryAnotherImageAction,
      'scannerRetryAction': ui.scannerRetryAction,
      'scannerGenericErrorMessage': ui.scannerGenericErrorMessage,
      'scannerChooseGameTitle': ui.scannerChooseGameTitle,
      'scannerComingSoonTitle': ui.scannerComingSoonTitle,
      'scannerComingSoonMessage': ui.scannerComingSoonMessage,
      'bossPhasesTitle': ui.bossPhasesTitle,
      'phaseTriggerLabel': ui.phaseTriggerLabel,
      'phaseSummaryLabel': ui.phaseSummaryLabel,
      'phaseAggressionLabel': ui.phaseAggressionLabel,
      'phaseStartsAtLabel': ui.phaseStartsAtLabel,
      'newPatternsTitle': ui.newPatternsTitle,
      'descriptionTitle': ui.descriptionTitle,
      'environmentRespawnTitle': ui.environmentRespawnTitle,
      'environmentsTitle': ui.environmentsTitle,
      'respawnTitle': ui.respawnTitle,
      'statsTitle': ui.statsTitle,
      'stunThresholdLabel': ui.stunThresholdLabel,
      'stunCooldownLabel': ui.stunCooldownLabel,
      'secondsShortLabel': ui.secondsShortLabel,
      'attackDamageLabel': ui.attackDamageLabel,
      'lootTitle': ui.lootTitle,
      'rewardsUnlocksTitle': ui.rewardsUnlocksTitle,
      'advancedLootTitle': ui.advancedLootTitle,
      'inflictsTraitsTitle': ui.inflictsTraitsTitle,
      'abilitiesTitle': ui.abilitiesTitle,
      'blockableLabel': ui.blockableLabel,
      'breaksGuardLabel': ui.breaksGuardLabel,
      'staggersLabel': ui.staggersLabel,
      'behaviorTitle': ui.behaviorTitle,
      'interactionWithPlayerTitle': ui.interactionWithPlayerTitle,
      'interactionWithCreaturesTitle': ui.interactionWithCreaturesTitle,
      'strategyTitle': ui.strategyTitle,
      'adsEnabledSubtitle': ui.adsEnabledSubtitle('{price}'),
      'removeAdsPriceAction': ui.removeAdsPriceAction('{price}'),
      'interstitialPitchMessage/noPrice': ui.interstitialPitchMessage(null),
      'interstitialPitchMessage/withPrice': ui.interstitialPitchMessage(
        '{price}',
      ),
      'scannerRequestIdMessage': ui.scannerRequestIdMessage('{requestId}'),
      'scannerChooseGameMessage': ui.scannerChooseGameMessage('{name}'),
      'scannerTokensRemaining': ui
          .scannerTokensRemaining(100001, 100002, 100003)
          .replaceAll('100001', '{tokens}')
          .replaceAll('100002', '{dailyLimit}')
          .replaceAll('100003', '{usedToday}'),
      'activeFiltersCountLabel': ui
          .activeFiltersCountLabel(100001)
          .replaceAll('100001', '{count}'),
      'playerProfileShareMessage/withName': ui.playerProfileShareMessage(
        game: '{game}',
        creatureCards: '{creatureCards}',
        goldCards: '{goldCards}',
        kills: '{kills}',
        website: '{website}',
        displayName: '{displayName}',
      ),
      'playerProfileShareMessage/withoutName': ui.playerProfileShareMessage(
        game: '{game}',
        creatureCards: '{creatureCards}',
        goldCards: '{goldCards}',
        kills: '{kills}',
        website: '{website}',
      ),
      'weakPointDamageMultiplier': ui
          .weakPointDamageMultiplier(12345)
          .replaceAll('12345', '{multiplier}'),
      'weakPointStunMultiplier': ui
          .weakPointStunMultiplier(12345)
          .replaceAll('12345', '{multiplier}'),
      'weakPointWeaponsLabel': ui.weakPointWeaponsLabel(['{families}']),
      for (final value in ['axe', 'sword', 'dagger', 'bow', 'spear', 'thrown_spear'])
        'weaponFamilyLabel/$value': ui.weaponFamilyLabel(value),
      for (final value in [true, false, null])
        'boolLabel/$value': ui.boolLabel(value),
      for (final value in [
        'baja',
        'media',
        'intermedia',
        'alta',
        'muy_alta',
        'imposible',
        'imposible_superior',
        'extrema',
        'proximamente',
      ])
        'dangerLevelLabel/$value': ui.dangerLevelLabel(value),
    };
    for (final key in [
      'scannerTokensRemaining',
      'activeFiltersCountLabel',
      'weakPointDamageMultiplier',
      'weakPointStunMultiplier',
    ]) {
      expect(messages[key], contains('{'), reason: key);
    }
    final json = const JsonEncoder.withIndent('  ').convert(messages);
    final target = Platform.environment['APHIDEX_DYNAMIC_INVENTORY_OUT'];
    if (target == null) {
      expect(
        jsonDecode(File('tool/l10n/dynamic_en.json').readAsStringSync()),
        messages,
      );
    } else {
      File(target).writeAsStringSync('$json\n');
    }
  });
}
