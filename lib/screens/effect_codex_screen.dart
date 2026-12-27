import 'package:flutter/material.dart';

import '../controllers/tutorial_controller.dart';
import '../data/content_repositories.dart';
import '../data/entity_asset_resolver.dart';
import '../data/effect_catalog.dart';
import '../data/search_text.dart';
import '../i18n/ui_text.dart';
import '../data/equipment_effect_index.dart';
import '../data/equipment_presentation.dart';
import '../data/ui_mapper.dart';
import '../i18n/app_localizations.dart';
import '../i18n/pt_br_overlay.dart';
import '../models/equipment.dart';
import '../widgets/combat_information.dart';
import '../widgets/creature_effect_relations_section.dart';
import 'equipment_library_screen.dart';

Future<void> openEffectCodex(
  BuildContext context, {
  String? initialEffectId,
  String initialGame = 'g2',
}) {
  return Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => EffectCodexScreen(
        initialEffectId: initialEffectId,
        initialGame: initialGame,
        detailOnly: initialEffectId != null,
      ),
    ),
  );
}

Future<void> showEffectInfoSheet(
  BuildContext context, {
  required String effectId,
  String initialGame = 'g2',
}) async {
  final entry = effectCatalogEntryById(effectId);
  if (entry == null) {
    return;
  }

  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _EffectInfoSheet(entry: entry, initialGame: initialGame),
  );
}

class EffectCodexScreen extends StatefulWidget {
  final String? initialEffectId;
  final String initialGame;
  final bool autoScrollToInitialEffect;
  final bool detailOnly;
  final Future<EquipmentEffectIndex>? equipmentIndex;
  final void Function(BuildContext context, EquipmentItem item)?
  onOpenEquipment;

  const EffectCodexScreen({
    super.key,
    this.initialEffectId,
    this.initialGame = 'g2',
    this.autoScrollToInitialEffect = true,
    this.detailOnly = false,
    this.equipmentIndex,
    this.onOpenEquipment,
  });

  @override
  State<EffectCodexScreen> createState() => _EffectCodexScreenState();
}

class _EffectCodexScreenState extends State<EffectCodexScreen> {
  late final String? _highlightedId;
  late final Map<String, GlobalKey> _entryKeys;
  late final Future<EquipmentEffectIndex> _equipmentIndex;
  String _query = '';
  EffectCategory? _category;

  void _tutorialChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    TutorialController.instance.removeListener(_tutorialChanged);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    TutorialController.instance.addListener(_tutorialChanged);
    _highlightedId = widget.initialEffectId == null
        ? null
        : effectCatalogEntryById(widget.initialEffectId!)?.id;
    _entryKeys = {
      for (final entry in effectCatalogEntries) entry.id: GlobalKey(),
    };
    _equipmentIndex =
        widget.equipmentIndex ??
        EquipmentRepository.load().then(
          (catalog) =>
              EquipmentEffectIndex.fromCatalog(catalog, extended: true),
        );

