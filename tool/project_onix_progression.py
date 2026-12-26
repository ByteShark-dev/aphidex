#!/usr/bin/env python3
"""Proyecta evidencia de Onix ya preparada al formato de lectura de Aphidex."""

import argparse
import collections
import hashlib
import json
from pathlib import Path


def read(path):
    return json.loads(Path(path).read_bytes())


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def location_key(native_id):
    return hashlib.sha256(native_id.encode()).hexdigest()[:16]


def localized_name(name):
    return {key: value for key, value in name.items() if key in ('en', 'es', 'ru')}


def project(evidence_directory):
    files = [
        evidence_directory / 'onix-recipe-unlock-evidence-20261225.json',
        evidence_directory / 'onix-ngplus-evidence-20261225.json',
        evidence_directory / 'onix-ngplus-progression-evidence-20261225.json',
    ]
    recipes, ng, progression = map(read, files)
    assert recipes['schema'] == 'aphidex-recipe-unlock-evidence-v1'
    assert ng['schema'] == 'aphidex-ngplus-evidence-v1'
    assert progression['schema'] == 'aphidex-g1-ngplus-progression-evidence-v1'
    catalog = read('assets/data/g1_catalog_candidates_v2.json')['items']
    equipment = read('assets/data/g2/equipment.json')['items']

    names = {}
    for item in catalog:
        names[item['nativeId']] = localized_name(item['name'])
        for recipe in item['recipeCandidates']:
            for ingredient in recipe['ingredients']:
                names.setdefault(ingredient['itemId'], localized_name(ingredient['name']))
    for item in equipment:
        names['grounded2:item:' + item['id']] = localized_name(item['name'])

    by_output = {}
    excluded = []
    method_fields = (
        'method', 'sourceItemId', 'nativeResearchLevelOrdinal',
        'researchPointThreshold', 'techTree', 'shopOffer', 'chipItemIds',
        'cost', 'requiredTechTreeUnlocks', 'requiredNewGamePlusTier', 'timedExclusive',
    )
    for game, data in recipes['games'].items():
        by_output[game] = {}
        for row in data['records']:
            if (row['outputResolution'] != 'native_row' or row['cutFlag']
                    or row.get('itemCutFlag') or row['hideInCraftingMenu']
                    or row['visibility'] == 'ERecipeVisibility::Hidden'):
                excluded.append({key: row.get(key) for key in (
                    'recipeId', 'outputItemId', 'outputResolution', 'cutFlag',
                    'itemCutFlag', 'hideInCraftingMenu', 'visibility',
                )})
                continue
            methods = [
                {key: value for key, value in method.items() if key in method_fields}
                for method in row['methods']
            ]
            by_output[game].setdefault(row['outputItemId'], []).append({
                'id': row['recipeId'], 'visibility': row['visibility'], 'methods': methods,
            })

    links = {
        row['nativeId']: row['appId']
        for row in read('assets/data/g1_v2_identity_links.json')['links']
        if row['status'].startswith('verified')
    }
    loot = collections.defaultdict(list)
    for row in ng['g1']['lootEntries']:
        if row['creatureId'] in links:
            loot[links[row['creatureId']]].append({key: row[key] for key in (
                'itemId', 'minNgPlus', 'maxNgPlusRaw', 'qualifier',
                'exactTier', 'sourcePath', 'dropChanceRaw',
            )})

    sites = read('assets/data/g1_unique_item_sources_v2.json')['sites']
    site_ids = {site['id'] for site in sites}
    aliases = {
        source['locationEvidenceId']: site['id']
        for site in sites for source in site['sources']
    }
    aliases.update({site_id: site_id for site_id in site_ids})
    conditions = collections.defaultdict(list)
    for row in ng['g1']['explicitWorldConditions']:
        site = aliases.get(location_key(row['markerId']))
        if site in site_ids and row.get('minNgPlus'):
            conditions[site].append({
                'minNgPlus': row['minNgPlus'], 'qualifier': row['qualifier'],
                'sourceId': row['markerId'], 'itemId': row.get('placedItemId'),
            })
    for row in ng['g1']['verifiedApproximateConditionalItemSources']:
        site = aliases.get(location_key(row['locationId']))
        if site in site_ids:
            conditions[site].append({
                'minNgPlus': row['minNgPlus'], 'qualifier': row['qualifier'],
                'sourceId': row['locationId'], 'itemId': row['itemId'],
            })

    markers = {row['id']: row for row in read('assets/data/g2/map.json')['markers']}
    acquisition = {}
    for game, data in recipes['games'].items():
        evidence = data['acquisitionEvidence']
        edges = (evidence.get('sqliteEdges', []) if game == 'grounded1'
                 else evidence.get('alreadyLinkedMapRecords', []))
        index = collections.defaultdict(list)
        for edge in edges:
            if game == 'grounded1':
                location = edge.get('locationId')
                key = aliases.get(location_key(location)) if location else None
            else:
                key = edge.get('locationGuid')
            if not key:
                continue
            entry = {'locationId': key, 'method': edge['method'], 'runtimeConfirmed': False}
            if game == 'grounded2':
                marker = markers.get(edge.get('existingMarkerId'))
                if (marker and marker['targetType'] == 'equipment'
                        and 'grounded2:item:' + marker['targetId'] == edge['itemId']):
                    entry.update(targetId=marker['targetId'], layer=marker['map'])
            index[edge['itemId']].append(entry)
        acquisition[game] = dict(index)

    return {
        'schema': 'aphidex-progression-v1',
        'sourceSha256': {path.name: sha(path) for path in files},
        'excludedRecipes': excluded,
        'sourceRecipeCount': sum(len(game['records']) for game in recipes['games'].values()),
        'recipes': by_output,
        'names': names,
        'lootG1': dict(loot),
        'siteConditionsG1': dict(conditions),
        'acquisition': acquisition,
        'progressionG1': {
            'globalRaw': progression['globalProgressionRaw'],
            'shopOffers': progression['shopOffers'],
            'visualColor': progression['visual']['markerColor'],
            'visualAssetSha256': sha(evidence_directory / 'onix-ngplus-native-tinted-toast-20261225.png'),
        },
    }


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('evidence_directory', type=Path)
    args = parser.parse_args()
    output = project(args.evidence_directory)
    Path('assets/data/progression_v1.json').write_text(
        json.dumps(output, separators=(',', ':'), ensure_ascii=False) + '\n',
        encoding='utf-8',
    )
