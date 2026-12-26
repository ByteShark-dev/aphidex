import 'package:flutter/material.dart';

import '../i18n/ui_text.dart';
import '../models/defense_event.dart';
import 'subject_v_artwork.dart';

/// Source schedule groups are independent of official encounter phases.
class ScheduledGroupTimeline extends StatelessWidget {
  const ScheduledGroupTimeline({
    super.key,
    required this.storageScope,
    required this.groups,
    required this.selected,
    required this.onSelected,
    required this.language,
    required this.childrenFor,
    this.useScheduledTimes = false,
  });
  final bool useScheduledTimes;
  final String storageScope;
  final List<ScheduledGroup> groups;
  final int selected;
  final ValueChanged<int> onSelected;
  final String language;
  final List<Widget> Function(ScheduledGroup group) childrenFor;

  String t(String en, String es, String ru, String pt) =>
      uiText(language, en, es, ru, pt);

  @override
  Widget build(BuildContext context) {
    if (groups.isEmpty) return const SizedBox.shrink();
    final subjectV = storageScope.startsWith('g2_masked_stranger');
    final groupLabel = subjectV
        ? t('Wave', 'Oleada', 'Волна', 'Onda')
        : t('Group', 'Grupo', 'Группа', 'Grupo');
    String label(int i) => useScheduledTimes && groups[i].timeSeconds != null
        ? '${t('Scheduled time', 'Tiempo programado', 'Время по расписанию', 'Tempo programado')} · ${groups[i].timeSeconds} s'
        : '$groupLabel ${groups[i].displayOrdinal}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButton<int>(
          isExpanded: true,
          value: selected.clamp(0, groups.length - 1),
          items: [
            for (var i = 0; i < groups.length; i++)
              DropdownMenuItem(value: i, child: Text(label(i))),
          ],
          onChanged: (value) {
            if (value != null) onSelected(value);
          },
        ),
        for (var i = 0; i < groups.length; i++)
          ExpansionTile(
            key: PageStorageKey<String>(
              'schedule:$storageScope:${groups[i].sourceIndex}:$i:${selected == i}',
            ),
            leading: subjectV ? const SubjectVWave() : null,
            initiallyExpanded: selected == i,
            tilePadding: EdgeInsets.zero,
            title: Text(label(i)),
            subtitle: Text(
              [
                if (!useScheduledTimes && groups[i].timeSeconds != null)
                  '${t('Time', 'Tiempo', 'Время', 'Tempo')} · ${groups[i].timeSeconds} s',
                if (groups[i].declaredScheduledCreatures != null)
                  '${t('Scheduled quantity', 'Cantidad programada', 'Запланировано', 'Quantidade programada')} · ${groups[i].declaredScheduledCreatures}',
              ].join(' · '),
            ),
            onExpansionChanged: (expanded) {
              if (expanded && selected != i) onSelected(i);
            },
            children: childrenFor(groups[i]),
          ),
      ],
    );
  }
}
