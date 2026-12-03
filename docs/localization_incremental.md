# Incremental localization (candidate workflow)
Requires only Python from DevKit's cloud profile. From Aphidex root run
`python3 tool/l10n_incremental.py coverage` and `python3 -B -m unittest discover -s tool/tests`.

- Capture `inventory` JSON for a reviewed revision. `delta PREVIOUS.json`
  reports stable/contextual keys that were added, changed or removed. Keep
  snapshots in approved project storage, not in third-party providers.
- Translation memory schema 1: locale (e.g. pt-BR), entries mapping
  source keys to source_sha256, context, status (pending/draft/approved),
  translation and reviewed_by. Use exact context and NFC source hash. Run
  `validate MEMORY.json`; add `--strict` when coverage is ready.
- `protect-json SOURCE CANDIDATE EDITABLE_PATHS` checks JSON schema shape,
  IDs, paths, numbers, unchanged noneditable values and placeholders before
  accepting a translated overlay. Editable paths are a JSON array of locator
  arrays, with integer indexes for lists. Preserve and test index/detail parity.
- Reuse DevKit's optional localization command as a single entry point when
  available, with this tool keeping Aphidex's extraction rules. The project
  still works without DevKit installed.

Scope: static UI dictionary, allowlisted creature text and shared G2 names.
Dynamic Dart branches, native resources, map and some specialized presentation
paths are not covered yet. ICU validation recognizes only named arguments and a
conservative plural/select subset. Unsupported syntax is a manual review
blocker. Do not equate strict success in this inventory with app-wide
localization completeness. No locale or app assets are written by this tool.
