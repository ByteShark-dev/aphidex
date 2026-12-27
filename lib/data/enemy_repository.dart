import 'dart:async';
import 'dart:convert';
import 'defense_presentation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../models/enemy.dart';
import '../i18n/pt_br_overlay.dart';
import '../models/enemy_index_entry.dart';
import '../startup/startup_profiler.dart';

class EnemyRepository {
  static final Map<String, Future<List<EnemyIndexEntry>>> _gameFutures = {};
  static final Map<String, Future<List<EnemyIndexEntry>>> _allFutures = {};
  static final Map<String, Enemy> _detailCache = {};
  static final Map<String, Future<Enemy>> _detailFutures = {};

  static Future<List<EnemyIndexEntry>> loadAll(String languageCode) async {
    final language = _normalizedLanguageCode(languageCode);
    return _allFutures.putIfAbsent(language, () => _loadAllInternal(language));
  }

  static Future<List<EnemyIndexEntry>> loadGame(
    String game,
    String languageCode,
  ) {
    final language = _normalizedLanguageCode(languageCode);
    switch (game) {
      case 'g1':
        return _gameFutures.putIfAbsent(
          '$language/g1',
          () => _loadIndexFile('g1', language),
        );
      case 'g2':
        return _gameFutures.putIfAbsent(
          '$language/g2',
          () => _loadIndexFile('g2', language),
        );
      default:
        return loadAll(language);
    }
  }

  static Future<Enemy> loadDetail(String game, String id, String languageCode) {
    if (game != 'g1' && game != 'g2') {
      throw ArgumentError.value(game, 'game', 'Expected g1 or g2');
    }
    if (!id.startsWith('${game}_')) {
      throw StateError('Enemy ID $id does not belong to $game');
    }
    final language = _normalizedLanguageCode(languageCode);
    final cacheKey = '$language/$game/$id';
    final cached = _detailCache[cacheKey];
    if (cached != null) {
      return SynchronousFuture(cached);
    }

    return _detailFutures.putIfAbsent(cacheKey, () async {
      try {
        final assetLanguage = PtBrOverlay.isPreview(language) ? 'en' : language;
        // SUPER MIX.R shares the general defense description. Its schedule
        // and locations are resolved separately by DefenseRepository.
        final sourceId = id == 'g1_super_mixr_defenses'
            ? 'g1_mixr_defenses'
            : id;
        final path =
            'assets/data/creatures/$assetLanguage/details/$sourceId.json';
        final raw = await rootBundle.loadString(path);
        final decoded = await compute(_decodeEnemyDetailJsonMap, raw);
        if (game == 'g1' && (assetLanguage == 'es' || assetLanguage == 'ru')) {
          // Keep the English catalog identity alongside the translated loot
          // label. The G1 localized files store only the translated string.
          final englishRaw = await rootBundle.loadString(
            'assets/data/creatures/en/details/$sourceId.json',
          );
          final english = await compute(_decodeEnemyDetailJsonMap, englishRaw);
          _bindLootNames(decoded, english, assetLanguage);
        }
        if (PtBrOverlay.isPreview(language)) {
          (await PtBrOverlay.load()).creature(sourceId, decoded);
        }
        if (sourceId != id) {
          decoded['id'] = id;
          decoded['speciesKey'] = 'super_mixr_defenses';
          decoded['favoriteKey'] = 'super_mixr_defenses';
          decoded['name'] = {
            for (final locale in ['en', 'es', 'ru', 'pt-BR'])
              locale: 'SUPER MIX.R',
          };
        }
        final enemy = Enemy.fromJson(decoded);
        if (enemy.game != game || enemy.id != id) {
          throw StateError(
            'Enemy detail identity mismatch: requested $game/$id, '
            'loaded ${enemy.game}/${enemy.id}',
          );
        }
        _detailCache[cacheKey] = enemy;
        return enemy;
      } catch (error) {
        throw StateError('Failed to load enemy detail $id ($language): $error');
      } finally {
        _detailFutures.remove(cacheKey);
      }
    });
  }

  static void _bindLootNames(
    Map<String, dynamic> localized,
    Map<String, dynamic> english,
    String language,
  ) {
    for (final key in ['loot', 'advancedLootTable']) {
      final translated = localized[key];
      final source = english[key];
      if (translated is! List ||
          source is! List ||
          translated.length != source.length) {
        continue;
      }
      // Pair only tables with identical ordered gameplay fields. A changed
      // table must retain its original labels until its identity is known.
      Map metadata(Map row) => Map.of(row)
        ..remove('item')
        ..remove('notes');
      if (!List.generate(source.length, (i) => i).every(
        (i) =>
            translated[i] is Map &&
            source[i] is Map &&
            mapEquals(
              metadata(translated[i] as Map),
              metadata(source[i] as Map),
            ),
      )) {
        continue;
      }
      for (var i = 0; i < source.length; i++) {
        final row = translated[i] as Map;
        final original = (source[i] as Map)['item'];
        final label = row['item'];
        if (original is String && label is String) {
          row['item'] = {'en': original, language: label};
        }
      }
    }
  }

  static void warmUpGame(String game, String languageCode) {
    unawaited(loadGame(game, languageCode));
  }

  @visibleForTesting
  static void clearCaches() {
    _gameFutures.clear();
    _allFutures.clear();
    _detailCache.clear();
    _detailFutures.clear();
  }

  static Future<List<EnemyIndexEntry>> _loadAllInternal(String language) async {
    final g1 = await loadGame('g1', language);
    final g2 = await loadGame('g2', language);
    return [...g1, ...g2];
  }

  static Future<List<EnemyIndexEntry>> _loadIndexFile(
    String game,
    String language,
  ) async {
    final assetLanguage = PtBrOverlay.isPreview(language) ? 'en' : language;
    final path = 'assets/data/creatures/$assetLanguage/index_$game.json';
    try {
      final raw = await rootBundle.loadString(path);
      final decoded = (await compute(_decodeEnemyJsonMaps, raw)).toList();
      if (PtBrOverlay.isPreview(language)) {
        final overlay = await PtBrOverlay.load();
        for (final entry in decoded) {
          overlay.indexEntry(entry);
        }
      }
      if (game == 'g1') DefensePresentation.prepareG1Index(decoded);
      StartupProfiler.instance.mark('G1/G2 index read/parse ready: $path');
      StartupProfiler.instance.markOnce('repository/data init ready');
      return decoded.map(EnemyIndexEntry.fromJson).toList(growable: false);
    } catch (error) {
      throw StateError('Failed to load enemy index from $path: $error');
    }
  }

  static String _normalizedLanguageCode(String languageCode) {
    final code = languageCode.toLowerCase();
    return switch (code) {
      'es' || 'en' || 'ru' => code,
      'pt' || 'pt-br' || 'pt_br' => 'pt-BR',
      _ => 'en',
    };
  }
}

List<Map<String, dynamic>> _decodeEnemyJsonMaps(String raw) {
  final List<dynamic> data = json.decode(raw) as List<dynamic>;
  return data
      .whereType<Map>()
      .map((item) => Map<String, dynamic>.from(item))
      .toList(growable: false);
}

Map<String, dynamic> _decodeEnemyDetailJsonMap(String raw) {
  final decoded = json.decode(raw) as Map<dynamic, dynamic>;
  return Map<String, dynamic>.from(decoded);
}
