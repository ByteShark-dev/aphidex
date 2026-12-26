import '../models/enemy.dart';

/// Presentation groups only. Individual source rolls remain separate.
class LootSummaryRow {
  LootSummaryRow(this.name);
  final LocalizedText name;
  final Set<String> quantities = {};
}

List<LootSummaryRow> summarizeLoot(
  List<LootEntry> basic,
  List<AdvancedLootEntry> advanced,
) {
  final rows = <(String?, String?, String?, String?), LootSummaryRow>{};
  LootSummaryRow row(LocalizedText name) => rows.putIfAbsent((
    name.en,
    name.es,
    name.ru,
    name.ptBr,
  ), () => LootSummaryRow(name));
  for (final entry in basic) {
    row(entry.item).quantities.add(
      entry.minCount == entry.maxCount
          ? '${entry.minCount}'
          : '${entry.minCount}–${entry.maxCount}',
    );
  }
  for (final entry in advanced) {
    row(entry.item).quantities.add(entry.countLabel);
  }
  return rows.values.toList(growable: false);
}
