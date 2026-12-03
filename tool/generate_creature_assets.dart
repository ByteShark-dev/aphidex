import 'dart:convert';
import 'dart:io';

const catalogRoot = 'assets/data/creatures';
const catalogLocales = ['en', 'es', 'ru'];
const catalogGames = ['g1', 'g2'];
final _idPattern = RegExp(r'^g[12]_[a-z0-9_]+$');
const _assetFields = ['cardNormal', 'cardGold', 'listIconAsset'];

Never _invalid(String message) => throw FormatException(message);

/// Read-only validation of the canonical runtime snapshots.
Map<String, File> validateCatalog(Directory root) {
  final expected = <String, File>{};
  final referenceIds = <String, List<String>>{};
  for (final locale in catalogLocales) {
    final expectedDetails = <String>{};
    final directory = Directory('${root.path}/$locale/details');
    for (final game in catalogGames) {
      final indexPath = '$locale/index_$game.json';
      final index = File('${root.path}/$indexPath');
      if (FileSystemEntity.typeSync(index.path, followLinks: false) !=
          FileSystemEntityType.file) {
        _invalid('$indexPath: missing or non-regular index');
      }
      expected[indexPath] = index;
      final rows = jsonDecode(index.readAsStringSync());
      if (rows is! List || rows.isEmpty) {
        _invalid('$indexPath: non-empty array required');
      }
      final ids = <String>[];
      for (final row in rows) {
        final id = _entryId(row, indexPath, game);
        if (!expectedDetails.add(id)) _invalid('$indexPath: duplicate ID $id');
        ids.add(id);
        final detailPath = '$locale/details/$id.json';
        final detail = File('${root.path}/$detailPath');
        if (!detail.existsSync()) _invalid('$detailPath: missing detail');
        final decoded = jsonDecode(detail.readAsStringSync());
        if (_entryId(decoded, detailPath, game) != id ||
            decoded['name'] != row['name']) {
          _invalid('$detailPath: ID/name does not match the index');
        }
        _validateCreatureAssets(decoded, detailPath);
        expected[detailPath] = detail;
      }
      final reference = referenceIds.putIfAbsent(game, () => ids);
      if (reference.length != ids.length ||
          !reference.toSet().containsAll(ids)) {
        _invalid('$indexPath: ID set differs from English');
      }
    }
    for (final file in directory.listSync(followLinks: false)) {
      final name = file.uri.pathSegments.last;
      if (file is! File ||
          !name.endsWith('.json') ||
          !expectedDetails.contains(name.substring(0, name.length - 5))) {
        _invalid('${file.path}: orphan or unexpected entry');
      }
    }
  }
  return expected;
}

void _validateCreatureAssets(Map<String, dynamic> creature, String path) {
  final assetPaths = <String, String>{};
  for (final field in _assetFields) {
    final raw = creature[field];
    if (raw == null) continue;
    if (raw is! String) _invalid('$path: $field must be a string or null');
    final assetPath = raw.trim();
    if (assetPath.isEmpty) {
      assetPaths[field] = '';
      continue;
    }
    final segments = assetPath.split('/');
    if (!assetPath.startsWith('assets/') ||
        assetPath.contains('\\') ||
        segments.any(
          (segment) => segment.isEmpty || segment == '.' || segment == '..',
        )) {
      _invalid('$path: invalid local asset path in $field');
    }
    if (FileSystemEntity.typeSync(assetPath) != FileSystemEntityType.file) {
      _invalid('$path: missing creature asset for $field: $assetPath');
    }
    assetPaths[field] = assetPath;
  }

  final hasNormal = (assetPaths['cardNormal'] ?? '').isNotEmpty;
  final hasGold = (assetPaths['cardGold'] ?? '').isNotEmpty;
  final expectedFlags = <String, dynamic>{
    'hasCreatureCard': hasNormal || hasGold,
    'hasGoldCreatureCard': hasGold,
    'hasSelectableCardVariants': hasNormal && hasGold,
    'defaultCardVariant': hasNormal
        ? 'normal'
        : hasGold
        ? 'gold'
        : null,
  };
  for (final entry in expectedFlags.entries) {
    if (creature.containsKey(entry.key) && creature[entry.key] != entry.value) {
      _invalid('$path: ${entry.key} does not match the available card assets');
    }
  }
}

