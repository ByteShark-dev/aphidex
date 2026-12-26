"""Índice local de relaciones del catálogo y perfiles G2 ya normalizados."""
import argparse
import json
from pathlib import Path

ROOT = Path('assets/data')
OUT = ROOT / 'creature_effect_relations_v1.json'


def build():
    native = json.loads((ROOT / 'weapon_models_v2/g2_variant_profiles.json').read_text())
    by_effect = {}
    seen = set()

    def add(effect, creature, scope, variant, kind, value, origin, conditional=False):
        if not isinstance(effect, str) or not effect:
            return
        effect = effect.lower()
        if effect == 'general':
            effect = 'generic'
        row = [creature, scope, variant, kind, value, origin, conditional]
        key = (effect, *row)
        if key not in seen:
            seen.add(key)
            by_effect.setdefault(effect, []).append(row)

    def catalog_rows(d, cid, scope, variant):
        for field, kind in [('resistancesV2', 'resistance'),
                            ('resistances', 'resistance'),
                            ('damageWeaknesses', 'weakness'),
                            ('elementalWeaknesses', 'weakness'),
                            ('weaknesses', 'weakness')]:
            for row in d.get(field, []) or []:
                if not isinstance(row, dict):
                    continue
                for typ in row.get('damageTypes', [row.get('type')]):
                    if typ and isinstance(row.get('percent', row.get('bonusPct')), (int, float)):
                        add(typ, cid, scope, variant, kind,
                            row.get('percent', row.get('bonusPct')), 'catalog')
        for typ in d.get('immunities', []) or []:
            if isinstance(typ, str):
                add(typ, cid, scope, variant, 'immunity', None, 'catalog')

    def native_rows(profile, cid, scope, variant):
        for row in profile['statuses']:
            if row['kind'] != 'DamageReduction' or not isinstance(row['value'], (float, int)):
                continue
            value = row['value']
            if value == 1:
                continue
            kind = 'resistance' if value < 1 else 'weakness'
            for typ in row['types']:
                add(typ, cid, scope, variant, kind, abs(1-value)*100,
                    'native_' + row['origin'], row['conditional'])

    for file in sorted((ROOT / 'creatures/en/details').glob('g[12]_*.json')):
        d = json.loads(file.read_text())
        cid = d['id']
        catalog_rows(d, cid, 'base', '')
        for v in d.get('encounterVariants', []):
            vid = v['id']
            p = native['encounters'].get(cid + ':' + vid)
            if p is None:
                catalog_rows(v, cid, 'encounter', vid)
            else:
                native_rows(p, cid, 'encounter', vid)
        for v in d.get('infusions', []):
            vid = v['id']
            p = native['infusions'].get(cid + ':' + vid)
            if p is not None:
                native_rows(p, cid, 'infusion', vid)
            elif not any(k.startswith(cid + ':') for k in native['infusions']):
                catalog_rows(v, cid, 'infusion', vid)
    return {'schema': 1, 'effects': {k: sorted(v, key=lambda r: tuple(str(x) for x in r))
                                     for k, v in sorted(by_effect.items())}}


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    result = json.dumps(build(), ensure_ascii=False, separators=(',', ':')) + '\n'
    if args.check:
        if OUT.read_text() != result:
            raise SystemExit('Índice desactualizado')
    else:
        OUT.write_text(result)
