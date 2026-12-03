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

Scope: static UI, runtime-derived dynamic English cases, map UI copy,
allowlisted creature text, shared G2 names, Android default string resources
and iOS app names/usage descriptions. The dynamic snapshot is checked against
the executable English implementation during Flutter tests. Use
APHIDEX_DYNAMIC_INVENTORY_OUT with an explicit output path and run
flutter test test/l10n_runtime_inventory_test.dart to regenerate it.
Map copy annotations give display strings stable IDs; coordinates, asset
paths and marker targets remain data rather than translated text.

Remaining gaps include unregistered dynamic scenarios, inline copy outside
the inventoried map screen, specialized G2 presentation overrides and
overlays for target native locales. ICU validation recognizes only named
arguments and a conservative plural/select subset. Unsupported syntax must
be reviewed. Do not equate strict success in this inventory with app-wide
localization completeness. Inventory does not write app assets.

Plural validation is not locale-aware yet: the validator requires the same
selector cases in source and candidate, and requires `other`, but it does not
apply CLDR category rules for English, Spanish, Russian or pt-BR. It does not
validate ordinal categories, ICU offsets or the presence of `#` in each
plural branch. Until that is implemented, a passing signature only proves the
recognized placeholders and branch structure match; it does not prove that a
translation has the correct plural forms for its language. Native review is
required for those cases. pt-BR remains an inventory/glossary candidate and
is not enabled in production by this PR.

## Game terminology
The versioned glossary seed links representative Aphidex IDs to existing game
IDs where available. Empty labels mean no official dump was validated in
this workflow. For a verified label store game/build, locale, original
source/table/row and reference (table ID and string ID if available), clean
text, and review status. Keep Aphidex editorial overrides separate from
official game labels. Never match variants just by localized names and
never treat a failed or fallback dump as official. Review missing/ambiguous
joins before updating any public catalog; keep raw dumps out of Git.
