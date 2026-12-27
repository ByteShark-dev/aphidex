import 'dart:async';

import 'package:flutter/material.dart';
import '../i18n/pt_br_overlay.dart';
import '../i18n/ui_text.dart';

import '../controllers/favorites_controller.dart';
import '../controllers/creature_kill_count_controller.dart';
import '../controllers/gold_controller.dart';
import '../controllers/monetization_controller.dart';
import '../controllers/tutorial_controller.dart';
import '../data/creature_card_state.dart';
import '../data/creature_kill_tracking.dart';
import '../data/enemy_repository.dart';
import '../data/entity_asset_resolver.dart';
import '../data/effect_catalog.dart';
import '../data/local_storage.dart';
import '../data/tier_summary.dart';
import '../data/ui_mapper.dart';
import '../data/weakpoint_resolver.dart';
import '../i18n/app_localizations.dart';
import '../layout/app_breakpoints.dart';
import '../models/enemy.dart';
import '../models/catalog_entry_kind.dart';
import '../models/creature_combat_context.dart';
import '../services/g2_variant_profile.dart';
import '../data/native_loot_repository.dart';
import '../data/native_item_repository.dart';
import '../data/progression_repository.dart';
import '../data/loot_presentation.dart';
import '../data/g1_encounter_repository.dart';
import '../data/content_repositories.dart';
import '../models/defense_event.dart';
import '../data/garter_snake_route_repository.dart';
import '../data/creature_detail_presentation.dart';
import '../widgets/native_item_label.dart';
import '../widgets/g2_taming_guide.dart';
import 'g1_equipment_map_screen.dart';
import '../widgets/progression_sections.dart';
import '../widgets/global_damage_reduction.dart';
import '../widgets/combat_information.dart';
import '../widgets/stun_resistance_panel.dart';
import '../widgets/creature_mobility_section.dart';
import '../widgets/g1_attack_impacts.dart';
import '../widgets/g2_attack_effect_details.dart';
import '../models/enemy_index_entry.dart';
import '../models/game_pick.dart';
import '../models/location.dart';
import '../widgets/fallback_asset_image.dart';
import '../widgets/icon_badge.dart';
import '../widgets/inline_banner_ad_card.dart';
import '../widgets/weapon_recommendations_section_v2.dart';
import '../widgets/overflow_marquee_text.dart';
import '../widgets/state_panels.dart';
import 'defense_detail_screen.dart';
import 'effect_codex_screen.dart';
import 'map_screen.dart';

String? _visibleText(LocalizedText? text, String languageCode) {
  final value = text?.resolve(languageCode).trim();
  return value == null || value.isEmpty ? null : value;
}

bool _hasLocalizedText(LocalizedText? text, String languageCode) =>
    _visibleText(text, languageCode) != null;

List<String> _visibleLocalizedValues(
  Iterable<LocalizedText> values,
  String languageCode,
) => values
    .map((item) => item.resolve(languageCode).trim())
    .where((item) => item.isNotEmpty)
    .toList(growable: false);

bool _hasVisibleLocalizedList(
  Iterable<LocalizedText> values,
  String languageCode,
) => _visibleLocalizedValues(values, languageCode).isNotEmpty;

/// Single navigation guard shared by the detail UI and isolation tests.
bool canOpenCreatureMap(Enemy enemy) {
  if (enemy.game != 'g2') return false;
  if (enemy.id == 'g2_crow') return true;
  if (enemy.id == GarterSnakeRouteRepository.targetId) return true;
  if (enemy.locations.isNotEmpty) return true;
  return enemy.eventAppearances.isNotEmpty;
}

Future<void> _openTutorialAwareEffectDetails(
  BuildContext context,
  String effectId, {
  String? tutorialEffectId,
  required String game,
}) async {
  final tutorial = TutorialController.instance;
  if (tutorial.step == TutorialStep.detailEffect &&
      tutorialEffectId == effectId) {
    await tutorial.next();
    return;
  }

  await showEffectInfoSheet(context, effectId: effectId, initialGame: game);
}

List<String> _mergeStringIds(
  Iterable<String> base,
  Iterable<String> additions,
) {
  final merged = <String>[];
  for (final item in [...base, ...additions]) {
    final normalized = item.trim();
    if (normalized.isEmpty || merged.contains(normalized)) {
      continue;
    }
    merged.add(normalized);
  }
  return merged;
}

List<LocalizedText> _mergeLocalizedTexts(
  Iterable<LocalizedText> base,
  Iterable<LocalizedText> additions,
) {
  final merged = <LocalizedText>[];
  final seen = <String>{};

  void addAll(Iterable<LocalizedText> values) {
    for (final value in values) {
      final key = '${value.es ?? ''}|${value.en ?? ''}|${value.ru ?? ''}';
      if (value.isEmpty || seen.contains(key)) {
        continue;
      }
      seen.add(key);
      merged.add(value);
    }
  }

  addAll(base);
  addAll(additions);
  return merged;
}

class EnemyDetailScreen extends StatefulWidget {
  final Enemy? enemy;
  final List<Enemy>? variants;
  final EnemyIndexEntry? summary;
  final List<EnemyIndexEntry>? variantSummaries;
  final List<EnemyIndexEntry>? relatedSummaries;
  final String? initialGame;
  final String? initialEncounterId;
  final String? initialInfusionId;
  final bool initialCombat;
  final TutorialTargetScope tutorialTargetScope;

  const EnemyDetailScreen({
    super.key,
    this.enemy,
    this.variants,
    this.summary,
    this.variantSummaries,
    this.relatedSummaries,
    this.initialGame,
    this.initialEncounterId,
    this.initialInfusionId,
    this.initialCombat = false,
    this.tutorialTargetScope = TutorialTargetScope.inlineDetail,
  }) : assert(enemy != null || summary != null);

  @override
  State<EnemyDetailScreen> createState() => _EnemyDetailScreenState();
}

enum _DetailSection { summary, combat, loot, location }

class _EnemyDetailScreenState extends State<EnemyDetailScreen> {
  _DetailSection _detailSection = _DetailSection.summary;
  bool _initialCombatContextPending = true;
  final _detailScrollController = ScrollController();
  final _airborneSelections = <String, bool>{};
  TutorialStep? _lastTutorialStep;