    if (_highlightedId != null && widget.autoScrollToInitialEffect) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollToHighlighted(),
      );
    }
  }

  Future<void> _scrollToHighlighted() async {
    final targetId = _highlightedId;
    if (targetId == null) {
      return;
    }

    final targetContext = _entryKeys[targetId]?.currentContext;
    if (targetContext == null) {
      return;
    }

    await Scrollable.ensureVisible(
      targetContext,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
      alignment: 0.12,
    );
  }

  Widget _index(BuildContext context) {
    final language = context.l10n.languageCode;
    final l10n = context.l10n;
    final entries =
        effectCatalogEntries
            .where(
              (entry) =>
                  entry.isPlayerFacing &&
                  (_category == null || entry.category == _category) &&
                  matchesSearch(_query, [
                    entry.id,
                    for (final lang in ['en', 'es', 'ru', 'pt-BR'])
                      entry.nameFor(lang),
                  ]),
            )
            .toList()
          ..sort((a, b) => a.nameFor(language).compareTo(b.nameFor(language)));
    return SafeArea(
      top: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: uiText(
                  language,
                  'Search effects',
                  'Buscar efectos',
                  'Поиск эффектов',
                  'Buscar efeitos',
                ),
                border: const OutlineInputBorder(),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: DropdownButton<EffectCategory>(
              isExpanded: true,
              hint: Text(l10n.filterAll),
              value: _category,
              items: [
                DropdownMenuItem<EffectCategory>(
                  value: null,
                  child: Text(l10n.filterAll),
                ),
                for (final category in EffectCategory.values)
                  DropdownMenuItem(
                    value: category,
                    child: Text(l10n.effectCategoryLabel(category.name)),
                  ),
              ],
              onChanged: (value) => setState(() => _category = value),
            ),
          ),
          Expanded(
            child: entries.isEmpty
                ? Center(child: Text(l10n.emptySearchTitle))
                : ListView.builder(
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      return ListTile(
                        key: ValueKey('effect-index-${entry.id}'),
                        leading: Image.asset(
                          UiMapper.effectIcon(entry.id),
                          width: 30,
                          height: 30,
                        ),
                        title: Text(entry.nameFor(language)),
                        subtitle: Text(
                          l10n.effectCategoryLabel(entry.category.name),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => EffectCodexScreen(
                              initialEffectId: entry.id,
                              initialGame: widget.initialGame,
                              detailOnly: true,
                              autoScrollToInitialEffect: false,
                              equipmentIndex: _equipmentIndex,
                              onOpenEquipment: widget.onOpenEquipment,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.effectCodexTitle),
        actions: [
          if (widget.initialEffectId == null)
            IconButton(
              tooltip: uiText(
                l10n.languageCode,
                'Combat information',
                'Información de combate',
                'Информация о бое',
                'Informações de combate',
              ),
              icon: const Icon(Icons.info_outline),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    appBar: AppBar(
                      title: Text(
                        uiText(
                          l10n.languageCode,
                          'Combat information',
                          'Información de combate',
                          'Информация о бое',
                          'Informações de combate',
                        ),
                      ),
                    ),
                    body: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: CombatInformationSection(
                        game: widget.initialGame,
                        showHeading: false,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      body: FutureBuilder<EquipmentEffectIndex>(
        future: _equipmentIndex,
        builder: (context, snapshot) =>
            widget.initialEffectId == null &&
                !TutorialController.instance.isActive
            ? _index(context)
            : SafeArea(
                top: false,
                minimum: const EdgeInsets.only(bottom: 12),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.effectCodexSubtitle,
                        style: TextStyle(color: Theme.of(context).hintColor),
                      ),
                      const SizedBox(height: 18),
                      if (!widget.detailOnly) ...[
                        CombatInformationSection(game: widget.initialGame),
                        const SizedBox(height: 18),
                      ],
                      for (final category in EffectCategory.values)
                        if (!widget.detailOnly ||
                            effectCatalogEntryById(
                                  widget.initialEffectId!,
                                )?.category ==
                                category) ...[
                          _EffectSection(
                            title: l10n.effectCategoryLabel(category.name),
                            entries: effectCatalogEntries
                                .where(
                                  (entry) =>
                                      entry.category == category &&
                                      (!widget.detailOnly ||
                                          entry.id == _highlightedId),
                                )
                                .toList(),
                            highlightedId: _highlightedId,
                            entryKeys: _entryKeys,
                            equipmentIndex: snapshot.data,
                            equipmentLoading:
                                snapshot.connectionState !=
                                ConnectionState.done,
                            equipmentError: snapshot.hasError,
                            onOpenEquipment: widget.onOpenEquipment,
                          ),
                          const SizedBox(height: 18),
                        ],
                      if (widget.detailOnly && _highlightedId != null)
                        CreatureEffectRelationsSection(
                          effectId: _highlightedId,
                        ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

class _EffectSection extends StatelessWidget {
  final String title;
  final List<EffectCatalogEntry> entries;
  final String? highlightedId;
  final Map<String, GlobalKey> entryKeys;
  final EquipmentEffectIndex? equipmentIndex;
  final bool equipmentLoading;
  final bool equipmentError;
  final void Function(BuildContext context, EquipmentItem item)?
  onOpenEquipment;

  const _EffectSection({
    required this.title,
    required this.entries,
    required this.highlightedId,
    required this.entryKeys,
    required this.equipmentIndex,
    required this.equipmentLoading,
    required this.equipmentError,
    required this.onOpenEquipment,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        ...entries.map(
          (entry) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Container(
              key: entryKeys[entry.id],
              child: _EffectCard(
                tutorialCardKey: TutorialController.instance.keyFor(
                  tutorialAnchorEffectCard(entry.id),
                  scope: TutorialTargetScope.codex,
                ),
                tutorialEquipmentKey: TutorialController.instance.keyFor(
                  tutorialAnchorEffectEquipment(entry.id),
                  scope: TutorialTargetScope.codex,
                ),
                entry: entry,
                isHighlighted: highlightedId == entry.id,
                equipment: equipmentIndex?.forEffect(entry.id) ?? const [],
                equipmentLoading: equipmentLoading,
                equipmentError: equipmentError,
                onOpenEquipment: onOpenEquipment,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _EffectCard extends StatelessWidget {
  final EffectCatalogEntry entry;
  final bool isHighlighted;
  final GlobalKey tutorialCardKey;
  final GlobalKey tutorialEquipmentKey;
  final List<EquipmentEffectMatch> equipment;
  final bool equipmentLoading;
  final bool equipmentError;
  final void Function(BuildContext context, EquipmentItem item)?
  onOpenEquipment;

  const _EffectCard({
    required this.entry,
    required this.isHighlighted,
    required this.tutorialCardKey,
    required this.tutorialEquipmentKey,
    required this.equipment,
    required this.equipmentLoading,
    required this.equipmentError,
    required this.onOpenEquipment,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final languageCode = l10n.languageCode;
    final colorScheme = Theme.of(context).colorScheme;
    final borderColor = isHighlighted ? colorScheme.primary : Colors.black12;

    return Container(
      key: tutorialCardKey,
      child: AnimatedContainer(
        key: ValueKey('effect-card-${entry.id}'),
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor, width: isHighlighted ? 2 : 1),
          color: isHighlighted
              ? colorScheme.primary.withValues(alpha: 0.08)
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Image.asset(
                  UiMapper.effectIcon(entry.id),
                  width: 30,
                  height: 30,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.nameFor(languageCode),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.effectCategoryLabel(entry.category.name),
                        style: TextStyle(color: Theme.of(context).hintColor),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(entry.descriptionFor(languageCode)),
            const SizedBox(height: 14),
            Container(
              key: tutorialEquipmentKey,
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: Theme.of(context).dividerColor.withValues(alpha: 0.08),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.effectEquipmentTitle,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  if (equipmentLoading)
                    Text(
                      uiText(
                        languageCode,
                        'Loading equipment…',
                        'Cargando equipo…',
                        'Загрузка снаряжения…',
                        'Carregando equipamento…',
                      ),
                    )
                  else if (equipmentError)
                    Text(
                      uiText(
                        languageCode,
                        'Could not load equipment relations.',
                        'No se pudieron cargar las relaciones del equipo.',
                        'Не удалось загрузить связи снаряжения.',
                        'Não foi possível carregar as relações de equipamento.',
                      ),
                    )
                  else if (equipment.isEmpty)
                    Text(
                      uiText(
                        languageCode,
                        'No verified equipment relations for this effect.',
                        'Sin relaciones de equipo verificadas para este efecto.',
                        'Нет подтверждённых связей снаряжения с этим эффектом.',
                        'Nenhuma relação de equipamento verificada para este efeito.',
                      ),
                    )
                  else ...[
                    const SizedBox(height: 4),
                    for (final origin in ['equipped', 'attack', 'upgrade'])
                      if (equipment.any(
                        (match) => match.origins.contains(origin),
                      )) ...[
                        Text(
                          _effectOriginLabel(origin, languageCode),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        _RelatedEquipmentList(
                          equipment: equipment
                              .where((match) => match.origins.contains(origin))
                              .toList(),
                          languageCode: languageCode,
                          onOpenEquipment: onOpenEquipment,
                        ),
                      ],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Keeps long effect pages scannable. More linked equipment remains available
/// on demand instead of making common effects (especially flavours) dominate
/// the entire codex.
class _RelatedEquipmentList extends StatefulWidget {
  const _RelatedEquipmentList({
    required this.equipment,
    required this.languageCode,
    required this.onOpenEquipment,
  });

  final List<EquipmentEffectMatch> equipment;
  final String languageCode;
  final void Function(BuildContext context, EquipmentItem item)?
  onOpenEquipment;

  @override
  State<_RelatedEquipmentList> createState() => _RelatedEquipmentListState();
}

class _RelatedEquipmentListState extends State<_RelatedEquipmentList> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    const previewCount = 3;
    final visible = _expanded
        ? widget.equipment
        : widget.equipment.take(previewCount).toList(growable: false);
    final remaining = widget.equipment.length - visible.length;
    return Column(
      children: [
        for (final match in visible)
          _RelatedEquipmentTile(
            match: match,
            languageCode: widget.languageCode,
            onOpenEquipment: widget.onOpenEquipment,
          ),
        if (remaining > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => _expanded = true),
              icon: const Icon(Icons.expand_more),
              label: Text(
                _effectText(
                  widget.languageCode,
                  'Load $remaining more',
                  'Cargar $remaining más',
                  'Показать ещё: $remaining',
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _RelatedEquipmentTile extends StatelessWidget {
  const _RelatedEquipmentTile({
    required this.match,
    required this.languageCode,
    required this.onOpenEquipment,
  });

  final EquipmentEffectMatch match;
  final String languageCode;
  final void Function(BuildContext context, EquipmentItem item)?
  onOpenEquipment;

  @override
  Widget build(BuildContext context) {
    final item = match.item;
    final icon = EntityAssetResolver.resolveEquipment(item).asset;
    return Material(
      type: MaterialType.transparency,
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        leading: SizedBox.square(
          dimension: 38,
          child: Image.asset(
            icon,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const Icon(Icons.inventory_2_outlined),
          ),
        ),
        title: Text(item.name.resolve(languageCode)),
        subtitle: Text(
          EquipmentPresentation.subtypeLabel(
            item.normalizedSubtype,
            languageCode,
          ),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () {
          final opener = onOpenEquipment;
          if (opener != null) {
            opener(context, item);
            return;
          }
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  EquipmentLibraryScreen(initialEquipmentId: item.id),
            ),
          );
        },
      ),
    );
  }
}

String _effectOriginLabel(String origin, String language) => switch (origin) {
  'upgrade' => uiText(language, 'Upgrade', 'Mejora', 'Улучшение', 'Melhoria'),
  'attack' => uiText(language, 'Attack', 'Ataque', 'Атака', 'Ataque'),
  _ => uiText(language, 'Equipped', 'Equipado', 'Экипировано', 'Equipado'),
};

String _effectText(String language, String en, String es, String ru) =>
    PtBrOverlay.surfacePresentation(
      'lib/screens/effect_codex_screen.dart',
      language,
      en,
      switch (language) {
        'es' => es,
        'ru' => ru,
        _ => en,
      },
    );

class _EffectInfoSheet extends StatelessWidget {
  final EffectCatalogEntry entry;

  final String initialGame;

  const _EffectInfoSheet({required this.entry, required this.initialGame});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final languageCode = l10n.languageCode;
    final colorScheme = Theme.of(context).colorScheme;

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Center(
                  child: Image.asset(
                    UiMapper.effectIcon(entry.id),
                    width: 28,
                    height: 28,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.nameFor(languageCode),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.effectCategoryLabel(entry.category.name),
                      style: TextStyle(color: colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(entry.descriptionFor(languageCode)),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () async {
                final navigator = Navigator.of(context);
                final parentContext = navigator.context;
                navigator.pop();
                await openEffectCodex(
                  parentContext,
                  initialEffectId: entry.id,
                  initialGame: initialGame,
                );
              },
              icon: const Icon(Icons.menu_book_rounded),
              label: Text(l10n.effectCodexTitle),
            ),
          ),
        ],
      ),
    );
  }
}
