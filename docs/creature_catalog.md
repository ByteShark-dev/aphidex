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

## Aphidex 1.5.0 — procedencia editorial y peligrosidad

El registro `docs/creature_editorial_1_5_provenance.json` identifica los campos
modificados por ID e idioma, con las huellas anteriores y posteriores y las
referencias de evidencia disponibles. Las huellas de valores se calculan sobre
JSON compacto UTF-8, con Unicode sin escapar. Se comprobaron las fuentes de
traducción y las parejas de índice y detalle antes de aplicar los cambios.

La auditoría de Onix cubrió 80 fichas G1 y 143 registros G2. En G2, 127 de
129 campos coincidentes auditados tenían coincidencia nativa documentada.
Los fragmentos revisados de G1 y el umbral de fase de Masked Fighter se
reescribieron con la evidencia disponible. La descripción de Rust Beetle
se corrigió con la referencia nativa de la build indicada en el registro.
Las coincidencias nativas por sí solas no demuestran procedencia comunitaria.

Se conservan los créditos y enlaces de licencia vigentes. La auditoría de fichas
no acredita independencia completa de mapas, gráficos, equipo, otros textos o
traducciones. Las fuentes comunitarias anteriores siguen documentadas como
referencias históricas de la valoración editorial. La escala pertenece al
autor de Aphidex y es independiente del tier técnico. Se restauró media para
larva, araña tejedora juvenil, cría de araña y pulgón lanudo. Este último
conserva tier 3. Las demás valoraciones permanecen sin recalibrar.
Los tiempos de reaparición describen configuraciones de encuentros y no
confirman la activación efectiva en una partida. El umbral de fase procede
de datos estáticos y su activación en ejecución queda sin verificar.
