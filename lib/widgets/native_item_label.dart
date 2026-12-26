import 'package:flutter/material.dart';

import '../data/native_item_repository.dart';

class NativeItemIcon extends StatelessWidget {
  const NativeItemIcon({
    super.key,
    required this.game,
    required this.itemId,
    this.size = 28,
  });
  final String game, itemId;
  final double size;

  @override
  Widget build(BuildContext context) {
    final cached = NativeItemRepository.cached;
    if (cached != null) return _icon(cached);
    return FutureBuilder<NativeItemData>(
      future: NativeItemRepository.load(),
      builder: (context, snapshot) =>
          snapshot.hasData ? _icon(snapshot.data!) : const SizedBox.shrink(),
    );
  }

  Widget _icon(NativeItemData data) {
    final item = data.item(game, itemId);
    if (item == null) return const SizedBox.shrink();
    return Image.asset(
      item['icon'] as String,
      width: size,
      height: size,
      cacheWidth: (size * 2).round(),
      cacheHeight: (size * 2).round(),
      fit: BoxFit.contain,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
  }
}

/// Uses stable game IDs. Legacy loot bindings are restricted to unique,
/// exact English labels audited in the source catalog.
class NativeItemLabel extends StatelessWidget {
  const NativeItemLabel({
    super.key,
    required this.game,
    required this.language,
    this.itemId,
    this.legacyEnglish,
    required this.fallback,
    this.size = 30,
  });

  final String game, language, fallback;
  final String? itemId, legacyEnglish;
  final double size;

  @override
  Widget build(BuildContext context) {
    final cached = NativeItemRepository.cached;
    if (cached != null) return _label(cached);
    return FutureBuilder<NativeItemData>(
      future: NativeItemRepository.load(),
      builder: (context, snapshot) =>
          snapshot.hasData ? _label(snapshot.data!) : Text(fallback),
    );
  }

  Widget _label(NativeItemData data) {
    final id =
        itemId ??
        (legacyEnglish == null
            ? null
            : data.legacyLootId(game, legacyEnglish!));
    final item = id == null ? null : data.item(game, id);
    if (item == null) return Text(fallback);
    final label = data.name(item, language) ?? fallback;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset(
          item['icon'] as String,
          width: size,
          height: size,
          cacheWidth: (size * 2).round(),
          cacheHeight: (size * 2).round(),
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
        const SizedBox(width: 8),
        Flexible(child: Text(label)),
      ],
    );
  }
}
