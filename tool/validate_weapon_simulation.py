#!/usr/bin/env python3
"""Validate the packaged simulation inputs and selector references."""
import collections
import json
import pathlib
import struct

ROOT = pathlib.Path(__file__).resolve().parents[1] / 'assets/data/weapon_models_v2'
OPTIONS = ROOT.parent / 'recommendations_v2'

def unpack(path):
    data = path.read_bytes()
    assert data[:4] == b'AXM1', path.name
    size = struct.unpack_from('<I', data, 4)[0]
    assert size <= 64 * 1024 * 1024
    out = bytearray()
    pos = 8
    while len(out) < size:
        flags = data[pos]
        pos += 1
        for bit in range(8):
            if len(out) == size:
                break
            if flags & (1 << bit):
                distance = data[pos] | data[pos + 1] << 8
                count = data[pos + 2] + 3
                pos += 3
                assert 0 < distance <= len(out) and len(out) + count <= size
                for _ in range(count):
                    out.append(out[-distance])
            else:
                out.append(data[pos])
                pos += 1
    assert pos == len(data)
    assert b'/Game/' not in out and b'/mnt/' not in out and b'/home/' not in out
    return json.loads(out)

def main():
    coverage = json.loads((ROOT / 'coverage.json').read_text())
    for game in ('g1', 'g2'):
        options = json.loads((OPTIONS / game / 'options.json').read_text())
        weapons = {w['id']: w for w in options['weapons']}
        manifest = coverage[game]
        ids = set(manifest['models'])
        for contexts in manifest['contexts'].values():
            ids.update(v for v in contexts.values() if v not in manifest['gaps'])
        actual = {p.stem for p in (ROOT / game).glob('*.axm')}
        assert actual == ids, (game, actual ^ ids)
        totals = collections.Counter()
        modeled_weapons = set()
        for id in sorted(ids):
            model = unpack(ROOT / game / (id + '.axm'))
            medium = model['medium']
            assert medium in ('surface', 'underwater')
            assert model['hp'] > 0 and model['plans'], id
            keys = set()
            for plan in model['plans']:
                w = weapons[plan['weapon']]
                modeled_weapons.add(plan['weapon'])
                route = (plan['ammo'], plan['mode'], plan['route'])
                assert any((r['ammo'], r['attack_mode'], r['attack_route']) == route
                           for r in w['routes_by_medium'].get(medium, [])), (id, route)
                key = (plan['weapon'], *route, plan['flavor'])
                assert key not in keys, (id, key)
                keys.add(key)
                assert plan['cycle'] > 0
                if game == 'g1':
                    if w.get('infused'):
                        assert 0 <= plan['rollSet'] < len(model['rollSets'])
                    assert plan['events'] and all(len(e) >= 7 for e in plan['events'])
                    if 'rollSet' in plan:
                        assert set(model['rollSets'][plan['rollSet']]) <= set(options['modeled_roll_pool'])
                else:
                    assert all(0 <= i < len(plan['hits']) for hits in plan['events'].values() for i in hits)
                    assert set(map(int, plan['tiers'])) <= set(w['valid_tiers'])
                    assert all(len(h['variants']) == 16 for h in plan['hits'])
                totals['plans'] += 1
            totals['models'] += 1
        assert set(weapons) - modeled_weapons == set(manifest['weaponGaps'])
        print(game, dict(totals), 'modeled weapons', len(modeled_weapons), 'unresolved', len(manifest['gaps']),
              'context selections', len(manifest['contexts']))

if __name__ == '__main__':
    main()