String _entryId(dynamic value, String path, String game) {
  if (value is! Map<String, dynamic>) _invalid('$path: expected an object');
  final id = value['id'];
  final name = value['name'];
  if (id is! String ||
      !_idPattern.hasMatch(id) ||
      !id.startsWith('${game}_') ||
      value['game'] != game ||
      name is! String ||
      name.trim().isEmpty ||
      value['tier'] is! int) {
    _invalid('$path: invalid ID, game, name or tier');
  }
  // These fields are optional in historical records, but never switch shape.
  for (final key in ['attacks', 'locations', 'loot', 'advancedLootTable']) {
    if (value[key] != null && value[key] is! List) {
      _invalid('$path: $key must be an array');
    }
  }
  return id;
}

/// Compares a validated candidate to a separately retained catalog baseline.
Map<String, List<String>> compareCatalog(
  Directory baseline,
  Directory candidate,
) {
  final before = validateCatalog(baseline);
  final after = validateCatalog(candidate);
  return {
    'added': after.keys.where((key) => !before.containsKey(key)).toList()
      ..sort(),
    'removed': before.keys.where((key) => !after.containsKey(key)).toList()
      ..sort(),
    'modified':
        before.keys
            .where(
              (key) =>
                  after.containsKey(key) &&
                  before[key]!.readAsStringSync() !=
                      after[key]!.readAsStringSync(),
            )
            .toList()
          ..sort(),
  };
}

/// Writes a byte-identical export to a new sibling staging directory; never
/// edits canonical inputs, replaces an existing export, or writes inside them.
void exportCatalog(Directory source, Directory requested) {
  final files = validateCatalog(source);
  final destination = Uri.file(
    requested.absolute.path,
  ).normalizePath().toFilePath();
  final parent = Directory(File(destination).parent.resolveSymbolicLinksSync());
  final name = File(destination).uri.pathSegments.last;
  final resolved = '${parent.path}/$name';
  final canonical = source.resolveSymbolicLinksSync();
  if (resolved == canonical ||
      resolved.startsWith('$canonical/') ||
      FileSystemEntity.typeSync(resolved, followLinks: false) !=
          FileSystemEntityType.notFound) {
    _invalid('Export must be a new directory outside the canonical catalog');
  }
  final stage = parent.createTempSync('.aphidex-catalog-');
  try {
    for (final entry in files.entries) {
      final target = File('${stage.path}/${entry.key}');
      target.parent.createSync(recursive: true);
      entry.value.copySync(target.path);
    }
    validateCatalog(stage);
    if (FileSystemEntity.typeSync(resolved, followLinks: false) !=
        FileSystemEntityType.notFound) {
      _invalid('Export destination already exists');
    }
    stage.renameSync(resolved);
  } finally {
    if (stage.existsSync()) stage.deleteSync(recursive: true);
  }
}

void main(List<String> args) {
  final source = Directory(catalogRoot);
  try {
    if (args.isEmpty || (args.length == 1 && args.first == '--check')) {
      stdout.writeln(
        'Validated ${validateCatalog(source).length} canonical catalog files.',
      );
    } else if (args.length == 2 && args.first == '--export') {
      exportCatalog(source, Directory(args[1]));
      stdout.writeln('Exported the canonical catalog to ${args[1]}.');
    } else if (args.length == 2 && args.first == '--compare') {
      final changes = compareCatalog(Directory(args[1]), source);
      stdout.writeln(jsonEncode(changes));
      if (changes.values.any((files) => files.isNotEmpty)) exitCode = 1;
    } else {
      _invalid(
        'Usage: dart tool/generate_creature_assets.dart [--check | --export NEW_DIRECTORY | --compare BASELINE]',
      );
    }
  } on FormatException catch (error) {
    stderr.writeln(error.message);
    exitCode = 1;
  } on FileSystemException catch (error) {
    stderr.writeln(error);
    exitCode = 1;
  }
}
