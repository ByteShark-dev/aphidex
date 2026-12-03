# Creature catalog: canonical snapshots
The versioned runtime snapshots under assets/data/creatures are the canonical
catalog for the G1 and G2 index/detail pairs that Aphidex reads. The old
assets/data/enemies_g1.json and enemies_g2.json are historical import inputs,
not a way to rebuild the release catalog. Recent imports also update runtime
snapshots directly. The separate G2 runtime datasets (such as map or
equipment) remain authoritative for their respective features.

From the repository root:
- dart tool/generate_creature_assets.dart --check validates without writing.
- dart tool/generate_creature_assets.dart --export NEW_DIRECTORY materializes
  an exact, validated copy. It refuses existing directories and destinations
  inside the canonical catalog. No file in the canonical snapshots is modified.
- dart tool/generate_creature_assets.dart --compare BASELINE_DIRECTORY reports
  added, removed and modified files relative to a saved canonical export. It
  fails on any delta so an intentional import must be reviewed explicitly.

Importer authors: work in a disposable checkout, review the JSON delta by ID
against the current snapshots, and regenerate or explicitly update affected
index/detail pairs for each supported locale. Do not rebuild all locales
from the older enemies JSON. Check for additions, removals and unexpected
changes to IDs, stats, loot or locations before committing. The export test
guards against changing any data when no import is intended. Locale-specific
strings and some historical schemas differ; do not copy an entire English
record over an existing localized record as a shortcut.