  void _syncTutorialSection() {
    final tutorial = TutorialController.instance;
    final step = tutorial.step;
    if (step == _lastTutorialStep) return;
    _lastTutorialStep = step;
    if (!tutorial.isDemoVariant(_currentId)) return;
    final section = switch (step) {
      TutorialStep.detailCombat ||
      TutorialStep.detailRecommendations ||
      TutorialStep.detailEffects ||
      TutorialStep.detailEffect => _DetailSection.combat,
      TutorialStep.detailLoot => _DetailSection.loot,
      TutorialStep.detailLocation => _DetailSection.location,
      TutorialStep.detailSummary ||
      TutorialStep.detailVariant => _DetailSection.summary,
      _ => null,
    };
    if (section == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || tutorial.step != step) return;
      final changedSection = _detailSection != section;
      setState(() => _detailSection = section);
      if (changedSection && _detailScrollController.hasClients) {
        _detailScrollController.jumpTo(0);
      }
    });
  }

  @override
  void dispose() {
    TutorialController.instance.removeListener(_syncTutorialSection);
    _detailScrollController.dispose();
    super.dispose();
  }

  late final List<Enemy>? _legacyVariants;
  late final List<EnemyIndexEntry>? _summaryVariants;
  late int _selectedIndex;
  int _selectedPhaseIndex = 0;
  int _selectedInfusionIndex = 0;
  int _selectedEncounterIndex = 0;
  String? _groupSelectedId;
  Future<Enemy>? _enemyFuture;
  Future<List<EnemyIndexEntry>>? _groupSummariesFuture;
  String? _loadedLanguageCode;

  bool get _usesLazyDetails => _summaryVariants != null;

  int get _variantCount =>
      _usesLazyDetails ? _summaryVariants!.length : _legacyVariants!.length;

  String get _currentId =>
      _groupSelectedId ??
      (_usesLazyDetails
          ? _summaryVariants![_selectedIndex].id
          : _legacyVariants![_selectedIndex].id);

  String get _currentGame => _groupSelectedId != null
      ? 'g2'
      : _usesLazyDetails
      ? _summaryVariants![_selectedIndex].game
      : _legacyVariants![_selectedIndex].game;

  String get _currentSpeciesKey => _usesLazyDetails
      ? _summaryVariants![_selectedIndex].speciesKey
      : _legacyVariants![_selectedIndex].speciesKey;

  String _currentTitle(String languageCode) => _usesLazyDetails
      ? _summaryVariants![_selectedIndex].name
      : _legacyVariants![_selectedIndex].name.resolve(languageCode);

  @override
  void initState() {
    super.initState();
    if (widget.summary != null) {
      _summaryVariants = [
        ...(widget.variantSummaries ?? [widget.summary!]),
      ];
      _legacyVariants = null;
    } else {
      _legacyVariants = [
        ...(widget.variants ?? [widget.enemy!]),
      ];
      _summaryVariants = null;
    }
    _sortVariants();
    _selectedIndex = _resolveInitialIndex();
    TutorialController.instance.addListener(_syncTutorialSection);
    _syncTutorialSection();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_usesLazyDetails) {
      return;
    }

    final languageCode = context.l10n.languageCode;
    if (_loadedLanguageCode == languageCode && _enemyFuture != null) {
      return;
    }
    _loadedLanguageCode = languageCode;
    _enemyFuture = EnemyRepository.loadDetail(
      _currentGame,
      _currentId,
      languageCode,
    );
    _groupSummariesFuture = _loadGroupSummaries(
      languageCode,
      index: _selectedIndex,
    );
  }

  int _compareVariantGames(
    String aGame,
    int? aOrder,
    String bGame,
    int? bOrder,
  ) {
    if (aGame == bGame) {
      return (aOrder ?? 999999).compareTo(bOrder ?? 999999);
    }
    if (aGame == 'g1') {
      return -1;
    }
    if (bGame == 'g1') {
      return 1;
    }
    return aGame.compareTo(bGame);
  }

  Future<Enemy> _loadCurrentDetail() {
    return EnemyRepository.loadDetail(
      _currentGame,
      _currentId,
      _loadedLanguageCode ?? context.l10n.languageCode,
    );
  }

  Future<List<EnemyIndexEntry>>? _loadGroupSummaries(
    String languageCode, {
    required int index,
  }) {
    if (widget.relatedSummaries != null) {
      return Future.value(widget.relatedSummaries);
    }
    if (!_usesLazyDetails) {
      return null;
    }
    final groupId = _summaryVariants![index].groupId;
    if (groupId == null || groupId.isEmpty) {
      return null;
    }
    return EnemyRepository.loadGame('g2', languageCode).then(
      (entries) => entries
          .where((entry) => entry.groupId == groupId && entry.game == 'g2')
          .toList(growable: false),
    );
  }

  int _variantIndexWhereGame(String game) {
    if (_usesLazyDetails) {
      return _summaryVariants!.indexWhere((enemy) => enemy.game == game);
    }
    return _legacyVariants!.indexWhere((enemy) => enemy.game == game);
  }

  void _sortVariants() {
    if (_usesLazyDetails) {
      _summaryVariants!.sort(
        (a, b) => _compareVariantGames(a.game, a.order, b.game, b.order),
      );
      return;
    }
    _legacyVariants!.sort(
      (a, b) => _compareVariantGames(a.game, a.order, b.game, b.order),
    );
  }

  int _resolveInitialIndex() {
    final fallbackSpeciesKey = _usesLazyDetails
        ? _summaryVariants!.first.speciesKey
        : _legacyVariants!.first.speciesKey;
    final fallbackGame = _usesLazyDetails
        ? _summaryVariants!.first.game
        : _legacyVariants!.first.game;
    final preferredGame =
        widget.initialGame ??
        LocalStorage.getString(_variantPreferenceKey(fallbackSpeciesKey)) ??
        fallbackGame;

    for (var i = 0; i < _variantCount; i++) {
      final game = _usesLazyDetails
          ? _summaryVariants![i].game
          : _legacyVariants![i].game;
      if (game == preferredGame) {
        return i;
      }
    }

    return 0;
  }

  bool _hasV2(Enemy enemy) =>
      enemy.health != null ||
      enemy.elementalWeaknesses.isNotEmpty ||
      enemy.damageWeaknesses.isNotEmpty ||
      enemy.resistancesV2.isNotEmpty ||
      enemy.immunities.isNotEmpty ||
      enemy.infusions.isNotEmpty ||
      enemy.resolvedWeakPoints.isNotEmpty ||
      enemy.attacks.isNotEmpty;

  bool _hasWikiContent(Enemy enemy) {
    final languageCode = context.l10n.languageCode;
    return _hasLocalizedText(enemy.description, languageCode) ||
        _hasVisibleLocalizedList(enemy.environments, languageCode) ||
        _hasLocalizedText(enemy.respawnInfo, languageCode) ||
        enemy.combatStats != null ||
        enemy.loot.isNotEmpty ||
        enemy.advancedLootTable.isNotEmpty ||
        enemy.lootTransformations.isNotEmpty ||
        enemy.inflictsEffects.isNotEmpty ||
        _hasVisibleLocalizedList(enemy.inflicts, languageCode) ||
        _hasVisibleLocalizedList(enemy.specialTraits, languageCode) ||
        _hasLocalizedText(enemy.lesserMutationsDescription, languageCode) ||
        _hasVisibleLocalizedList(enemy.lesserMutations, languageCode) ||
        enemy.infusions.isNotEmpty ||
        enemy.abilities.isNotEmpty ||
        _hasLocalizedText(enemy.behavior, languageCode) ||
        _hasLocalizedText(enemy.interactionWithPlayer, languageCode) ||
        _hasLocalizedText(enemy.interactionWithCreatures, languageCode) ||
        _hasLocalizedText(enemy.strategy, languageCode);
  }

  bool _hasCombatMoves(Enemy enemy) =>
      enemy.abilities.isNotEmpty ||
      enemy.attacks.isNotEmpty ||
      enemy.bossPhases.isNotEmpty;

  void _openEffectDetails(
    BuildContext context,
    String effectId, {
    String? tutorialEffectId,
  }) {
    _openTutorialAwareEffectDetails(
      context,
      effectId,
      tutorialEffectId: tutorialEffectId,
      game: _currentGame,
    );
  }

  GamePick _gamePickForEnemy(Enemy enemy) {
    return switch (enemy.game) {
      'g2' => GamePick.g2,
      _ => GamePick.g1,
    };
  }

  void _selectVariant(String game) {
    final nextIndex = _variantIndexWhereGame(game);
    if (nextIndex == -1 || nextIndex == _selectedIndex) {
      return;
    }

    final preferenceKey = _variantPreferenceKey(_currentSpeciesKey);
    final languageCode = _loadedLanguageCode ?? context.l10n.languageCode;
    final nextGroupSummaries = _loadGroupSummaries(
      languageCode,
      index: nextIndex,
    );
    setState(() {
      _selectedIndex = nextIndex;
      _selectedPhaseIndex = 0;
      _selectedInfusionIndex = 0;
      _selectedEncounterIndex = 0;
      _groupSelectedId = null;
      _groupSummariesFuture = nextGroupSummaries;
      if (_usesLazyDetails) {
        _enemyFuture = EnemyRepository.loadDetail(
          _currentGame,
          _currentId,
          languageCode,
        );
      }
    });
    TutorialController.instance.selectDemoVariant(_currentId);
    unawaited(LocalStorage.setString(preferenceKey, game));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      TutorialController.instance.requestTargetRefresh();
    });
  }

  void _selectGroupedEntry(String id) {
    if (id == _currentId) return;
    setState(() {
      _groupSelectedId = id;
      _selectedPhaseIndex = 0;
      _selectedInfusionIndex = 0;
      _selectedEncounterIndex = 0;
      _enemyFuture = EnemyRepository.loadDetail(
        'g2',
        id,
        _loadedLanguageCode ?? context.l10n.languageCode,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_usesLazyDetails) {
      final future = _enemyFuture ??= _loadCurrentDetail();
      return FutureBuilder<Enemy>(
        future: future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return _buildLoadingScaffold(context);
          }
          if (snapshot.hasError || !snapshot.hasData) {
            if (TutorialController.instance.isDemoVariant(_currentId)) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) {
                  TutorialController.instance.markDetailUnavailable(
                    widget.tutorialTargetScope,
                  );
                }
              });
            }
            return _buildErrorScaffold(context, snapshot.error);
          }
          return _buildLoaded(context, snapshot.data!);
        },
      );
    }

    return _buildLoaded(context, _legacyVariants![_selectedIndex]);
  }

  Widget _buildLoadingScaffold(BuildContext context) {
    final languageCode = context.l10n.languageCode;
    return Scaffold(
      appBar: AppBar(
        title: OverflowMarqueeText(
          _currentTitle(languageCode),
          style: Theme.of(context).appBarTheme.titleTextStyle,
        ),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: AphidexLoadingPanel(
            gamePick: GamePick.all,
            title: context.l10n.loadingCreaturesTitle,
            subtitle: context.l10n.loadingCreatureDetailSubtitle,
          ),
        ),
      ),
    );
  }

  Widget _buildErrorScaffold(BuildContext context, Object? error) {
    final languageCode = context.l10n.languageCode;
    return Scaffold(
      appBar: AppBar(
        title: OverflowMarqueeText(
          _currentTitle(languageCode),
          style: Theme.of(context).appBarTheme.titleTextStyle,
        ),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: AphidexStatePanel(
            gamePick: GamePick.all,
            icon: Icons.cloud_off_rounded,
            title: context.l10n.dataUnavailableTitle,
            subtitle: error == null
                ? context.l10n.dataUnavailableSubtitle
                : '${context.l10n.errorLoadingJson}\n$error',
          ),
        ),
      ),
    );
  }

  Widget _buildLoaded(BuildContext context, Enemy enemy) {
    final l10n = context.l10n;
    final languageCode = l10n.languageCode;
    final viewportSize = MediaQuery.sizeOf(context);
    final surface = AppBreakpoints.surfaceForWidth(viewportSize.width);
    final pagePadding = surface.pagePadding;
    final useSummaryRow = surface.isExpanded || surface.isWide;
    final showCreatureCards = AppBreakpoints.shouldShowCreatureCards(
      viewportSize,
    );
    final favorites = FavoritesController.instance;
    final gold = GoldController.instance;
    final namedVariants = enemy.encounterVariants;
    if (_initialCombatContextPending) {
      _initialCombatContextPending = false;
      if (widget.initialEncounterId != null) {
        final index = namedVariants.indexWhere(
          (v) => v.id == widget.initialEncounterId,
        );
        if (index >= 0) _selectedEncounterIndex = index + 1;
      }
      if (widget.initialInfusionId != null) {
        final index = enemy.infusions.indexWhere(
          (v) => v.id == widget.initialInfusionId,
        );
        if (index >= 0) _selectedInfusionIndex = index;
      }
      if (widget.initialCombat ||
          widget.initialEncounterId != null ||
          widget.initialInfusionId != null) {
        _detailSection = _DetailSection.combat;
      }
    }
    final selectedEncounter =
        namedVariants.isEmpty || _selectedEncounterIndex == 0
        ? null
        : namedVariants[(_selectedEncounterIndex - 1).clamp(
            0,
            namedVariants.length - 1,
          )];
    final displayName =
        selectedEncounter?.name.resolve(languageCode).trim().isNotEmpty == true
        ? selectedEncounter!.name.resolve(languageCode)
        : enemy.name.resolve(languageCode);
    final requestedInfusionIndex = enemy.infusions.isEmpty
        ? 0
        : _selectedInfusionIndex.clamp(0, enemy.infusions.length - 1);
    final effectiveInfusionIndex =
        enemy.infusions.isNotEmpty &&
            enemy.game == 'g2' &&
            isUnverifiedG2Infusion(
              enemy.id,
              enemy.infusions[requestedInfusionIndex].id,
            )
        ? enemy.infusions.indexWhere(
            (i) => !isUnverifiedG2Infusion(enemy.id, i.id),
          )
        : requestedInfusionIndex;
    final selectedInfusion =
        enemy.infusions.isEmpty || effectiveInfusionIndex < 0
        ? null
        : enemy.infusions[effectiveInfusionIndex];
    final visiblePhotoAsset = EntityAssetResolver.resolveCreature(
      game: enemy.game,
      usage: selectedInfusion == null
          ? EntityAssetUsage.cover
          : EntityAssetUsage.variant,
      coverAsset: enemy.photo,
      variantAsset: selectedInfusion?.resolvedImageAsset(enemy.photo),
    ).asset;
    final weaknessesV1 = enemy.weaknesses
        .where((item) => item.trim().isNotEmpty)
        .toList();
    final resistancesV1 = enemy.resistances
        .where((item) => item.trim().isNotEmpty)
        .toList();
    final combatContext = CreatureCombatContext(
      enemy,
      encounter: selectedEncounter,
      infusion: selectedInfusion,
    );
    final effectiveHealth = combatContext.health;
    final effectiveAttacks = combatContext.attacks;
    final effectiveElementalWeaknesses = combatContext.elementalWeaknesses;
    final effectiveDamageWeaknesses = combatContext.damageWeaknesses;
    final effectiveResistances = combatContext.resistances;
    final globalReduction = globalDamageReduction(effectiveResistances);
    final specificResistance = specificResistances(effectiveResistances);
    final globalCondition =
        selectedInfusion != null &&
            globalDamageReduction(selectedInfusion.resistances) != null
        ? selectedInfusion.name.resolve(languageCode)
        : selectedEncounter != null &&
              globalDamageReduction(selectedEncounter.resistances) != null
        ? selectedEncounter.name.resolve(languageCode)
        : null;
    final effectiveInflictsEffects = _mergeStringIds(
      enemy.inflictsEffects,
      selectedInfusion?.effects ?? const [],
    );
    final effectiveTraits = _mergeLocalizedTexts(
      enemy.specialTraits,
      selectedInfusion?.specialTraits ?? const [],
    );
    final normalizedElementalWeaknesses = effectiveElementalWeaknesses
        .where((bonus) => bonus.type != 'water')
        .toList();
    final normalizedDamageWeaknesses = [
      ...effectiveDamageWeaknesses,
      ...effectiveElementalWeaknesses.where((bonus) => bonus.type == 'water'),
    ];
    final description = _visibleText(enemy.description, languageCode);
    final behavior = _visibleText(enemy.behavior, languageCode);
    final interactionWithPlayer = _visibleText(
      enemy.interactionWithPlayer,
      languageCode,
    );
    final interactionWithCreatures = _visibleText(
      enemy.interactionWithCreatures,
      languageCode,
    );
    final strategy = _visibleText(enemy.strategy, languageCode);
    final infusionRecommendations = _visibleText(
      selectedInfusion?.recommendations,
      languageCode,
    );
    final infusionCombatTips = _visibleLocalizedValues(
      selectedInfusion?.combatTips ?? const [],
      languageCode,
    );
    final tutorial = TutorialController.instance;
    final tutorialEffectId = tutorial.tutorialEffectIdForEnemy(enemy.id);
    final tutorialEffectKey = tutorialEffectId == null
        ? null
        : tutorial.keyFor(
            tutorialAnchorDetailEffect(tutorialEffectId),
            scope: widget.tutorialTargetScope,
          );
    var tutorialAnchorAssigned = false;
    var detailEffectsAnchorAssigned = false;

    GlobalKey? consumeTutorialEffectKey(String effectId) {
      if (tutorialEffectKey == null ||
          tutorialAnchorAssigned ||
          tutorialEffectId != effectId) {
        return null;
      }
      tutorialAnchorAssigned = true;
      return tutorialEffectKey;
    }

    Widget wrapTutorialAnchor(String anchorId, {required Widget child}) {
      return KeyedSubtree(
        key: tutorial.keyFor(anchorId, scope: widget.tutorialTargetScope),
        child: child,
      );
    }

    Widget wrapDetailEffectsAnchor(Widget child) {
      if (detailEffectsAnchorAssigned) {
        return child;
      }
      detailEffectsAnchorAssigned = true;
      return KeyedSubtree(
        key: tutorial.keyFor(
          tutorialAnchorDetailEffects,
          scope: widget.tutorialTargetScope,
        ),
        child: child,
      );
    }

    final availableSections = <_DetailSection>[
      _DetailSection.summary,
      if (!enemy.hideHealth ||
          _hasCombatMoves(enemy) ||
          effectiveAttacks.isNotEmpty ||
          enemy.bossPhases.isNotEmpty ||
          enemy.combatStats != null ||
          effectiveElementalWeaknesses.isNotEmpty ||
          effectiveDamageWeaknesses.isNotEmpty ||
          effectiveResistances.isNotEmpty ||
          strategy != null)
        _DetailSection.combat,
      if (enemy.loot.isNotEmpty ||
          enemy.advancedLootTable.isNotEmpty ||
          enemy.lootTransformations.isNotEmpty ||
          enemy.rewardUnlocks.isNotEmpty ||
          NativeLootRepository.cached?.profiles(enemy.game, enemy.id).isNotEmpty == true)
        _DetailSection.loot,
      if (_hasVisibleLocalizedList(enemy.environments, languageCode) ||
          _hasLocalizedText(enemy.respawnInfo, languageCode) ||
          enemy.locations.isNotEmpty ||
          (enemy.game == 'g1' &&
              G1EncounterData.creatureIds.contains(enemy.id)) ||
          enemy.eventAppearances.isNotEmpty ||
          enemy.appearanceType != 'unknown')
        _DetailSection.location,
    ];
    final activeSection = availableSections.contains(_detailSection)
        ? _detailSection
        : _DetailSection.summary;
    final tutorialStep = tutorial.step;
    final expectedSection = switch (tutorialStep) {
      TutorialStep.detailSummary || TutorialStep.detailVariant =>
        _DetailSection.summary,
      TutorialStep.detailCombat ||
      TutorialStep.detailRecommendations ||
      TutorialStep.detailEffects ||
      TutorialStep.detailEffect => _DetailSection.combat,
      TutorialStep.detailLoot => _DetailSection.loot,
      TutorialStep.detailLocation => _DetailSection.location,
      _ => null,
    };
    if (tutorialStep != null &&
        expectedSection != null &&
        expectedSection == _detailSection &&
        tutorial.isDemoVariant(enemy.id)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          tutorial.markDetailReady(tutorialStep, widget.tutorialTargetScope);
        }
      });
    }

    return Scaffold(
      appBar: AppBar(
        title: OverflowMarqueeText(
          displayName,
          style: Theme.of(context).appBarTheme.titleTextStyle,
        ),
        actions: [
          ValueListenableBuilder<Set<String>>(
            valueListenable: favorites.favorites,
            builder: (context, favIds, _) {
              final favoriteKey = enemy.resolvedFavoriteKey;
              final isFavorite = favIds.contains(favoriteKey);
              return IconButton(
                icon: Icon(isFavorite ? Icons.star : Icons.star_border),
                onPressed: () => favorites.toggle(favoriteKey),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 12),
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(pagePadding.left, 4, pagePadding.right, 4),
              child: _DetailSectionPicker(
                selected: activeSection,
                sections: availableSections,
                language: languageCode,
                tutorialScope: widget.tutorialTargetScope,
                onSelected: _selectDetailSection,
              ),
            ),
            Expanded(child: _DetailScroll(
              eager: tutorial.isActive && tutorial.isDemoVariant(enemy.id),
          controller: _detailScrollController,
          padding: EdgeInsets.fromLTRB(
            pagePadding.left,
            pagePadding.top,
            pagePadding.right,
            pagePadding.bottom,
          ),
          children: [
            if (_variantCount > 1) ...[
              wrapTutorialAnchor(
                tutorialAnchorDetailVariant,
                child: _VariantSwitcher(
                  selectedGame: enemy.game,
                  onChanged: _selectVariant,
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (_groupSummariesFuture != null) ...[
              FutureBuilder<List<EnemyIndexEntry>>(
                future: _groupSummariesFuture,
                builder: (context, snapshot) {
                  final entries = snapshot.data ?? const <EnemyIndexEntry>[];
                  if (entries.length < 2) return const SizedBox.shrink();
                  return _RelatedEntrySwitcher(
                    entries: entries,
                    selectedId: enemy.id,
                    onChanged: _selectGroupedEntry,
                  );
                },
              ),
              const SizedBox(height: 12),
            ],
            if (namedVariants.isNotEmpty) ...[
              _EncounterVariantSwitcher(
                baseName: enemy.name.resolve(languageCode),
                variants: namedVariants,
                selectedIndex: _selectedEncounterIndex,
                languageCode: languageCode,
                onChanged: (index) => setState(() {
                  _selectedEncounterIndex = index;
                  _selectedPhaseIndex = 0;
                }),
              ),
              const SizedBox(height: 12),
            ],
            if (activeSection == _DetailSection.summary)
              useSummaryRow
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 11,
                        child: wrapTutorialAnchor(
                          tutorialAnchorDetailSummary,
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeOutCubic,
                            child: _DetailPhotoPanel(
                              key: ValueKey(
                                'detail-photo-${enemy.id}-${selectedInfusion?.id ?? 'base'}',
                              ),
                              photoAsset: visiblePhotoAsset,
                              title: displayName,
                              gamePick: _gamePickForEnemy(enemy),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 9,
                        child: _DetailSummarySidebar(
                          enemy: enemy,
                          gold: gold,
                          l10n: l10n,
                          showCreatureCards: showCreatureCards,
                        ),
                      ),
                    ],
                  )
                : Column(
                    children: [
                      wrapTutorialAnchor(
                        tutorialAnchorDetailSummary,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 180),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeOutCubic,
                          child: _DetailPhotoPanel(
                            key: ValueKey(
                              'detail-photo-${enemy.id}-${selectedInfusion?.id ?? 'base'}',
                            ),
                            photoAsset: visiblePhotoAsset,
                            title: displayName,
                            gamePick: _gamePickForEnemy(enemy),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _DetailSummarySidebar(
                        enemy: enemy,
                        gold: gold,
                        l10n: l10n,
                        showCreatureCards: showCreatureCards,
                      ),
                    ],
                  ),
            if (enemy.infusions.length > 1) ...[
              _InfusionSwitcher(
                infusions: enemy.infusions,
                selectedIndex: effectiveInfusionIndex,
                unverifiedIds: {
                  if (enemy.game == 'g2')
                    for (final infusion in enemy.infusions)
                      if (isUnverifiedG2Infusion(enemy.id, infusion.id))
                        infusion.id,
                },
                languageCode: languageCode,
                onChanged: (index) =>
                    setState(() => _selectedInfusionIndex = index),
              ),
              const SizedBox(height: 12),
            ],
            if (activeSection == _DetailSection.summary) ...[
              const SizedBox(height: 18),
              if (enemy.healthDisplay.shouldRender && !enemy.hideHealth) ...[
                _HealthBar(
                  health: effectiveHealth,
                  displayMode: enemy.healthDisplay,
                ),
                const SizedBox(height: 12),
              ],
              if (normalizedElementalWeaknesses.isNotEmpty ||
                  normalizedDamageWeaknesses.isNotEmpty) ...[
                Text(
                  l10n.weaknessesTitle,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                _BonusWrap(
                  game: enemy.game,
                  bonuses: [
                    ...normalizedElementalWeaknesses,
                    ...normalizedDamageWeaknesses,
                  ],
                ),
                const SizedBox(height: 12),
              ],
              if (specificResistance.isNotEmpty) ...[
                Text(
                  l10n.resistancesTitle,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                _BonusWrap(game: enemy.game, bonuses: specificResistance, dim: true),
                const SizedBox(height: 12),
              ],
              if (globalReduction != null)
                GlobalDamageReductionNotice(
                  bonus: globalReduction,
                  language: languageCode,
                  condition: globalCondition,
                ),
              if (availableSections.contains(_DetailSection.combat))
                TextButton.icon(
                  onPressed: () => _selectDetailSection(_DetailSection.combat),
                  icon: const Icon(Icons.sports_mma),
                  label: Text(
                    uiText(
                      languageCode,
                      'View combat',
                      'Ver combate',
                      'Посмотреть бой',
                      'Ver combate',
                    ),
                  ),
                ),
              if (CreatureKillTracking.supportsEnemy(enemy)) ...[
                _KillCountSection(enemyId: enemy.id),
                const SizedBox(height: 18),
              ],
              if (description != null) ...[
                _TextSection(title: l10n.descriptionTitle, value: description),
                const SizedBox(height: 18),
              ],
              if (enemy.availabilityStatus == 'implemented_unconfirmed') ...[
                _ExtractorAvailabilityNotice(languageCode: languageCode),
                const SizedBox(height: 18),
              ],
              if (!_hasWikiContent(enemy)) ...[
                Text(
                  l10n.upcomingTitle,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Text(l10n.upcomingItems),
              ],
            ],
            if (activeSection == _DetailSection.combat) ...[
              if (enemy.healthDisplay.shouldRender && !enemy.hideHealth) ...[
                _HealthBar(
                  health: effectiveHealth,
                  displayMode: enemy.healthDisplay,
                ),
                if ((enemy.game == 'g1' || enemy.game == 'g2') &&
                    enemy.isKillable &&
                    enemy.entryKind == CatalogEntryKind.creature) ...[
                  const SizedBox(height: 8),
                  if (enemy.bossPhases.isEmpty)
                    StunResistancePanel(
                      combat: combatContext,
                      airborneSelection:
                          _airborneSelections[combatContext.identity],
                      onAirborneChanged: (value) {
                        _airborneSelections[combatContext.identity] = value;
                      },
                    )
                  else
                    Text(
                      uiText(
                        languageCode,
                        'Phase-specific stun values are unavailable.',
                        'Los valores de aturdimiento por fase no están disponibles.',
                        'Значения оглушения по фазам недоступны.',
                        'Valores de atordoamento por fase indisponíveis.',
                      ),
                    ),
                ],
                const SizedBox(height: 18),
              ],
              if ((enemy.game == 'g1' || enemy.game == 'g2') &&
                  enemy.isKillable &&
                  enemy.entryKind == CatalogEntryKind.creature)
                CreatureMobilitySection(combat: combatContext),
              if ((enemy.game == 'g1' || enemy.game == 'g2') &&
                  enemy.isKillable &&
                  selectedEncounter == null &&
                  selectedInfusion == null)
                CombatProfileLink(
                  game: enemy.game,
                  id: enemy.id,
                  label: enemy.name.resolve(languageCode),
                ),
              if ((enemy.game == 'g1' || enemy.game == 'g2') &&
                  !combatContext.isVariant &&
                  enemy.isKillable &&
                  enemy.entryKind == CatalogEntryKind.creature)
                CombatProfileExample(
                  game: enemy.game,
                  id: enemy.id,
                  includeStun: false,
                ),
              if ((enemy.game == 'g1' || enemy.game == 'g2') &&
                  enemy.isKillable &&
                  !enemy.hideHealth &&
                  enemy.collectionGroup != 'buggy' &&
                  enemy.buggyProfile == null &&
                  enemy.entryKind == CatalogEntryKind.creature) ...[
                wrapTutorialAnchor(
                  tutorialAnchorDetailRecommendations,
                  child: WeaponRecommendationsSection(
                    enemy: enemy,
                    combatContext: combatContext,
                    contextLabel: [
                      if (selectedEncounter != null)
                        selectedEncounter.name.resolve(languageCode),
                      if (selectedInfusion != null)
                        selectedInfusion.name.resolve(languageCode),
                    ].join(' · '),
                  ),
                ),
                const SizedBox(height: 18),
              ],
              if (_hasV2(enemy)) ...[
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (normalizedElementalWeaknesses.isNotEmpty) ...[
                      wrapDetailEffectsAnchor(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.elementalWeakness,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 8),
                            _BonusWrap(
                              game: enemy.game,
                              bonuses: normalizedElementalWeaknesses,
                              tutorialEffectId: tutorialEffectId,
                              tutorialEffectKeyBuilder:
                                  consumeTutorialEffectKey,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (normalizedDamageWeaknesses.isNotEmpty) ...[
                      wrapDetailEffectsAnchor(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.damageWeakness,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 8),
                            _BonusWrap(
                              game: enemy.game,
                              bonuses: normalizedDamageWeaknesses,
                              tutorialEffectId: tutorialEffectId,
                              tutorialEffectKeyBuilder:
                                  consumeTutorialEffectKey,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (enemy.resolvedWeakPoints.isNotEmpty) ...[
                      _WeakPointsSection(
                        game: enemy.game,
                        points: enemy.resolvedWeakPoints,
                        tutorialEffectId: tutorialEffectId,
                        tutorialEffectKeyBuilder: consumeTutorialEffectKey,
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (globalReduction != null) ...[
                      GlobalDamageReductionNotice(
                        bonus: globalReduction,
                        language: languageCode,
                        condition: globalCondition,
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (specificResistance.isNotEmpty) ...[
                      wrapDetailEffectsAnchor(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.resistancesTitle,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 8),
                            _BonusWrap(
                              game: enemy.game,
                              bonuses: specificResistance,
                              dim: true,
                              tutorialEffectId: tutorialEffectId,
                              tutorialEffectKeyBuilder:
                                  consumeTutorialEffectKey,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (enemy.immunities.isNotEmpty) ...[
                      Text(
                        PtBrOverlay.surfacePresentation(
                          'lib/screens/enemy_detail_screen.dart',
                          languageCode,
                          'Immunities',
                          languageCode == 'es'
                              ? 'Inmunidades'
                              : languageCode == 'ru'
                              ? 'Иммунитеты'
                              : 'Immunities',
                        ),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: enemy.immunities.map((value) {
                          final effectId = normalizedTechnicalEffectId(value);
                          final effectName =
                              effectCatalogEntryById(
                                effectId,
                              )?.nameFor(languageCode) ??
                              _humanizedEffectFallback(value);
                          return Chip(
                            avatar: IconBadge.asset(
                              assetName: UiMapper.effectIcon(effectId),
                              size: 18,
                              padding: EdgeInsets.zero,
                            ),
                            label: Text('$effectName — ${l10n.immuneLabel}'),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 16),
                    ],
                  ],
                ),
                const SizedBox(height: 18),
              ],
              if (!_hasV2(enemy) &&
                  (weaknessesV1.isNotEmpty ||
                      enemy.resolvedWeakPoints.isNotEmpty ||
                      resistancesV1.isNotEmpty)) ...[
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (weaknessesV1.isNotEmpty) ...[
                      wrapDetailEffectsAnchor(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.weaknessesTitle,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: weaknessesV1
                                  .map(
                                    (weakness) => Container(
                                      key: consumeTutorialEffectKey(weakness),
                                      child: InkWell(
                                        key: ValueKey(
                                          'effect-legacy-weakness-$weakness',
                                        ),
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                        onTap: () => _openEffectDetails(
                                          context,
                                          weakness,
                                          tutorialEffectId: tutorialEffectId,
                                        ),
                                        child: IconBadge.asset(
                                          assetName: UiMapper.effectIcon(
                                            weakness,
                                          ),
                                          size: 26,
                                        ),
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (enemy.resolvedWeakPoints.isNotEmpty) ...[
                      _WeakPointsSection(
                        game: enemy.game,
                        points: enemy.resolvedWeakPoints,
                        tutorialEffectId: tutorialEffectId,
                        tutorialEffectKeyBuilder: consumeTutorialEffectKey,
                      ),
                      if (resistancesV1.isNotEmpty) const SizedBox(height: 16),
                    ],
                    if (resistancesV1.isNotEmpty) ...[
                      wrapDetailEffectsAnchor(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.resistancesTitle,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: resistancesV1
                                  .map(
                                    (resistance) => Opacity(
                                      opacity: 0.75,
                                      child: Container(
                                        key: consumeTutorialEffectKey(
                                          resistance,
                                        ),
                                        child: InkWell(
                                          key: ValueKey(
                                            'effect-legacy-resistance-$resistance',
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                          onTap: () => _openEffectDetails(
                                            context,
                                            resistance,
                                            tutorialEffectId: tutorialEffectId,
                                          ),
                                          child: IconBadge.asset(
                                            assetName: UiMapper.effectIcon(
                                              resistance,
                                            ),
                                            size: 24,
                                          ),
                                        ),
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 18),
              ],
              if (effectiveInflictsEffects.isNotEmpty ||
                  enemy.inflicts.isNotEmpty ||
                  effectiveTraits.isNotEmpty) ...[
                _InflictsTraitsSection(
                  game: enemy.game,
                  inflictsEffects: effectiveInflictsEffects,
                  inflicts: enemy.inflicts,
                  traits: effectiveTraits,
                  l10n: l10n,
                  languageCode: languageCode,
                ),
                const SizedBox(height: 18),
              ],
              if (infusionRecommendations != null ||
                  infusionCombatTips.isNotEmpty) ...[
                _BulletTextSection(
                  title: l10n.infusionRecommendationsTitle,
                  value: infusionRecommendations,
                  items: infusionCombatTips,
                ),
                const SizedBox(height: 18),
              ],
              if (_hasLocalizedText(
                    enemy.lesserMutationsDescription,
                    languageCode,
                  ) ||
                  _hasVisibleLocalizedList(
                    enemy.lesserMutations,
                    languageCode,
                  )) ...[
                _BulletTextSection(
                  title: l10n.lesserMutationsTitle,
                  value: _visibleText(
                    enemy.lesserMutationsDescription,
                    languageCode,
                  ),
                  items: _visibleLocalizedValues(
                    enemy.lesserMutations,
                    languageCode,
                  ),
                ),
                const SizedBox(height: 18),
              ],
              if (enemy.combatStats != null) ...[
                _CombatStatsSection(
                  stats: enemy.combatStats!,
                  fallbackHealth: effectiveHealth?.value,
                  showStun: enemy.game != 'g1' && enemy.game != 'g2',
                  showHealth:
                      !enemy.healthDisplay.shouldRender && !enemy.hideHealth,
                  l10n: l10n,
                  languageCode: languageCode,
                ),
                const SizedBox(height: 18),
              ],
              if (enemy.buggyProfile != null) ...[
                _BuggyProfileSection(
                  profile: enemy.buggyProfile!,
                  languageCode: languageCode,
                ),
                const SizedBox(height: 18),
                if (enemy.game == 'g2') ...[
                  G2TamingSection(creatureId: enemy.id),
                  const SizedBox(height: 18),
                ],
              ],
              if (enemy.bossPhases.isNotEmpty) ...[
                _BossPhasesSection(
                  enemy: enemy,
                  l10n: l10n,
                  languageCode: languageCode,
                  selectedIndex: _selectedPhaseIndex.clamp(
                    0,
                    enemy.bossPhases.length - 1,
                  ),
                  onChanged: (index) =>
                      setState(() => _selectedPhaseIndex = index),
                ),
                const SizedBox(height: 18),
              ],
              if (!g1NonDuelIds.contains(enemy.id) &&
                  (_hasCombatMoves(enemy) || effectiveAttacks.isNotEmpty) &&
                  enemy.bossPhases.isEmpty) ...[
                _CollapsibleCardSection(
                  title: enemy.abilities.isNotEmpty
                      ? l10n.abilitiesTitle
                      : l10n.attacksTitle,
                  child: enemy.abilities.isNotEmpty
                      ? _AbilitiesSection(
                          abilities: enemy.abilities,
                          l10n: l10n,
                          languageCode: languageCode,
                          embedded: true,
                        )
                      : _AttackListSection(
                          attacks: effectiveAttacks,
                          enemyId:
                              enemy.game == 'g1' && !combatContext.isVariant
                              ? enemy.id
                              : null,
                          g2EnemyId:
                              enemy.game == 'g2' && !combatContext.isVariant
                              ? enemy.id
                              : null,
                          embedded: true,
                        ),
                ),
                if (enemy.game == 'g2' &&
                    !combatContext.isVariant &&
                    enemy.abilities.isNotEmpty &&
                    effectiveAttacks.any((a) => a.statusEffects.isNotEmpty))
                  _CollapsibleCardSection(
                    title: uiText(
                      languageCode,
                      'Effects by attack',
                      'Efectos por ataque',
                      'Эффекты атак',
                      'Efeitos por ataque',
                    ),
                    child: _AttackListSection(
                      attacks: effectiveAttacks
                          .where((a) => a.statusEffects.isNotEmpty)
                          .toList(),
                      g2EnemyId: enemy.id,
                      embedded: true,
                    ),
                  ),
                const SizedBox(height: 18),
              ],
              if (behavior != null) ...[
                _TextSection(title: l10n.behaviorTitle, value: behavior),
                const SizedBox(height: 18),
              ],
              if (interactionWithPlayer != null) ...[
                _TextSection(
                  title: l10n.interactionWithPlayerTitle,
                  value: interactionWithPlayer,
                ),
                const SizedBox(height: 18),
              ],
              if (interactionWithCreatures != null) ...[
                _TextSection(
                  title: l10n.interactionWithCreaturesTitle,
                  value: interactionWithCreatures,
                ),
                const SizedBox(height: 18),
              ],
              if (strategy != null) ...[
                _TextSection(title: l10n.strategyTitle, value: strategy),
                const SizedBox(height: 18),
              ],
            ],
            if (activeSection == _DetailSection.loot) ...[
              if (enemy.loot.isNotEmpty ||
                  enemy.advancedLootTable.isNotEmpty ||
                  enemy.lootTransformations.isNotEmpty ||
                  NativeLootRepository.cached?.profiles(enemy.game, enemy.id).isNotEmpty == true) ...[
                CreatureLootSection(
                  creatureId: enemy.id,
                  game: enemy.game,
                  loot: enemy.loot,
                  advancedLoot: enemy.advancedLootTable,
                  transformations: enemy.lootTransformations,
                  l10n: l10n,
                  languageCode: languageCode,
                  embedded: true,
                ),
                const SizedBox(height: 18),
              ],
              if (enemy.rewardUnlocks.isNotEmpty) ...[
                _RewardUnlocksSection(
                  rewards: enemy.rewardUnlocks,
                  title: l10n.rewardsUnlocksTitle,
                  languageCode: languageCode,
                ),
                const SizedBox(height: 18),
              ],
            ],
            if (activeSection == _DetailSection.location) ...[
              if (_hasVisibleLocalizedList(enemy.environments, languageCode) ||
                  _hasLocalizedText(enemy.respawnInfo, languageCode) ||
                  enemy.locations.isNotEmpty ||
                  enemy.eventAppearances.isNotEmpty ||
                  enemy.appearanceType != 'unknown') ...[
                _CreatureAppearanceSection(
                  enemy: enemy,
                  languageCode: languageCode,
                ),
                const SizedBox(height: 18),
              ],
            ],
            const SizedBox(height: 8),
            ValueListenableBuilder<bool>(
              valueListenable: MonetizationController.instance.adsRemoved,
              builder: (context, _, child) {
                if (!MonetizationController.instance.shouldShowAds) {
                  return const SizedBox.shrink();
                }
                return child!;
              },
              child: const InlineBannerAdCard(),
            ),
          ],
        )),
          ],
        ),
      ),
    );
  }

  void _selectDetailSection(_DetailSection section) {
    if (_detailSection == section) return;
    setState(() => _detailSection = section);
    if (_detailScrollController.hasClients) _detailScrollController.jumpTo(0);
  }
}

/// During the guide, keep anchors mounted so they can be scrolled into view.
/// Normal browsing keeps the lazy list.
class _DetailScroll extends StatelessWidget {
  const _DetailScroll({
    required this.eager,
    required this.controller,
    required this.padding,
    required this.children,
  });

  final bool eager;
  final ScrollController controller;
  final EdgeInsets padding;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => eager
      ? SingleChildScrollView(
          controller: controller,
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        )
      : ListView(controller: controller, padding: padding, children: children);
}

class _DetailSectionPicker extends StatelessWidget {
  const _DetailSectionPicker({
    required this.selected,
    required this.sections,
    required this.language,
    required this.tutorialScope,
    required this.onSelected,
  });
  final _DetailSection selected;
  final List<_DetailSection> sections;
  final String language;
  final TutorialTargetScope tutorialScope;
  final ValueChanged<_DetailSection> onSelected;

  String _label(_DetailSection section) {
    final labels = switch (section) {
      _DetailSection.summary => const ['Summary', 'Resumen', 'Обзор', 'Resumo'],
      _DetailSection.combat => const ['Combat', 'Combate', 'Бой', 'Combate'],
      _DetailSection.loot => const ['Loot', 'Botín', 'Добыча', 'Saque'],
      _DetailSection.location => const [
        'Location',
        'Ubicación',
        'Местоположение',
        'Localização',
      ],
    };
    return labels[switch (language) {
      'es' => 1,
      'ru' => 2,
      'pt-BR' || 'pt' => 3,
      _ => 0,
    }];
  }

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 2,
    children: [
      for (final section in sections)
        KeyedSubtree(
          key: switch (section) {
            _DetailSection.combat => TutorialController.instance.keyFor(
              tutorialAnchorDetailCombat,
              scope: tutorialScope,
            ),
            _DetailSection.loot => TutorialController.instance.keyFor(
              tutorialAnchorDetailLoot,
              scope: tutorialScope,
            ),
            _DetailSection.location => TutorialController.instance.keyFor(
              tutorialAnchorDetailLocation,
              scope: tutorialScope,
            ),
            _DetailSection.summary => null,
          },
          child: ChoiceChip(
            label: Text(_label(section)),
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            selected: selected == section,
            onSelected: (_) => onSelected(section),
          ),
        ),
    ],
  );
}

class _VariantSwitcher extends StatelessWidget {
  final String selectedGame;
  final ValueChanged<String> onChanged;

  const _VariantSwitcher({required this.selectedGame, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SegmentedButton<String>(
      segments: [
        ButtonSegment(value: 'g1', label: Text(l10n.groundedOne)),
        ButtonSegment(value: 'g2', label: Text(l10n.groundedTwo)),
      ],
      selected: {selectedGame},
      onSelectionChanged: (selection) => onChanged(selection.first),
    );
  }
}

class _RelatedEntrySwitcher extends StatelessWidget {
  final List<EnemyIndexEntry> entries;
  final String selectedId;
  final ValueChanged<String> onChanged;

  const _RelatedEntrySwitcher({
    required this.entries,
    required this.selectedId,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final orderedEntries = [...entries]
      ..sort((a, b) => (a.order ?? 999999).compareTo(b.order ?? 999999));
    return _CompactVariantNavigator<String>(
      key: const ValueKey('related-entry-navigator'),
      keyPrefix: 'related-entry',
      options: [
        for (final entry in orderedEntries)
          _VariantNavigatorOption(
            value: entry.id,
            label: entry.name,
            key: ValueKey('related-entry-${entry.id}'),
          ),
      ],
      selectedValue: selectedId,
      onChanged: onChanged,
    );
  }
}

class _EncounterVariantSwitcher extends StatelessWidget {
  final String baseName;
  final List<EncounterVariant> variants;
  final int selectedIndex;
  final String languageCode;
  final ValueChanged<int> onChanged;

  const _EncounterVariantSwitcher({
    required this.baseName,
    required this.variants,
    required this.selectedIndex,
    required this.languageCode,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return _CompactVariantNavigator<int>(
      key: const ValueKey('encounter-variant-navigator'),
      keyPrefix: 'encounter-variant',
      options: [
        const _VariantNavigatorOption(
          value: 0,
          label: '',
          key: ValueKey('encounter-variant-base'),
        ),
        for (var index = 0; index < variants.length; index++)
          _VariantNavigatorOption(
            value: index + 1,
            key: ValueKey('encounter-variant-${variants[index].id}'),
            label: variants[index].name.resolve(languageCode),
          ),
      ],
      selectedValue: selectedIndex,
      baseLabel: baseName,
      onChanged: onChanged,
    );
  }
}

class _VariantNavigatorOption<T> {
  final T value;
  final String label;
  final Key key;

  const _VariantNavigatorOption({
    required this.value,
    required this.label,
    required this.key,
  });
}

class _CompactVariantNavigator<T> extends StatefulWidget {
  final String keyPrefix;
  final List<_VariantNavigatorOption<T>> options;
  final T selectedValue;
  final String? baseLabel;
  final ValueChanged<T> onChanged;

  const _CompactVariantNavigator({
    super.key,
    required this.keyPrefix,
    required this.options,
    required this.selectedValue,
    required this.onChanged,
    this.baseLabel,
  });

  @override
  State<_CompactVariantNavigator<T>> createState() =>
      _CompactVariantNavigatorState<T>();
}

class _CompactVariantNavigatorState<T>
    extends State<_CompactVariantNavigator<T>> {
  late T _selectedValue;

  @override
  void initState() {
    super.initState();
    _selectedValue = widget.selectedValue;
  }

  @override
  void didUpdateWidget(covariant _CompactVariantNavigator<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedValue != oldWidget.selectedValue ||
        !widget.options.any((option) => option.value == _selectedValue)) {
      _selectedValue = widget.selectedValue;
    }
  }

  int get _selectedIndex {
    final index = widget.options.indexWhere(
      (option) => option.value == _selectedValue,
    );
    return index < 0 ? 0 : index;
  }

  String _labelFor(_VariantNavigatorOption<T> option) =>
      option.label.isEmpty ? (widget.baseLabel ?? '') : option.label;

  void _select(T value) {
    if (value == _selectedValue) return;
    setState(() => _selectedValue = value);
    widget.onChanged(value);
  }

  void _step(int offset) {
    if (widget.options.length < 2) return;
    final next = (_selectedIndex + offset) % widget.options.length;
    _select(widget.options[next < 0 ? widget.options.length - 1 : next].value);
  }

  Future<void> _showPicker(BuildContext context) async {
    final selected = await showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 12),
          children: [
            for (final option in widget.options)
              ListTile(
                key: option.key,
                leading: option.value == _selectedValue
                    ? const Icon(Icons.check_circle)
                    : const Icon(Icons.circle_outlined),
                title: Text(_labelFor(option)),
                selected: option.value == _selectedValue,
                onTap: () => Navigator.of(context).pop(option.value),
              ),
          ],
        ),
      ),
    );
    if (selected != null) _select(selected);
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.options[_selectedIndex];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          children: [
            IconButton(
              key: ValueKey('${widget.keyPrefix}-previous'),
              tooltip: MaterialLocalizations.of(context).previousPageTooltip,
              onPressed: widget.options.length > 1 ? () => _step(-1) : null,
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: OutlinedButton.icon(
                key: ValueKey('${widget.keyPrefix}-picker'),
                onPressed: () => _showPicker(context),
                icon: const Icon(Icons.swap_horiz, size: 18),
                label: Text(
                  _labelFor(selected),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            IconButton(
              key: ValueKey('${widget.keyPrefix}-next'),
              tooltip: MaterialLocalizations.of(context).nextPageTooltip,
              onPressed: widget.options.length > 1 ? () => _step(1) : null,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryStatCard extends StatelessWidget {
  final Widget icon;
  final String label;
  final String value;

  const _SummaryStatCard({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        border: Border.all(color: Colors.black12),
      ),
      child: Row(
        children: [
          icon,
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                OverflowMarqueeText(
                  value,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailPhotoPanel extends StatelessWidget {
  final String photoAsset;
  final String title;
  final GamePick gamePick;

  const _DetailPhotoPanel({
    super.key,
    required this.photoAsset,
    required this.title,
    required this.gamePick,
  });

  @override
  Widget build(BuildContext context) {
    if (photoAsset.trim().isEmpty) {
      return AphidexStatePanel(
        gamePick: gamePick,
        icon: Icons.image_not_supported_outlined,
        title: context.l10n.noImageTitle,
        subtitle: context.l10n.noImageSubtitle,
        compact: true,
      );
    }

    final ownerPhoto = photoAsset ==
        'assets/g2/creatures/photos/owner_irgo_diving_bell_20261226.jpg';
    final image = ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: AspectRatio(
        aspectRatio: ownerPhoto ? 16 / 9 : 16 / 10,
        child: Image.asset(
          photoAsset,
          fit: ownerPhoto ? BoxFit.contain : BoxFit.cover,
          cacheWidth: 1280,
          errorBuilder: (context, error, stackTrace) {
            return AphidexStatePanel(
              gamePick: gamePick,
              icon: Icons.image_not_supported_outlined,
              title: context.l10n.noImageTitle,
              subtitle: title,
              compact: true,
            );
          },
        ),
      ),
    );
    if (!ownerPhoto) return image;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        image,
        Text(
          uiText(Localizations.localeOf(context).languageCode,
              'Owner’s capture', 'Captura del propietario',
              'Снимок владельца', 'Captura do proprietário'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _DetailSummarySidebar extends StatelessWidget {
  final Enemy enemy;
  final GoldController gold;
  final AppLocalizations l10n;
  final bool showCreatureCards;

  const _DetailSummarySidebar({
    required this.enemy,
    required this.gold,
    required this.l10n,
    required this.showCreatureCards,
  });

  @override
  Widget build(BuildContext context) {
    final isBuggy = enemy.collectionGroup == 'buggy';
    final showDanger =
        !isBuggy &&
        !g1NonDuelIds.contains(enemy.id) &&
        enemy.id != 'g2_crow' &&
        !isKoiEncounter(enemy.id);
    return Column(
      children: [
        Row(
          children: [
            if (showDanger)
              Expanded(
                child: _SummaryStatCard(
                  icon: IconBadge.asset(
                    assetName: UiMapper.dangerIcon(
                      enemy.isUnderConstruction ? 'proximamente' : enemy.danger,
                    ),
                    size: 24,
                    padding: const EdgeInsets.all(4),
                    borderRadius: 12,
                  ),
                  label: enemy.isUnderConstruction
                      ? l10n.underConstructionLabel
                      : l10n.filterDanger,
                  value: enemy.isUnderConstruction
                      ? l10n.underConstructionLabel
                      : l10n.dangerLevelLabel(
                          UiMapper.canonicalDangerLevel(enemy.danger),
                        ),
                ),
              ),
            if (showDanger) const SizedBox(width: 10),
            Expanded(
              child: _SummaryStatCard(
                icon: Image.asset(
                  UiMapper.tierIcon(
                    tier: enemy.tier,
                    isBoss: enemy.isBoss,
                    game: enemy.game,
                    cardTier: enemy.cardTier,
                    bossCardStyle: enemy.bossCardStyle,
                  ),
                  width: 28,
                  height: 28,
                ),
                label: l10n.tierTitle,
                value: formatTierSummaryLabel(
                  tier: enemy.tier,
                  isBoss: enemy.isBoss,
                  bossLabel: l10n.filterBoss,
                ),
              ),
            ),
          ],
        ),
        if (g1NonDuelIds.contains(enemy.id) || enemy.id == 'g2_crow' || isKoiEncounter(enemy.id))
          Text(uiText(Localizations.localeOf(context).languageCode,
            'Colossus · Non-combat encounter', 'Coloso · Encuentro sin combate',
            'Колосс · Встреча без боя', 'Colosso · Encontro sem combate')),
        if (showCreatureCards && enemy.hasCreatureCard) ...[
          const SizedBox(height: 16),
          ValueListenableBuilder<CreatureCardProgressMap>(
            valueListenable: gold.progress,
            builder: (context, progressByKey, _) {
              return _CreatureCardSection(
                enemy: enemy,
                progress: resolveCreatureCardProgress(
                  enemy,
                  progressByKey,
                  legacyGoldIds: gold.gold.value,
                ),
                showViewer: true,
              );
            },
          ),
        ],
        if (!showCreatureCards && enemy.hasCreatureCard) ...[
          const SizedBox(height: 16),
          ValueListenableBuilder<CreatureCardProgressMap>(
            valueListenable: gold.progress,
            builder: (context, progressByKey, _) {
              return _CreatureCardSection(
                enemy: enemy,
                progress: resolveCreatureCardProgress(
                  enemy,
                  progressByKey,
                  legacyGoldIds: gold.gold.value,
                ),
                showViewer: false,
              );
            },
          ),
        ],
      ],
    );
  }
}

class _CreatureCardSection extends StatelessWidget {
  final Enemy enemy;
  final CreatureCardProgress progress;
  final bool showViewer;

  const _CreatureCardSection({
    required this.enemy,
    required this.progress,
    required this.showViewer,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final canToggle = shouldTrackCreatureCardProgress(enemy);
    final current = normalizeCreatureCardProgress(enemy, progress);
    final next = nextCreatureCardProgress(enemy, current);
    final cardAsset = EntityAssetResolver.resolveEnemy(
      enemy,
      EntityAssetUsage.card,
      selectedCardAsset:
          resolveCreatureCardAsset(enemy, current) ?? enemy.defaultCardAsset,
    ).asset;
    final accentColor = switch (current) {
      CreatureCardProgress.gold => const Color(0xFFFFD54F),
      CreatureCardProgress.obtained => Theme.of(context).colorScheme.primary,
      CreatureCardProgress.unowned => Theme.of(context).colorScheme.outline,
    };

    return Column(
      key: showViewer ? const ValueKey('creature-card-section') : null,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          showViewer ? l10n.creatureCardTitle : l10n.creatureCardProgressTitle,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        _CreatureCardProgressButton(
          enemy: enemy,
          current: current,
          next: next,
          canToggle: canToggle,
          accentColor: accentColor,
        ),
        if (showViewer && cardAsset.trim().isNotEmpty) ...[
          const SizedBox(height: 10),
          _CreatureCardViewer(
            assetName: cardAsset,
            progress: current,
            accentColor: accentColor,
          ),
        ],
      ],
    );
  }
}

class _CreatureCardProgressButton extends StatelessWidget {
  final Enemy enemy;
  final CreatureCardProgress current;
  final CreatureCardProgress next;
  final bool canToggle;
  final Color accentColor;

  const _CreatureCardProgressButton({
    required this.enemy,
    required this.current,
    required this.next,
    required this.canToggle,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final actionLabel =
        '${l10n.creatureCardProgressTitle}: '
        '${l10n.creatureCardProgressLabel(current)}. '
        '${l10n.creatureCardProgressLabel(next)}.';

    return Semantics(
      button: canToggle,
      label: actionLabel,
      child: InkWell(
        key: ValueKey('detail-card-progress-${enemy.id}'),
        borderRadius: BorderRadius.circular(16),
        onTap: canToggle
            ? () => GoldController.instance.setProgress(enemy, next)
            : null,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: accentColor.withValues(alpha: 0.7)),
            color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
          ),
          child: Row(
            children: [
              _CreatureCardProgressIcon(progress: current, color: accentColor),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  l10n.creatureCardProgressLabel(current),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              if (canToggle)
                Icon(
                  Icons.sync_rounded,
                  size: 18,
                  color: colorScheme.onSurfaceVariant,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CreatureCardViewer extends StatelessWidget {
  final String assetName;
  final CreatureCardProgress progress;
  final Color accentColor;

  const _CreatureCardViewer({
    required this.assetName,
    required this.progress,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final locked = progress == CreatureCardProgress.unowned;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: progress == CreatureCardProgress.gold
              ? accentColor
              : colorScheme.outlineVariant,
          width: progress == CreatureCardProgress.gold ? 2 : 1,
        ),
        boxShadow: progress == CreatureCardProgress.gold
            ? [
                BoxShadow(
                  color: accentColor.withValues(alpha: 0.18),
                  blurRadius: 18,
                  spreadRadius: 1,
                ),
              ]
            : const [],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(
          alignment: Alignment.center,
          children: [
            FallbackAssetImage.asset(
              key: ValueKey('creature-card-${progress.name}-$assetName'),
              assetName: assetName,
              fallbackAssetName: 'assets/global/Creaturecard_Proximamente.webp',
              fit: BoxFit.contain,
            ),
            if (locked)
              Positioned.fill(
                child: ColoredBox(
                  color: const Color(0xB8000000),
                  child: Center(
                    child: Icon(
                      Icons.lock_rounded,
                      size: 34,
                      color: colorScheme.onPrimary,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CreatureCardProgressIcon extends StatelessWidget {
  final CreatureCardProgress progress;
  final Color color;

  const _CreatureCardProgressIcon({
    required this.progress,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Icon(switch (progress) {
      CreatureCardProgress.unowned => Icons.radio_button_unchecked_rounded,
      CreatureCardProgress.obtained => Icons.radio_button_checked_rounded,
      CreatureCardProgress.gold => Icons.workspace_premium_rounded,
    }, color: color);
  }
}

class _InfusionSwitcher extends StatelessWidget {
  final List<CreatureInfusion> infusions;
  final int selectedIndex;
  final String languageCode;
  final Set<String> unverifiedIds;
  final ValueChanged<int> onChanged;

  const _InfusionSwitcher({
    required this.infusions,
    required this.selectedIndex,
    required this.languageCode,
    required this.unverifiedIds,
    required this.onChanged,
  });

  ({Color background, Color border, Color foreground}) _paletteFor(
    BuildContext context,
    String infusionId,
    bool selected,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final base = switch (infusionId) {
      'fresh' => const Color(0xFF4CC2FF),
      'sour' => const Color(0xFF4FB64D),
      'spicy' => const Color(0xFFD34D47),
      'salty' => const Color(0xFFD2B98C),
      _ => colorScheme.primary,
    };

    return (
      background: selected
          ? base.withValues(alpha: 0.18)
          : colorScheme.surfaceContainerHighest,
      border: selected ? base : colorScheme.outlineVariant,
      foreground: selected ? base : colorScheme.onSurface,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.infusionSelectorTitle,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: List.generate(infusions.length, (index) {
              final infusion = infusions[index];
              final selected = index == selectedIndex;
              final palette = _paletteFor(context, infusion.id, selected);
              return Padding(
                padding: EdgeInsets.only(
                  right: index == infusions.length - 1 ? 0 : 8,
                ),
                child: ChoiceChip(
                  showCheckmark: false,
                  avatar: infusion.iconAsset.isEmpty
                      ? null
                      : Image.asset(infusion.iconAsset, width: 18, height: 18),
                  label: Text(
                    infusion.name.resolve(languageCode),
                    style: TextStyle(
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: palette.foreground,
                    ),
                  ),
                  selected: selected,
                  selectedColor: palette.background,
                  backgroundColor: palette.background,
                  side: BorderSide(
                    color: palette.border,
                    width: selected ? 1.5 : 1,
                  ),
                  tooltip: unverifiedIds.contains(infusion.id)
                      ? uiText(
                          languageCode,
                          'Spawn unverified',
                          'Aparición sin verificar',
                          'Появление не проверено',
                          'Surgimento não verificado',
                        )
                      : null,
                  onSelected: unverifiedIds.contains(infusion.id)
                      ? null
                      : (_) => onChanged(index),
                ),
              );
            }),
          ),
        ),
      ],
    );
  }
}

class _KillCountSection extends StatelessWidget {
  const _KillCountSection({required this.enemyId});

  final String enemyId;

  @override
  Widget build(BuildContext context) {
    final controller = CreatureKillCountController.instance;
    final l10n = context.l10n;
    return ValueListenableBuilder<Map<String, int>>(
      valueListenable: controller.counts,
      builder: (context, _, _) {
        final count = controller.getCount(enemyId);
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                const Icon(Icons.ads_click_outlined),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.playerProfileKills,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 160),
                        child: Text(
                          '$count',
                          key: ValueKey(count),
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: l10n.killCountEdit,
                  onPressed: () => _showKillCountEditor(context, enemyId),
                  icon: const Icon(Icons.edit_outlined),
                ),
                Semantics(
                  button: true,
                  label: l10n.killCountAdd,
                  child: FilledButton(
                    key: const ValueKey('increment-kill-count'),
                    onPressed: () => controller.increment(enemyId),
                    child: const Text('+1'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

Future<void> _showKillCountEditor(BuildContext context, String enemyId) async {
  await showDialog<void>(
    context: context,
    builder: (_) => _KillCountEditor(enemyId: enemyId),
  );
}

class _KillCountEditor extends StatefulWidget {
  const _KillCountEditor({required this.enemyId});

  final String enemyId;

  @override
  State<_KillCountEditor> createState() => _KillCountEditorState();
}

class _KillCountEditorState extends State<_KillCountEditor> {
  late final TextEditingController _textController;
  String? _error;

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController(
      text: CreatureKillCountController.instance
          .getCount(widget.enemyId)
          .toString(),
    );
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  Future<void> _set(int value) async {
    await CreatureKillCountController.instance.setCount(widget.enemyId, value);
    if (mounted) {
      setState(() {
        _textController.text = CreatureKillCountController.instance
            .getCount(widget.enemyId)
            .toString();
        _error = null;
      });
    }
  }

  Future<void> _save() async {
    final raw = _textController.text.replaceAll(' ', '');
    final value = int.tryParse(raw);
    if (value == null || value < 0) {
      setState(() => _error = '0-${CreatureKillCountController.maxCount}');
      return;
    }
    await _set(value);
    if (mounted) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final current = CreatureKillCountController.instance.getCount(
      widget.enemyId,
    );
    return AlertDialog(
      title: Text(l10n.killCountEdit),
      content: TextField(
        controller: _textController,
        autofocus: true,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: l10n.killCountQuantity,
          errorText: _error,
        ),
      ),
      actions: [
        TextButton(onPressed: () => _set(0), child: Text(l10n.killCountReset)),
        IconButton(
          onPressed: () => _set(current - 1),
          icon: const Icon(Icons.remove),
        ),
        IconButton(
          onPressed: () => _set(current + 1),
          icon: const Icon(Icons.add),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancelAction),
        ),
        FilledButton(onPressed: _save, child: Text(l10n.saveAction)),
      ],
    );
  }
}

class _TextSection extends StatelessWidget {
  final String title;
  final String value;

  const _TextSection({required this.title, required this.value});

  @override
  Widget build(BuildContext context) {
    final visibleValue = value.trim();
    if (visibleValue.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.black12),
          ),
          child: Text(visibleValue),
        ),
      ],
    );
  }
}

class _ExtractorAvailabilityNotice extends StatelessWidget {
  final String languageCode;

  const _ExtractorAvailabilityNotice({required this.languageCode});

  @override
  Widget build(BuildContext context) {
    final message = switch (languageCode) {
      'es' =>
        'Implementado en los datos actuales del juego; su aparición jugable aún no está confirmada.',
      'ru' =>
        'Объект присутствует в текущих данных игры, но его появление в игровом мире ещё не подтверждено.',
      _ =>
        'Implemented in the current game data; its playable encounter has not been confirmed yet.',
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline),
          const SizedBox(width: 10),
          Expanded(child: Text(message, style: const TextStyle(height: 1.35))),
        ],
      ),
    );
  }
}

class _BuggyProfileSection extends StatelessWidget {
  final BuggyProfile profile;
  final String languageCode;

  const _BuggyProfileSection({
    required this.profile,
    required this.languageCode,
  });

  @override
  Widget build(BuildContext context) {
    final title = switch (languageCode) {
      'es' => 'Datos de Buggy',
      'ru' => 'Данные багги',
      _ => 'Buggy data',
    };
    final health =
        profile.stat('tamedMaxHealth') ?? profile.stat('maxHealthRaw');
    final damage =
        profile.stat('averageDamageRaw') ??
        profile.stat('defaultBaseDamageFirstAttack');
    final stamina = profile.stat('stamina');
    final hauling = profile.stat('haulingCapacity');
    final labels = <MapEntry<String, String>>[];
    void add(String en, String es, String ru, num? value, String suffix) {
      if (value != null) {
        labels.add(
          MapEntry(switch (languageCode) {
            'es' => es,
            'ru' => ru,
            _ => en,
          }, '$value$suffix'),
        );
      }
    }

    add(
      'Tamed health',
      'Vida domesticada',
      'Здоровье прирученного',
      health,
      ' HP',
    );
    add('Base damage', 'Daño base', 'Базовый урон', damage, '');
    add('Stamina', 'Resistencia', 'Выносливость', stamina, '');
    add(
      'Hauling capacity',
      'Capacidad de carga',
      'Грузоподъёмность',
      hauling,
      '',
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.black12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ...labels.map(
                (row) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          row.key,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Text(row.value),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BulletTextSection extends StatelessWidget {
  final String title;
  final String? value;
  final List<String> items;

  const _BulletTextSection({
    required this.title,
    this.value,
    this.items = const [],
  });

  @override
  Widget build(BuildContext context) {
    final visibleValue = value?.trim();
    final hasValue = visibleValue != null && visibleValue.isNotEmpty;
    final visibleItems = items
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList(growable: false);

    if (!hasValue && visibleItems.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        if (hasValue) Text(visibleValue, style: const TextStyle(height: 1.45)),
        if (hasValue && visibleItems.isNotEmpty) const SizedBox(height: 10),
        if (visibleItems.isNotEmpty)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: visibleItems
                .map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      '\u2022 $item',
                      style: const TextStyle(height: 1.4),
                    ),
                  ),
                )
                .toList(),
          ),
      ],
    );
  }
}

class _BossPhasesSection extends StatelessWidget {
  final Enemy enemy;
  final AppLocalizations l10n;
  final String languageCode;
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  const _BossPhasesSection({
    required this.enemy,
    required this.l10n,
    required this.languageCode,
    required this.selectedIndex,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final phases = enemy.bossPhases;
    final phase = phases[selectedIndex];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.bossPhasesTitle,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: List.generate(phases.length, (index) {
              final item = phases[index];
              return Padding(
                padding: EdgeInsets.only(
                  right: index == phases.length - 1 ? 0 : 8,
                ),
                child: ChoiceChip(
                  label: Text(item.label.resolve(languageCode)),
                  selected: index == selectedIndex,
                  onSelected: (_) => onChanged(index),
                ),
              );
            }),
          ),
        ),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.black12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (phase.startsAtHealthPct != null) ...[
                Text(
                  '${l10n.phaseStartsAtLabel}: ${phase.startsAtHealthPct}%',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
              ],
              if (phase.trigger != null) ...[
                Text(
                  l10n.phaseTriggerLabel,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(phase.trigger!.resolve(languageCode)),
                const SizedBox(height: 10),
              ],
              if (phase.summary != null) ...[
                Text(
                  l10n.phaseSummaryLabel,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(phase.summary!.resolve(languageCode)),
                const SizedBox(height: 10),
              ],
              if (phase.aggressionChange != null) ...[
                Text(
                  l10n.phaseAggressionLabel,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(phase.aggressionChange!.resolve(languageCode)),
                const SizedBox(height: 10),
              ],
              if (phase.newPatterns.isNotEmpty) ...[
                Text(
                  l10n.newPatternsTitle,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                ...phase.newPatterns.map(
                  (pattern) => Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text('• ${pattern.resolve(languageCode)}'),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (phase.elementalWeaknesses.isNotEmpty) ...[
                Text(
                  l10n.elementalWeakness,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                _BonusWrap(game: enemy.game, bonuses: phase.elementalWeaknesses),
                const SizedBox(height: 10),
              ],
              if (phase.damageWeaknesses.isNotEmpty) ...[
                Text(
                  l10n.damageWeakness,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                _BonusWrap(game: enemy.game, bonuses: phase.damageWeaknesses),
                const SizedBox(height: 10),
              ],
              if (globalDamageReduction(phase.resistancesV2)
                  case final reduction?) ...[
                GlobalDamageReductionNotice(
                  bonus: reduction,
                  language: languageCode,
                  condition: phase.label.resolve(languageCode),
                  healthThreshold: phase.startsAtHealthPct,
                ),
                const SizedBox(height: 10),
              ],
              if (specificResistances(phase.resistancesV2).isNotEmpty) ...[
                Text(
                  l10n.resistancesTitle,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                _BonusWrap(
                  game: enemy.game,
                  bonuses: specificResistances(phase.resistancesV2),
                  dim: true,
                ),
                const SizedBox(height: 10),
              ],
              if (phase.inflictsEffects.isNotEmpty ||
                  phase.specialTraits.isNotEmpty) ...[
                _InflictsTraitsSection(
                  game: enemy.game,
                  inflictsEffects: phase.inflictsEffects,
                  inflicts: const [],
                  traits: phase.specialTraits,
                  l10n: l10n,
                  languageCode: languageCode,
                ),
                const SizedBox(height: 10),
              ],
              if (phase.abilities.isNotEmpty) ...[
                _AbilitiesSection(
                  abilities: phase.abilities,
                  l10n: l10n,
                  languageCode: languageCode,
                  embedded: true,
                ),
              ] else if (phase.attacks.isNotEmpty) ...[
                _AttackListSection(attacks: phase.attacks, embedded: true),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _RewardUnlocksSection extends StatelessWidget {
  final List<RewardUnlockInfo> rewards;
  final String title;
  final String languageCode;

  const _RewardUnlocksSection({
    required this.rewards,
    required this.title,
    required this.languageCode,
  });

  @override
  Widget build(BuildContext context) {
    if (rewards.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.black12),
          ),
          child: Column(
            children: rewards
                .map(
                  (reward) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        IconBadge.asset(
                          assetName: UiMapper.rewardIcon(reward.id),
                          size: 28,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                reward.name.resolve(languageCode),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (reward.detail != null) ...[
                                const SizedBox(height: 2),
                                Text(reward.detail!.resolve(languageCode)),
                              ],
                            ],
                          ),
                        ),
                        if (reward.amount != null)
                          Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: Text(
                              'x${reward.amount}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                )
                .toList(),
          ),
        ),
      ],
    );
  }
}

class _CreatureAppearanceSection extends StatelessWidget {
  const _CreatureAppearanceSection({
    required this.enemy,
    required this.languageCode,
  });

  final Enemy enemy;
  final String languageCode;

  String _t(String en, String es, String ru) => PtBrOverlay.surfacePresentation(
    'lib/screens/enemy_detail_screen.dart',
    languageCode,
    en,
    switch (languageCode) {
      'es' => es,
      'ru' => ru,
      _ => en,
    },
  );

  @override
  Widget build(BuildContext context) {
    final surface = enemy.locations
        .where((location) => location.layer == MapLayer.surface)
        .length;
    final abyss = enemy.locations.length - surface;
    final hasStoryRoute = enemy.locations.any(
      (location) => location.type == 'story_locked',
    );
    final isOgrr =
        enemy.collectionGroup == 'ogrr' ||
        (enemy.technicalId ?? '').toLowerCase().contains('ogre');
    final eventOnly =
        enemy.game != 'g1' &&
        enemy.id != GarterSnakeRouteRepository.targetId &&
        enemy.locations.isEmpty &&
        enemy.eventAppearances.isNotEmpty;
    final isGroundedTwo = enemy.game == 'g2';
    final canOpenMap = canOpenCreatureMap(enemy);
    final environments = _visibleLocalizedValues(
      enemy.environments,
      languageCode,
    );
    final respawn =
        const {
          'summoned_boss',
          'fixed_encounter',
          'event_only',
          'no_natural_spawn',
        }.contains(enemy.appearanceType)
        ? null
        : _visibleText(enemy.respawnInfo, languageCode);
    final appearanceCondition = _visibleText(
      enemy.appearanceCondition,
      languageCode,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _t('Appearance', 'Aparición', 'Появление'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (enemy.game != 'g1') Text(
              '${_t('Appearance', 'Aparición', 'Появление')}: ${enemy.id == GarterSnakeRouteRepository.targetId
                  ? CreatureDetailPresentation.patrol(languageCode)
                  : isKoiEncounter(enemy.id)
                  ? uiText(languageCode, 'Encounter area', 'Zona de encuentro', 'Область встречи', 'Área de encontro')
                  : enemy.id == 'g2_crow'
                  ? uiText(languageCode, 'Perch locations', 'Ubicaciones de perchas', 'Места посадки', 'Locais de pouso')
                  : _appearanceTypeLabel(enemy.appearanceType)}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            if (environments.isNotEmpty) ...[
              const SizedBox(height: 8),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                initiallyExpanded: false,
                title: Text(
                  _t('Environment names', 'Nombres de zonas', 'Названия зон'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: environments
                          .map((value) => Chip(label: Text(value)))
                          .toList(),
                    ),
                  ),
                ],
              ),
            ],
            if (respawn != null) ...[
              const SizedBox(height: 8),
              Text('${_t('Respawn', 'Reaparición', 'Возрождение')}: $respawn'),
            ],
            if (enemy.appearanceType == 'summoned_boss')
              Text(
                _t(
                  'Requires summoning to start the encounter.',
                  'Requiere invocación para iniciar el encuentro.',
                  'Для начала встречи требуется призыв.',
                ),
              ),
            if (eventOnly)
              Text(
                _t(
                  'Event appearance. This creature has no natural map marker.',
                  'Aparición por evento. Esta criatura no tiene marcador natural.',
                  'Появление в событии. У существа нет естественной метки на карте.',
                ),
              ),
            if (isOgrr && enemy.locations.isNotEmpty)
              Text(
                appearanceCondition ??
                    _t(
                      'OGRR creatures can be released from the scarecrow laboratory. Afterwards they may appear in different areas, mainly at night.',
                      'Los OGRR pueden liberarse desde el laboratorio del espantapájaros. Después de hacerlo pueden aparecer en distintas zonas, principalmente durante la noche.',
                      'Существ OGRR можно освободить из лаборатории у пугала. После этого они могут появляться в разных местах, преимущественно ночью.',
                    ),
              ),
            if (!eventOnly && !isOgrr && (surface > 0 || abyss > 0))
              Text(
                [
                  if (surface > 0) '${uiText(languageCode, 'Surface', 'Superficie', 'Поверхность', 'Superfície')}: $surface',
                  if (abyss > 0) '${uiText(languageCode, 'Abyss', 'Abismo', 'Бездна', 'Abismo')}: $abyss',
                ].join(' · '),
              ),
            if (hasStoryRoute)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _t(
                    'Locked by story progress.',
                    'Bloqueado por progreso de historia.',
                    'Заблокировано прогрессом сюжета.',
                  ),
                ),
              ),
            if (abyss > 0)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _t(
                    'Diving equipment required.',
                    'Traje de buceo requerido.',
                    'Требуется водолазное снаряжение.',
                  ),
                ),
              ),
            if (isGroundedTwo && eventOnly) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => _openMixr(context),
                icon: const Icon(Icons.shield),
                label: Text(_t('View MIX.R', 'Ver MIX.R', 'Показать MIX.R')),
              ),
            ],
            if (enemy.game == 'g1' &&
                const {
                  'g1_mixr_defenses',
                  'g1_javamatic_cable_defense',
                }.contains(enemy.id))
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => DefenseDetailScreen(defenseId: enemy.id),
                  ),
                ),
                icon: const Icon(Icons.shield_outlined),
                label: Text(
                  uiText(
                    languageCode,
                    'View defenses',
                    'Ver defensas',
                    'Показать оборону',
                    'Ver defesas',
                  ),
                ),
              ),
            if (enemy.game == 'g1' &&
                enemy.entryKind == CatalogEntryKind.creature)
              _G1CreatureLocations(enemy: enemy),
            if (canOpenMap) ...[
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: () {
                  if (eventOnly) {
                    MapNavigation.open(
                      context,
                      MapOpenRequest(
                        target: MapTarget(
                          MapTargetType.defense,
                          enemy.eventAppearances.first,
                        ),
                        filter: MapFilter(
                          type: MapTargetType.defense,
                          targetId: enemy.eventAppearances.first,
                        ),
                        focus: const MapFocus(),
                      ),
                    );
                    return;
                  }
                  MapNavigation.open(
                    context,
                    MapOpenRequest(
                      target: MapTarget(MapTargetType.creature, enemy.id),
                      filter: MapFilter(
                        type: MapTargetType.creature,
                        targetId: enemy.id,
                        markerId: enemy.id == 'g2_ogre_diving_bell_spider'
                            ? 'spawn_irgo_diving_bell_static'
                            : null,
                      ),
                      focus: MapFocus(
                        preferredLayer:
                            enemy.id == GarterSnakeRouteRepository.targetId ||
                                enemy.id == 'g2_crow'
                            ? MapLayer.surface
                            : enemy.locations.first.layer,
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.map),
                label: Text(
                  isKoiEncounter(enemy.id) || enemy.id == 'g2_crow'
                      ? uiText(
                          languageCode,
                          'Open encounter map',
                          'Abrir mapa de encuentros',
                          'Открыть карту встреч',
                          'Abrir mapa de encontros',
                        )
                      : _t('Open map', 'Abrir mapa', 'Открыть карту'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _appearanceTypeLabel(String value) => switch (value) {
    'natural' => _t('Natural', 'Natural', 'Естественное'),
    'fixed_encounter' => _t(
      'Fixed encounter',
      'Encuentro fijo',
      'Фиксированная встреча',
    ),
    'summoned_boss' => _t(
      'Summoned boss',
      'Jefe por invocación',
      'Призываемый босс',
    ),
    'event_only' => _t('Event only', 'Aparición por evento', 'Только событие'),
    'ogrr_released' => 'OGRR',
    'story_related' => _t(
      'Story-related',
      'Relacionado con historia',
      'Сюжетное',
    ),
    'no_natural_spawn' => _t(
      'No natural spawn',
      'Sin aparición natural',
      'Нет естественного появления',
    ),
    _ => _t('Conditional', 'Condicional', 'Условное'),
  };

  Future<void> _openMixr(BuildContext context) async {
    final eventId = enemy.eventAppearances.first;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DefenseDetailScreen(
          defenseId: 'g2_mixr_defenses',
          initialVariantId: eventId,
        ),
      ),
    );
  }
}

class _G1CreatureLocations extends StatelessWidget {
  const _G1CreatureLocations({required this.enemy});
  final Enemy enemy;
  static final _data = Future.wait<Object>([
    G1EncounterRepository.load(),
    DefenseRepository.loadG1(),
  ]);

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    return FutureBuilder<List<Object>>(
      future: _data,
      builder: (context, snapshot) {
        if (!snapshot.hasData) return const SizedBox.shrink();
        final encounters = snapshot.data![0] as G1EncounterData;
        final defenses = snapshot.data![1] as DefenseDetail;
        final natural = encounters.markers.where(
          (r) => r.targetId == enemy.id,
        ).toList();
        final eventContexts = encounters.eventMarkers.where(
          (r) => r.targetId == enemy.id,
        ).toList();
        final centers = natural.where((r) => r.type == 'encounter');
        final unconditional = centers.where((r) => !r.conditional).length;
        final conditional = centers.length - unconditional;
        final events = defenses.variants.where(
          (v) => v.groups.any(
            (g) => g.creatures.any((r) => r.publicId == enemy.id),
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (unconditional > 0)
              Text('${uiText(lang, 'Unconditional encounter centers', 'Centros de encuentro sin condiciones', 'Центры встреч без условий', 'Centros de encontro sem condições')} · $unconditional'),
            if (conditional > 0)
              Text('${uiText(lang, 'Conditional encounter centers', 'Centros de encuentro condicionados', 'Центры встреч с условиями', 'Centros de encontro condicionais')} · $conditional'),
            if (natural.any((r) => r.type == 'static_bird_perch'))
              Text('${uiText(lang, 'Perch locations', 'Ubicaciones de perchas', 'Места посадки', 'Locais de pouso')} · ${natural.where((r) => r.type == 'static_bird_perch').length}'),
            if (natural.any((r) => r.type == 'static_interactable_queen_lair'))
              Text('${uiText(lang, 'Queen lairs', 'Guaridas de reinas', 'Логова маток', 'Covas de rainhas')} · ${natural.where((r) => r.type == 'static_interactable_queen_lair').length}'),
            if (natural.isNotEmpty)
              FilledButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => G1MapScreen(initialCreatureId: enemy.id),
                  ),
                ),
                icon: const Icon(Icons.map),
                label: Text(
                  uiText(
                    lang,
                    'Open encounter map',
                    'Abrir mapa de encuentros',
                    'Открыть карту встреч',
                    'Abrir mapa de encontros',
                  ),
                ),
              ),
            if (eventContexts.isNotEmpty)
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => G1MapScreen(
                      initialCreatureId: enemy.id,
                      eventContextsOnly: true,
                    ),
                  ),
                ),
                icon: const Icon(Icons.event_outlined),
                label: Text(uiText(lang, 'View event contexts', 'Ver contextos de evento',
                  'Посмотреть контексты событий', 'Ver contextos de evento')),
              ),
            for (final event in events)
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => DefenseDetailScreen(
                      defenseId: event.id,
                    ),
                  ),
                ),
                icon: const Icon(Icons.shield_outlined),
                label: Text(event.name.resolve(lang)),
              ),
          ],
        );
      },
    );
  }
}

class _CombatStatsSection extends StatelessWidget {
  final CombatStats stats;
  final int? fallbackHealth;
  final AppLocalizations l10n;
  final String languageCode;
  final bool showHealth;
  final bool showStun;

  const _CombatStatsSection({
    required this.stats,
    required this.fallbackHealth,
    required this.l10n,
    required this.languageCode,
    required this.showHealth,
    required this.showStun,
  });

  @override
  Widget build(BuildContext context) {
    final rows = <MapEntry<String, String>>[];
    final healthValue = stats.health ?? fallbackHealth;
    if (showHealth && healthValue != null) {
      rows.add(MapEntry(l10n.healthTitle, '$healthValue HP'));
    }
    if (showStun && stats.stunThreshold != null) {
      rows.add(MapEntry(l10n.stunThresholdLabel, '${stats.stunThreshold}'));
    }
    if (showStun && stats.stunCooldownSeconds != null) {
      rows.add(
        MapEntry(
          l10n.stunCooldownLabel,
          '${stats.stunCooldownSeconds} ${l10n.secondsShortLabel}',
        ),
      );
    }
    if (stats.attackDamageSummary != null) {
      final attackDamage = _visibleText(
        stats.attackDamageSummary,
        languageCode,
      );
      if (attackDamage != null) {
        rows.add(MapEntry(l10n.attackDamageLabel,
          CreatureDetailPresentation.attackSummary(attackDamage, languageCode)));
      }
    }
    if (rows.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.statsTitle,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.black12),
          ),
          child: Column(
            children: rows
                .map(
                  (row) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 132,
                          child: Text(
                            row.key,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(child: Text(row.value)),
                      ],
                    ),
                  ),
                )
                .toList(),
          ),
        ),
      ],
    );
  }
}

class CreatureLootSection extends StatelessWidget {
  const CreatureLootSection({
    super.key,
    required this.creatureId,
    required this.game,
    required this.loot,
    required this.advancedLoot,
    required this.transformations,
    required this.l10n,
    required this.languageCode,
    this.embedded = false,
  });

  final String creatureId, game, languageCode;
  final List<LootEntry> loot;
  final List<AdvancedLootEntry> advancedLoot;
  final List<LootTransformationInfo> transformations;
  final AppLocalizations l10n;
  final bool embedded;

  String t(String en, String es, String ru, String pt) =>
      uiText(languageCode, en, es, ru, pt);

  String? _nativeId(
    NativeItemData items,
    String? english,
    Set<String> nativeIds,
  ) => english == null
      ? null
      : items.lootIdForCreature(game, creatureId, english, nativeIds);

  @override
  Widget build(BuildContext context) {
    final data = NativeLootRepository.cached;
    final items = NativeItemRepository.cached;
    if (data != null && items != null && ProgressionRepository.cached != null) {
      return _content(context, data, items, ProgressionRepository.cached);
    }
    return FutureBuilder<(NativeLootData, NativeItemData, ProgressionData)>(
      future: _lootFuture,
      builder: (context, snapshot) => _content(context, snapshot.data?.$1, snapshot.data?.$2, snapshot.data?.$3),
    );
  }

  Widget _content(BuildContext context, NativeLootData? data, NativeItemData? items, ProgressionData? progression) {
      final profiles = data?.profiles(game, creatureId) ?? const <Map>[];
      final rows = [
        for (final profile in profiles)
          for (final row in (profile['rows'] as List).cast<Map>()) row,
      ];
      final nativeIds = {for (final row in rows) row['id'] as String};
      final presentedIds = <String>{};
      final extraProgression = <String, List<Map>>{};
      if (game == 'g1' && progression != null) {
        for (final row in progression.loot(creatureId)) {
          if (rows.any((native) =>
              native['id'] == row['itemId'] &&
              native['minNg'] == row['minNgPlus'] &&
              native['maxNg'] == row['maxNgPlusRaw'] &&
              native['chance'] == row['dropChanceRaw'])) {
            continue;
          }
          extraProgression.putIfAbsent(row['itemId'] as String, () => []).add(row);
        }
      }
      Map? represented(String? english) {
        if (items == null) return null;
        final id = _nativeId(items, english, nativeIds);
        if (id == null || !rows.any((row) => row['id'] == id)) return null;
        return items.item(game, id);
      }
      bool representedEntry(LootEntry entry) {
        final id = items == null ? null : _nativeId(items, entry.item.en, nativeIds);
        if (id == null) return false;
        final matching = rows.where((row) => row['id'] == id);
        return switch (entry.section) {
          'loot' => matching.isNotEmpty,
          'rare' => matching.any((row) =>
              row['chance'] is num && (row['chance'] as num) < 1),
          'ng_plus' => matching.any((row) => (row['minNg'] as num? ?? 0) > 0) ||
              (game == 'g1' && progression != null &&
               progression.loot(creatureId).any((row) => row['itemId'] == id)),
          'passive' => matching.isNotEmpty,
          _ => false,
        };
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!embedded)
            Text(
              l10n.lootTitle,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          for (var i = 0; i < profiles.length; i++) ...[
            if (profiles.length > 1)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  profiles[i]['wave'] == true
                      ? t(
                          'Wave profile',
                          'Perfil de oleada',
                          'Профиль волны',
                          'Perfil de onda',
                        )
                      : '${t('Encounter profile', 'Perfil de encuentro', 'Профиль встречи', 'Perfil de encontro')} ${i + 1}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            for (final group in _groupRows(profiles[i]).entries)
              _nativeGroup(
                context, group.key, group.value, items!, nativeIds,
                profiles, presentedIds.add(group.key),
              ),
          ],
          if (progression != null)
            for (final group in extraProgression.entries)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        NativeItemLabel(game: game, language: languageCode,
                          itemId: group.key,
                          fallback: progression.name(group.key, languageCode)),
                        for (final row in group.value) ...[
                          Text(ngMinimum(languageCode, row['minNgPlus'])),
                          if (row['dropChanceRaw'] is num)
                            _chance((row['dropChanceRaw'] as num).toDouble()),
                        ],
                      ],
                    ),
                  ),
                ),
          for (final entry in loot)
            if (!representedEntry(entry) &&
                !(entry.section == 'loot' && entry.notes == null &&
                    items != null && _nativeId(items, entry.item.en, nativeIds) != null &&
                    advancedLoot.any((a) =>
                        _nativeId(items, a.item.en, nativeIds) == _nativeId(items, entry.item.en, nativeIds))))
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _LootItemLabel(
                      label: localizedLootName(entry.item, languageCode),
                      english: entry.item.en,
                      game: game,
                      language: languageCode,
                    ),
                    Text(l10n.lootSectionLabel(entry.section)),
                    Text(
                      '${t('Quantity', 'Cantidad', 'Количество', 'Quantidade')} · ${entry.minCount == entry.maxCount ? entry.minCount : '${entry.minCount}–${entry.maxCount}'}',
                    ),
                    if (entry.notes != null)
                      Text(entry.notes!.resolve(languageCode)),
                  ],
                ),
              ),
          for (final entry in advancedLoot)
            if (represented(entry.item.en) == null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _LootItemLabel(
                      label: localizedLootName(entry.item, languageCode),
                      english: entry.item.en,
                      game: game,
                      language: languageCode,
                    ),
                    Text(
                      '${t('Quantity', 'Cantidad', 'Количество', 'Quantidade')} · ${entry.countLabel}',
                    ),
                    _chance(entry.chancePct / 100),
                    Text(
                      '${t('Rolls', 'Tiradas', 'Броски', 'Rolagens')} · ${entry.rollCount}',
                    ),
                    if (entry.notes != null)
                      Text(entry.notes!.resolve(languageCode)),
                  ],
                ),
              ),
          if (transformations.isNotEmpty) ...[
            Text(
              l10n.lootTransformationsTitle,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            for (final entry in transformations)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final effect in entry.effects)
                      IconBadge.asset(
                        assetName: UiMapper.effectIcon(effect),
                        size: 22,
                      ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(entry.description.resolve(languageCode)),
                    ),
                  ],
                ),
              ),
          ],
        ],
      );
  }

  static final Future<(NativeLootData, NativeItemData, ProgressionData)> _lootFuture = _loadLoot();

  static Future<(NativeLootData, NativeItemData, ProgressionData)> _loadLoot() async {
    final data = await Future.wait<Object>([
      NativeLootRepository.load(),
      NativeItemRepository.load(),
      ProgressionRepository.load(),
    ]);
    return (data[0] as NativeLootData, data[1] as NativeItemData, data[2] as ProgressionData);
  }

  bool _matchesAdvanced(
    AdvancedLootEntry entry,
    List<Map> rows,
    NativeItemData? items,
    Set<String> nativeIds,
  ) {
    if (items == null) return false;
    final id = _nativeId(items, entry.item.en, nativeIds);
    if (id == null) return false;
    final minimum = _legacyNgMinimum(entry.notes);
    if (_hasNgNote(entry.notes) && minimum == null) {
      // A variant or other qualification cannot be inferred from the NG+ tier.
      return false;
    }
    if (minimum != null) {
      final candidates = rows.where((row) =>
          row['id'] == id &&
          _matchesQuantity(row['quantity'], entry.countLabel) &&
          row['chance'] is num &&
          (((row['chance'] as num) * 100) - entry.chancePct).abs() < 0.00001 &&
          row['minNg'] == minimum && row['maxNg'] == -1 &&
          row['source'] == 'SpawnOnInteract' &&
          row['location'] == 'ELootLocationType::Inventory' &&
          row['conditional'] == false && row['decay'] == false &&
          row['conditionKey'] == null);
      final editorialRolls = advancedLoot.where((other) =>
          _nativeId(items, other.item.en, nativeIds) == id &&
          other.countLabel == entry.countLabel &&
          other.chancePct == entry.chancePct &&
          _legacyNgMinimum(other.notes) == minimum)
          .fold<int>(0, (count, other) => count + other.rollCount);
      // Do not combine rolls with different native conditions to establish
      // equivalence. The native card still displays each condition separately.
      return candidates.any((row) => candidates.where((other) =>
          const ['source', 'location', 'minNg', 'maxNg', 'conditional',
            'decay', 'ignoreLuck', 'stealable', 'conditionKey']
              .every((key) => row[key] == other[key]))
          .fold<int>(0, (count, other) => count + (other['rolls'] as int))
              >= editorialRolls);
    }
    // A legacy table can list several rolls with the same quantity and
    // chance. Count coverage within one profile, while the native cards
    // continue to display rows with different conditions separately.
    final nativeRolls = rows.where((row) {
      return row['id'] == id &&
          _matchesQuantity(row['quantity'], entry.countLabel) &&
          row['chance'] is num &&
          (((row['chance'] as num) * 100) - entry.chancePct).abs() < 0.00001 &&
          row['minNg'] == 0 &&
          (row['maxNg'] as num? ?? -1) < 0;
    }).fold<int>(0, (count, row) => count + (row['rolls'] as int));
    final editorialRolls = advancedLoot
        .where((other) => _nativeId(items, other.item.en, nativeIds) == id &&
            other.countLabel == entry.countLabel &&
            other.chancePct == entry.chancePct &&
            !_hasNgNote(other.notes))
        .fold<int>(0, (count, other) => count + other.rollCount);
    return nativeRolls >= editorialRolls;
  }

  bool _hasNgNote(LocalizedText? notes) => game == 'g1' &&
      notes != null &&
      [notes.en, notes.es, notes.ru, notes.ptBr]
          .whereType<String>().any((note) => note.contains('NG+'));

  int? _legacyNgMinimum(LocalizedText? notes) {
    if (game != 'g1' || notes == null) return null;
    final values = [notes.en, notes.es, notes.ru, notes.ptBr].whereType<String>();
    final pattern = RegExp(
      r'^(?:NG\+([0-9]+)? only|(?:Solo|Только|Apenas|Somente) NG\+([0-9]+)?)$',
    );
    int? minimum;
    for (final value in values) {
      final match = pattern.firstMatch(value);
      if (match == null) return null;
      final parsed = int.tryParse(match.group(1) ?? match.group(2) ?? '1');
      if (parsed == null || parsed < 1 || (minimum != null && minimum != parsed)) {
        return null;
      }
      minimum = parsed;
    }
    return minimum;
  }

  bool _matchesQuantity(Object? quantity, String label) {
    // G1 editorial tables prefix single quantities with x. Ranges and
    // unrecognised labels remain separate from native scalar quantities.
    final match = RegExp(r'^x?([0-9]+)$').firstMatch(label);
    return match != null && quantity is num &&
        quantity == int.tryParse(match.group(1)!);
  }

  Map<String, List<Map>> _groupRows(Map profile) {
    final groups = <String, List<Map>>{};
    for (final row in (profile['rows'] as List).cast<Map>()) {
      final group = groups.putIfAbsent(row['id'] as String, () => []);
      final existing = group.where((other) => const [
        'quantity', 'chance', 'source', 'minNg', 'maxNg', 'conditional',
        'decay', 'ignoreLuck', 'stealable', 'location', 'conditionKey',
      ].every((key) => other[key] == row[key])).firstOrNull;
      if (existing == null) {
        group.add(Map.of(row));
      } else {
        existing['rolls'] = (existing['rolls'] as int) + (row['rolls'] as int);
      }
    }
    return groups;
  }

  Widget _chance(double chance) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        '${t('Chance per roll', 'Probabilidad por tirada', 'Шанс за бросок', 'Chance por rolagem')} · ${(chance * 100).toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')}%',
      ),
      LinearProgressIndicator(
        value: chance.clamp(0.0, 1.0),
        minHeight: 8,
        borderRadius: BorderRadius.circular(999),
      ),
    ],
  );

  Widget _nativeGroup(
    BuildContext context,
    String id,
    List<Map> rows,
    NativeItemData items,
    Set<String> nativeIds,
    List<Map> profiles,
    bool includeEditorial,
  ) {
    final item = items.item(game, id)!;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            NativeItemLabel(
              game: game,
              language: languageCode,
              itemId: id,
              fallback: items.name(item, languageCode) ??
                  _editorialName(items, id, nativeIds) ?? (item['names'] as Map)['en'] as String,
              size: 36,
            ),
            for (final entry in loot)
              if (_nativeId(items, entry.item.en, nativeIds) == id &&
                  (entry.section == 'passive' ||
                   (entry.section == 'rare' && rows.any((r) => (r['chance'] as num? ?? 1) < 1)) ||
                   (entry.section == 'ng_plus' && rows.any((r) => (r['minNg'] as num? ?? 0) > 0)) ||
                   entry.section == 'loot')) ...[
                if (entry.section == 'passive')
                  Text(l10n.lootSectionLabel(entry.section)),
                if (entry.section == 'passive' && entry.maxCount > 0)
                  Text('${t('Quantity', 'Cantidad', 'Количество', 'Quantidade')} · ${entry.minCount == entry.maxCount ? entry.minCount : '${entry.minCount}–${entry.maxCount}'}'),
                if (entry.notes != null) Text(entry.notes!.resolve(languageCode)),
              ],
            for (final note in {
              for (final entry in advancedLoot)
                if (entry.notes != null && _legacyNgMinimum(entry.notes) == null &&
                    _matchesAdvanced(entry, rows, items, nativeIds))
                  entry.notes!.resolve(languageCode),
            })
              Text(note),
            for (final row in rows) ...[
              const SizedBox(height: 10),
              Text(
                '${t('Quantity per roll', 'Cantidad por tirada', 'Количество за бросок', 'Quantidade por rolagem')} · ${row['quantity']}',
              ),
              Text(
                '${t('Rolls', 'Tiradas', 'Броски', 'Rolagens')} · ${row['rolls']}',
              ),
              if (row['chance'] is num)
                _chance((row['chance'] as num).toDouble()),
              Text(_source(row['source'] as String)),
              if ((row['minNg'] as num? ?? 0) > 0)
                Text(
                  'NG+ · ${t('Minimum', 'Mínimo', 'Минимум', 'Mínimo')} ${row['minNg']}',
                ),
              if ((row['maxNg'] as num? ?? -1) >= 0)
                Text(
                  'NG+ · ${t('Maximum', 'Máximo', 'Максимум', 'Máximo')} ${row['maxNg']}',
                ),
              if (row['conditional'] == true)
                Text(
                  t(
                    'Additional conditions apply',
                    'Se aplican condiciones adicionales',
                    'Есть дополнительные условия',
                    'Há condições adicionais',
                  ),
                ),
              if (row['decay'] == true)
                Text(
                  t(
                    'On decay',
                    'Al descomponerse',
                    'При разложении',
                    'Ao se decompor',
                  ),
                ),
              if (row['ignoreLuck'] == true)
                Text(
                  t(
                    'Unaffected by luck',
                    'Sin modificadores de suerte',
                    'Не зависит от удачи',
                    'Sem modificadores de sorte',
                  ),
                ),
            ],
            if (includeEditorial)
              for (final entry in advancedLoot)
                if (_nativeId(items, entry.item.en, nativeIds) == id &&
                    !profiles.any((profile) => _matchesAdvanced(
                      entry, (profile['rows'] as List).cast<Map>(), items, nativeIds,
                    ))) ...[
                  const SizedBox(height: 10),
                  Text(t(
                    'Additional catalog entry',
                    'Entrada adicional del catálogo',
                    'Дополнительная запись каталога',
                    'Entrada adicional do catálogo',
                  )),
                  Text(
                    '${t('Quantity', 'Cantidad', 'Количество', 'Quantidade')} · ${entry.countLabel}',
                  ),
                  _chance(entry.chancePct / 100),
                  Text(
                    '${t('Rolls', 'Tiradas', 'Броски', 'Rolagens')} · ${entry.rollCount}',
                  ),
                  if (entry.notes != null)
                    Text(entry.notes!.resolve(languageCode)),
                ],
          ],
        ),
      ),
    );
  }

  String? _editorialName(NativeItemData items, String id, Set<String> nativeIds) {
    String? translated(LocalizedText item) {
      final label = localizedLootName(item, languageCode);
      return languageCode != 'en' && label == item.en ? null : label;
    }
    for (final entry in loot) {
      if (_nativeId(items, entry.item.en, nativeIds) == id) {
        final label = translated(entry.item);
        if (label != null) return label;
      }
    }
    for (final entry in advancedLoot) {
      if (_nativeId(items, entry.item.en, nativeIds) == id) {
        final label = translated(entry.item);
        if (label != null) return label;
      }
    }
    return null;
  }

  String _source(String source) => switch (source) {
    'SpawnOnHit' => t('On hit', 'Al golpear', 'При попадании', 'Ao atingir'),
    'SpawnOnDeath' => t('On death', 'Al morir', 'При смерти', 'Ao morrer'),
    'SpawnOnInteract' => t(
      'On interaction',
      'Al interactuar',
      'При взаимодействии',
      'Ao interagir',
    ),
    _ => t(
      'Source unavailable',
      'Origen no disponible',
      'Источник неизвестен',
      'Origem indisponível',
    ),
  };
}

class _LootItemLabel extends StatelessWidget {
  const _LootItemLabel({
    required this.label,
    required this.english,
    required this.game,
    required this.language,
  });

  final String label, game, language;
  final String? english;

  @override
  Widget build(BuildContext context) {
    final isRawScience = UiMapper.isRawScienceLabel(label);
    if (!isRawScience) return Text(label);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isRawScience) ...[
          Image.asset(
            UiMapper.rewardIcon('raw_science'),
            key: const ValueKey('raw-science-loot-icon'),
            width: 24,
            height: 24,
            fit: BoxFit.contain,
          ),
          const SizedBox(width: 8),
        ],
        Flexible(child: Text(label)),
      ],
    );
  }
}

class _InflictsTraitsSection extends StatelessWidget {
  final String game;
  final List<String> inflictsEffects;
  final List<LocalizedText> inflicts;
  final List<LocalizedText> traits;
  final AppLocalizations l10n;
  final String languageCode;

  const _InflictsTraitsSection({
    required this.game,
    required this.inflictsEffects,
    required this.inflicts,
    required this.traits,
    required this.l10n,
    required this.languageCode,
  });

  @override
  Widget build(BuildContext context) {
    final values = [
      ...inflicts.map((item) => item.resolve(languageCode)),
      ...traits.map((item) => item.resolve(languageCode)),
    ].map((item) => item.trim()).where((item) => item.isNotEmpty).toList();
    if (inflictsEffects.isEmpty && values.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.inflictsTraitsTitle,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        if (inflictsEffects.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: inflictsEffects
                .map(
                  (effectId) => InkWell(
                    key: ValueKey('inflicts-effect-$effectId'),
                    borderRadius: BorderRadius.circular(999),
                    onTap: () =>
                        showEffectInfoSheet(context, effectId: effectId, initialGame: game),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: Colors.black12),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconBadge.asset(
                            assetName: UiMapper.effectIcon(effectId),
                            size: 22,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              effectCatalogEntryById(
                                    effectId,
                                  )?.nameFor(languageCode) ??
                                  canonicalEffectId(effectId),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
          if (values.isNotEmpty) const SizedBox(height: 10),
        ],
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: values
              .map(
                (value) => Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: Colors.black12),
                  ),
                  child: Text(value),
                ),
              )
              .toList(),
        ),
      ],
    );
  }
}

class _AbilitiesSection extends StatelessWidget {
  final List<AbilityInfo> abilities;
  final AppLocalizations l10n;
  final String languageCode;
  final bool embedded;

  const _AbilitiesSection({
    required this.abilities,
    required this.l10n,
    required this.languageCode,
    this.embedded = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!embedded) ...[
          Text(
            l10n.abilitiesTitle,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
        ],
        ...abilities.map(
          (ability) => Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.black12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ability.name.resolve(languageCode),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _AbilityFlagChip(
                      label: l10n.blockableLabel,
                      value: ability.blockable,
                      l10n: l10n,
                    ),
                    _AbilityFlagChip(
                      label: l10n.breaksGuardLabel,
                      value: ability.breaksGuard,
                      l10n: l10n,
                    ),
                    _AbilityFlagChip(
                      label: l10n.staggersLabel,
                      value: ability.staggers,
                      l10n: l10n,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(ability.description.resolve(languageCode)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _AttackListSection extends StatelessWidget {
  final List<EnemyAttack> attacks;
  final bool embedded;
  final String? enemyId;
  final String? g2EnemyId;

  const _AttackListSection({
    required this.attacks,
    this.embedded = false,
    this.enemyId,
    this.g2EnemyId,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!embedded) ...[
          Text(
            context.l10n.attacksTitle,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
        ],
        ...attacks.map(
          (attack) => _AttackTile(
            attack: attack,
            enemyId: enemyId,
            g2EnemyId: g2EnemyId,
          ),
        ),
      ],
    );
  }
}

class _CollapsibleCardSection extends StatelessWidget {
  final String title;
  final Widget child;

  const _CollapsibleCardSection({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.black12),
      ),
      child: ExpansionTile(
        key: PageStorageKey('expand-$title'),
        tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        initiallyExpanded: false,
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        children: [child],
      ),
    );
  }
}

class _AbilityFlagChip extends StatelessWidget {
  final String label;
  final bool? value;
  final AppLocalizations l10n;

  const _AbilityFlagChip({
    required this.label,
    required this.value,
    required this.l10n,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.black12),
      ),
      child: Text('$label: ${l10n.boolLabel(value)}'),
    );
  }
}

class _HealthBar extends StatelessWidget {
  final HealthInfo? health;
  final HealthDisplayMode displayMode;

  const _HealthBar({required this.health, required this.displayMode});

  Color _ratingColor(int rating) {
    switch (rating) {
      case 1:
        return Colors.red;
      case 2:
        return Colors.orange;
      case 3:
        return Colors.yellow;
      case 4:
        return Colors.purple;
      case 5:
        return Colors.deepPurple;
      default:
        return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentHealth = health;
    if (displayMode == HealthDisplayMode.invulnerable &&
        currentHealth == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.healthTitle,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.black12),
            ),
            child: Text(
              context.l10n.notApplicableHealthLabel,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      );
    }

    if (currentHealth == null) {
      return const SizedBox.shrink();
    }

    final healthInfo = currentHealth;
    final rating = HealthInfo.visualRating(
      fallbackRating: healthInfo.rating,
      value: healthInfo.value,
    );
    final fillColor = _ratingColor(rating);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.healthTitle,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Row(
          children: List.generate(5, (index) {
            final filled = index < rating;
            return Expanded(
              child: Container(
                height: 10,
                margin: EdgeInsets.only(right: index == 4 ? 0 : 6),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  color: filled ? fillColor : Colors.black12,
                ),
              ),
            );
          }),
        ),
        if (healthInfo.value != null) ...[
          const SizedBox(height: 6),
          Text(
            '${healthInfo.value} HP',
            style: TextStyle(color: Theme.of(context).hintColor),
          ),
        ],
      ],
    );
  }
}

String formatBonusLabel(
  AppLocalizations l10n,
  BonusInfo bonus, {
  bool dim = false,
}) {
  if (dim && bonus.bonusPct == 100) {
    return l10n.immuneLabel;
  }

  final sign = dim ? '-' : '+';
  return '$sign${bonus.bonusPct}%';
}

class _BonusWrap extends StatelessWidget {
  final String game;
  final List<BonusInfo> bonuses;
  final bool dim;
  final String? tutorialEffectId;
  final GlobalKey? Function(String effectId)? tutorialEffectKeyBuilder;

  const _BonusWrap({
    required this.game,
    required this.bonuses,
    this.dim = false,
    this.tutorialEffectId,
    this.tutorialEffectKeyBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: bonuses.map((bonus) {
        final effectId = canonicalEffectId(bonus.type);
        final icon = UiMapper.effectIcon(effectId);
        final effect = effectCatalogEntryById(effectId);
        final languageCode = Localizations.localeOf(context).languageCode;
        final effectName =
            effect?.nameFor(languageCode) ??
            _humanizedEffectFallback(bonus.type);
        return Opacity(
          opacity: dim ? 0.75 : 1,
          child: Container(
            key: tutorialEffectId == null
                ? null
                : tutorialEffectKeyBuilder?.call(effectId),
            child: InkWell(
              key: ValueKey(
                'effect-bonus-${dim ? 'resistance' : 'weakness'}-$effectId',
              ),
              borderRadius: BorderRadius.circular(999),
              onTap: () => _openTutorialAwareEffectDetails(
                context,
                effectId,
                tutorialEffectId: tutorialEffectId,
                game: game,
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: Colors.black12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconBadge.asset(assetName: icon, size: 22),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        '$effectName ${formatBonusLabel(l10n, bonus, dim: dim)}',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _WeakPointsSection extends StatelessWidget {
  final String game;
  const _WeakPointsSection({
    required this.game,
    required this.points,
    this.tutorialEffectId,
    this.tutorialEffectKeyBuilder,
  });

  final List<WeakPointInfo> points;
  final String? tutorialEffectId;
  final GlobalKey? Function(String effectId)? tutorialEffectKeyBuilder;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.weakPointTitle,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            // Paired regions remain comparable side-by-side, while each card
            // keeps its multiplier below the name so long labels never clip.
            final twoColumns = points.length > 1 && constraints.maxWidth >= 320;
            if (!twoColumns) {
              return Column(
                children: [
                  for (var i = 0; i < points.length; i++) ...[
                    _WeakPointCard(
                      game: game,
                      info: points[i],
                      tutorialEffectId: i == 0 ? tutorialEffectId : null,
                      tutorialEffectKeyBuilder: tutorialEffectKeyBuilder,
                    ),
                    if (i != points.length - 1) const SizedBox(height: 10),
                  ],
                ],
              );
            }
            final width = (constraints.maxWidth - 10) / 2;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (var i = 0; i < points.length; i++)
                  SizedBox(
                    width: width,
                    child: _WeakPointCard(
                      game: game,
                      info: points[i],
                      tutorialEffectId: i == 0 ? tutorialEffectId : null,
                      tutorialEffectKeyBuilder: tutorialEffectKeyBuilder,
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _WeakPointCard extends StatelessWidget {
  final String game;
  final WeakPointInfo info;
  final String? tutorialEffectId;
  final GlobalKey? Function(String effectId)? tutorialEffectKeyBuilder;

  const _WeakPointCard({
    required this.game,
    required this.info,
    this.tutorialEffectId,
    this.tutorialEffectKeyBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final presentation = const AphidexWeakpointResolver().resolve(info);
    final partIcon = presentation.iconAsset;
    final damageIds = UiMapper.susceptibleDamageEffectIds(
      presentation.effectiveDamage,
    );

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.black12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Image.asset(partIcon, width: 28, height: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l10n.weakPointPartLabel(presentation.region),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (presentation.damageMultiplier != null &&
                  presentation.damageMultiplier != 1 ||
              (presentation.stunMultiplier != null &&
                  presentation.stunMultiplier != 1)) ...[
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (presentation.damageMultiplier != null &&
                    presentation.damageMultiplier != 1)
                  Text(
                    l10n.weakPointDamageMultiplier(
                      presentation.damageMultiplier!,
                    ),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                if (presentation.stunMultiplier != null &&
                    presentation.stunMultiplier != 1)
                  Text(
                    l10n.weakPointStunMultiplier(presentation.stunMultiplier!),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children:
                    (presentation.effectiveDamageTypes.isNotEmpty
                            ? presentation.effectiveDamageTypes
                            : damageIds)
                        .map(
                          (effectId) => Container(
                            key: tutorialEffectId == null
                                ? null
                                : tutorialEffectKeyBuilder?.call(effectId),
                            child: InkWell(
                              key: ValueKey('weakpoint-effect-$effectId'),
                              borderRadius: BorderRadius.circular(999),
                              onTap: () => _openTutorialAwareEffectDetails(
                                context,
                                effectId,
                                tutorialEffectId: tutorialEffectId,
                                game: game,
                              ),
                              child: IconBadge.asset(
                                assetName: UiMapper.effectIcon(effectId),
                                size: 22,
                              ),
                            ),
                          ),
                        )
                        .toList(),
              ),
              const SizedBox(height: 6),
              Text(
                l10n.susceptibleDamageLabel(presentation.effectiveDamage),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              if (presentation.weaponFamilies.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(l10n.weakPointWeaponsLabel(presentation.weaponFamilies)),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _AttackTile extends StatelessWidget {
  final EnemyAttack attack;
  final String? enemyId;
  final String? g2EnemyId;

  const _AttackTile({required this.attack, this.enemyId, this.g2EnemyId});

  String? _resolve(LocalizedText? text, String languageCode) {
    if (text == null) {
      return null;
    }
    final value = text.resolve(languageCode);
    return value.isEmpty ? null : value;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final languageCode = l10n.languageCode;
    final tell = _resolve(attack.tell, languageCode);
    final howToAvoid = _resolve(attack.howToAvoid, languageCode);
    final rawNotes = _resolve(attack.notes, languageCode);
    final notes = _isRedundantDamageNote(rawNotes, attack.damage)
        ? null
        : rawNotes;
    final tacticalTags = _tacticalAttackTags(attack);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.black12),
      ),
      child: ExpansionTile(
        title: Text(
          attack.name.resolve(languageCode),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: tacticalTags.isEmpty
            ? null
            : Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: tacticalTags
                      .map(
                        (tag) => _TacticalTagChip(
                          tag: tag,
                          languageCode: languageCode,
                        ),
                      )
                      .toList(),
                ),
              ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        children: [
          if (attack.actionType.isOffensive &&
              attack.damage != null &&
              attack.damage != 0)
            _kv(
              PtBrOverlay.surfacePresentation(
                'lib/screens/enemy_detail_screen.dart',
                languageCode,
                'Damage',
                languageCode == 'es'
                    ? 'Daño'
                    : languageCode == 'ru'
                    ? 'Урон'
                    : 'Damage',
              ),
              _number(attack.damage!),
            ),
          if (enemyId != null && attack.actionType.isOffensive)
            G1AttackImpacts(enemyId: enemyId!, attack: attack),
          if (attack.cooldownSeconds != null)
            _kv(
              PtBrOverlay.surfacePresentation(
                'lib/screens/enemy_detail_screen.dart',
                languageCode,
                'Cooldown',
                languageCode == 'es'
                    ? 'Recarga'
                    : languageCode == 'ru'
                    ? 'Перезарядка'
                    : 'Cooldown',
              ),
              '${_number(attack.cooldownSeconds!)} s',
            ),
          if (attack.actionType.isOffensive && attack.range != null)
            _kv(
              PtBrOverlay.surfacePresentation(
                'lib/screens/enemy_detail_screen.dart',
                languageCode,
                'Range',
                languageCode == 'es'
                    ? 'Alcance'
                    : languageCode == 'ru'
                    ? 'Дальность'
                    : 'Range',
              ),
              _number(attack.range!),
            ),
          if (attack.actionType.isOffensive && attack.stun != null)
            _kv('Stun', _number(attack.stun!)),
          if (attack.actionType.isOffensive &&
              attack.damageTypes.isNotEmpty) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: attack.damageTypes
                    .map(
                      (type) => _AttackEffectChip(
                        technicalEffect: type,
                        languageCode: languageCode,
                      ),
                    )
                    .toList(),
              ),
            ),
            const SizedBox(height: 8),
          ],
          if (attack.statusEffects.isNotEmpty && g2EnemyId == null) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                PtBrOverlay.surfacePresentation(
                  'lib/screens/enemy_detail_screen.dart',
                  languageCode,
                  'Effects',
                  languageCode == 'es'
                      ? 'Efectos'
                      : languageCode == 'ru'
                      ? 'Эффекты'
                      : 'Effects',
                ),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: attack.statusEffects
                    .map(
                      (effect) => _AttackEffectChip(
                        technicalEffect: effect,
                        languageCode: languageCode,
                      ),
                    )
                    .toList(),
              ),
            ),
            const SizedBox(height: 8),
          ],
          if (g2EnemyId != null)
            G2AttackEffectDetails(enemyId: g2EnemyId!, attack: attack),
          if (tell != null) _kv(l10n.attackTell, tell),
          if (howToAvoid != null) _kv(l10n.attackAvoid, howToAvoid),
          if (notes != null) _kv(l10n.attackNotes, notes),
        ],
      ),
    );
  }

  String _number(double value) =>
      value == value.roundToDouble() ? '${value.round()}' : value.toString();

  bool _isRedundantDamageNote(String? note, double? damage) {
    if (note == null || damage == null) return false;
    final value = note.toLowerCase().trim();
    if (!value.contains(RegExp(r'attack damage|daño del ataque|урон атаки'))) {
      return false;
    }
    return value.contains(_number(damage));
  }

  Widget _kv(String label, String value) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 92,
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(child: Text(value)),
      ],
    ),
  );
}

List<String> _tacticalAttackTags(EnemyAttack attack) {
  final raw = attack.tags.map((tag) => tag.toLowerCase()).toList();
  if (!attack.actionType.isOffensive) {
    return [
      switch (attack.actionType) {
        ActionType.defensiveAction => 'defensive',
        ActionType.movementAction => 'movement',
        ActionType.summonAction => 'summon',
        _ => 'utility',
      },
    ];
  }
  final unblockable =
      attack.blockability == AttackBlockability.unblockable ||
      raw.any((tag) => tag.contains('unblockable'));
  final ranged = attack.ranged || raw.any((tag) => tag.contains('ranged'));
  final area =
      attack.hitResolutionType?.toLowerCase() == 'aoe' ||
      raw.any((tag) => tag == 'aoe' || tag.contains('explosive'));
  return [
    if (attack.blockability != AttackBlockability.unknown)
      unblockable ? 'unblockable' : 'blockable',
    if (ranged) 'ranged' else 'melee',
    if (attack.projectile) 'projectile',
    if (area) 'aoe',
  ];
}

String _humanizedEffectFallback(String value) {
  final spaced = value
      .replaceAll('_', ' ')
      .replaceAllMapped(RegExp(r'(?<=[a-z0-9])(?=[A-Z])'), (_) => ' ')
      .trim();
  return spaced.isEmpty ? 'Effect' : spaced;
}

class _TacticalTagChip extends StatelessWidget {
  final String tag;
  final String languageCode;

  const _TacticalTagChip({required this.tag, required this.languageCode});

  @override
  Widget build(BuildContext context) {
    final (icon, label) = switch (tag) {
      'unblockable' => (
        Icons.block,
        _t('Unblockable', 'No bloqueable', 'Неблокируемая'),
      ),
      'blockable' => (
        Icons.shield_outlined,
        _t('Blockable', 'Bloqueable', 'Блокируемая'),
      ),
      'ranged' => (Icons.my_location, _t('Ranged', 'A distancia', 'Дальняя')),
      'projectile' => (
        Icons.arrow_forward,
        _t('Projectile', 'Proyectil', 'Снаряд'),
      ),
      'aoe' => (Icons.blur_circular, _t('Area', 'Área', 'Область')),
      'utility' => (Icons.auto_awesome, _t('Utility', 'Utilidad', 'Поддержка')),
      'defensive' => (
        Icons.shield_outlined,
        _t('Defensive', 'Defensiva', 'Защита'),
      ),
      'movement' => (
        Icons.directions_run,
        _t('Movement', 'Movimiento', 'Движение'),
      ),
      'summon' => (
        Icons.group_add_outlined,
        _t('Summon', 'Invocación', 'Призыв'),
      ),
      _ => (
        Icons.sports_martial_arts,
        _t('Melee', 'Cuerpo a cuerpo', 'Ближняя'),
      ),
    };
    return Chip(
      visualDensity: VisualDensity.compact,
      avatar: Icon(icon, size: 16),
      label: Text(label),
    );
  }

  String _t(String en, String es, String ru) => PtBrOverlay.surfacePresentation(
    'lib/screens/enemy_detail_screen.dart',
    languageCode,
    en,
    switch (languageCode) {
      'es' => es,
      'ru' => ru,
      _ => en,
    },
  );
}

class _AttackEffectChip extends StatelessWidget {
  final String technicalEffect;
  final String languageCode;

  const _AttackEffectChip({
    required this.technicalEffect,
    required this.languageCode,
  });

  @override
  Widget build(BuildContext context) {
    final effectId = normalizedTechnicalEffectId(technicalEffect);
    final catalog = effectCatalogEntryById(effectId);
    final name =
        catalog?.nameFor(languageCode) ??
        _localizedEffectFallback(technicalEffect, languageCode);
    final magnitude = _effectMagnitude(technicalEffect, languageCode);
    return Chip(
      avatar: IconBadge.asset(
        assetName: UiMapper.effectIcon(effectId),
        size: 18,
        padding: EdgeInsets.zero,
      ),
      label: Text(magnitude == null ? name : '$name · $magnitude'),
    );
  }
}

String _localizedEffectFallback(String value, String languageCode) {
  final humanized = _humanizedEffectFallback(value);
  if (humanized.toLowerCase().contains('full heal')) {
    return switch (languageCode) {
      'es' => 'Curación total',
      'ru' => 'Полное исцеление',
      _ => 'Full heal',
    };
  }
  return humanized;
}

String? _effectMagnitude(String value, String languageCode) {
  final lower = value.toLowerCase();
  final key = lower.contains('very large')
      ? 'very_large'
      : lower.contains('tiny')
      ? 'tiny'
      : lower.contains('small')
      ? 'small'
      : lower.contains('medium')
      ? 'medium'
      : lower.contains('huge')
      ? 'huge'
      : lower.contains('large')
      ? 'large'
      : null;
  if (key == null) return null;
  const labels = {
    'tiny': ['Tiny', 'Mínimo', 'Очень слабый'],
    'small': ['Small', 'Bajo', 'Слабый'],
    'medium': ['Medium', 'Medio', 'Средний'],
    'large': ['Large', 'Alto', 'Сильный'],
    'very_large': ['Very large', 'Muy alto', 'Очень сильный'],
    'huge': ['Huge', 'Extremo', 'Огромный'],
  };
  final values = labels[key]!;
  return languageCode == 'es'
      ? values[1]
      : languageCode == 'ru'
      ? values[2]
      : values[0];
}

String _variantPreferenceKey(String speciesKey) =>
    'species_variant:$speciesKey';
