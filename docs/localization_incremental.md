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

## Preparación pt-BR para 1.5.0

El idioma está habilitado para QA tras la revisión editorial y el gate de
integración. Las memorias de `tool/l10n` conservan procedencia, contexto y
huellas. Las aprobaciones son revisiones editoriales asistidas y carecen de
certificación lingüística humana.

Desde la raíz del proyecto, usando la ruta del SDK Flutter registrado:

```sh
python3 -B tool/pt_br_localization.py validate
python3 -B tool/pt_br_localization.py inventory --output /tmp/pt_br_pending.jsonl
python3 -B tool/pt_br_localization.py gate --flutter /opt/flutter/bin/flutter
python3 -B -m unittest discover -s tool/tests -p 'test_pt_br*.py'
```

El gate exige inventario sin pendientes, overlays reproducibles, recursos
nativos registrados y pruebas Flutter focalizadas. Sin `--flutter` queda
bloqueado. La aceptación en tablet y web sigue siendo una tarea de QA.
El inventario versionado `tool/l10n/pt_br_pending.jsonl` conserva los campos
pendientes cuando existen.

La proyección nativa puede reproducirse con el handoff privado autorizado:

```sh
python3 -B tool/pt_br_localization.py project-native --handoff PRIVATE_DIRECTORY --output tool/l10n/pt_br_native.json
```

La herramienta comprueba los cuatro hashes del handoff, los builds, los
snapshots y los hashes de recursos. G1 usa los enlaces de identidad V2
actuales. G2 contrasta los IDs públicos y técnicos con V2, cuyo snapshot de
extracción difiere del snapshot de localización del mismo build. Un nombre
editorial distinto del nativo conserva su identidad editorial. Las recetas y
los efectos compartidos requieren IDs técnicos explícitos. Las correspondencias
ausentes o contradictorias quedan pendientes.

La proyección `tool/l10n/pt_br_item_evidence.json` conserva únicamente
etiquetas, referencias e identidad de la evidencia autorizada de Onix. Su hash
y el de la evidencia original se verifican por separado. Los 185 IDs de
ingredientes G2 cubren 645 referencias mediante coincidencia exacta de ID.
De 214 nombres legacy enlazados, solo 3 coinciden también en inglés. Los 211
restantes conservan la etiqueta nativa como evidencia y la traducción visible
como borrador editorial. Los 37 casos sin enlace exacto, incluidos conjuntos,
mantienen su revisión de identidad pendiente. La etiqueta de
`ToeBiter_Nymph_Buggy` corresponde a `CharacterName` y el sufijo de montura
es editorial. No se modifica la identidad técnica existente.

Para reproducir la proyección sin incorporar el volcado privado:

```sh
python3 -B tool/pt_br_localization.py project-item-evidence --evidence PRIVATE_EVIDENCE.json --output /tmp/pt_br_item_evidence.json
```

Los borradores editoriales se reutilizan únicamente cuando coinciden la
huella de fuente y la familia de campo dentro del mismo juego. Se registra
`reuseFrom` en el inventario y las traducciones contradictorias no se
propagan. La reutilización queda en borrador salvo cuando el donante tiene
revisión editorial explícita de fuente y contexto en la misma familia. En ese
caso se conserva la referencia de revisión. Las etiquetas de objetos nunca
se asignan por similitud de nombres.

La salida de `validate` incluye campos sin traducción y hashes únicos por
superficie. Los hashes únicos globales se cuentan una sola vez aunque aparezcan
en varias superficies. Los borradores y las revisiones de identidad siguen
formando parte del inventario pendiente. Los archivos de preparación no
sustituyen la revisión lingüística y de ejecución del gate.

El validador comprueba hashes de fuente, contexto, marcadores, Unicode y
etiquetas de formato. Las pruebas cubren plurales, rutas dinámicas, navegación,
índices, fichas y catálogos. ES/EN/RU conservan su resolución habitual.

### Recursos y presentación de pt-BR

`python3 -B tool/pt_br_runtime_overlay.py` comprueba los overlays generados.
La opción `--write` los regenera desde la memoria validada. Las fichas e índices
comprueban el texto fuente antes de aplicar los campos de presentación. Las
etiquetas técnicas conservan sus identificadores y los valores numéricos no
se traducen. Los nombres del recomendador y de progresión reutilizan etiquetas
solo cuando coinciden el ID y el texto fuente.

Los recursos de referencia se guardan en
`tool/l10n/pt_br_native_preview/`. Android utiliza
`values-pt-rBR/strings.xml` y el recurso localizable del manifiesto. iOS
registra `pt-BR.lproj/InfoPlist.strings` en el proyecto y en los idiomas
declarados. La selección manual y la resolución del sistema admiten pt-BR.

La evidencia final de Onix se proyecta en
`tool/l10n/pt_br_final_six_evidence.json`. El texto editorial distingue las
filas de ataque y los umbrales de fase de las condiciones de ejecución.
La revisión estática no demuestra el momento efectivo de aparición en juego.

### Lotes editoriales y revisión

Los lotes de fichas se guardan como propuestas editoriales con huella y
contexto de origen. Los nombres y resúmenes no se presentan como etiquetas
oficiales. `tool/pt_br_editorial_batches.py` prepara propuestas deterministas
para vocabularios cerrados y se ejecuta sin escritura por defecto. La opción
`--write` incorpora únicamente claves sin propuesta. La reutilización exige
la misma huella y familia de campo dentro del juego.

El inventario distingue propuestas directas, reutilizadas y etiquetas nativas.
La cobertura de propuestas no equivale a aprobación lingüística. Los textos
fuente incompletos llevan `reviewNote: source_incomplete` y no se pueden aprobar
mientras conserven esa marca. Hay que resolver la fuente antes de aprobarlos.
Los estados de revisión y las comprobaciones de ejecución siguen bloqueando
la activación de pt-BR.

La vista previa resuelve texto insertado por archivo y fuente inglesa. Dos
archivos pueden conservar traducciones distintas de una misma frase. Los
selectores de ajustes, detalle, defensa, MIX.R, códice y combate forman parte
del inventario. Las plantillas interpoladas se resuelven por clave.

Cada aprobación editorial conserva la huella y el contexto revisados. Cuando
se reutiliza una revisión, el validador exige el mismo texto y la misma familia
de campo y conserva la referencia al donante aprobado. Las notas de términos
ambiguos permanecen pendientes hasta aclarar la fuente. La validación técnica
de una etiqueta nativa mantiene su procedencia y no concede aprobación
lingüística automática.

Las revisiones lingüísticas de etiquetas del catálogo se guardan por ID con
las huellas del texto fuente y de la traducción. No modifican la proyección
nativa. Las discrepancias se conservan como notas de revisión y bloquean la
aprobación hasta verificar la denominación correspondiente.

La evidencia adicional de nueve etiquetas y de Tang se conserva en
`tool/l10n/pt_br_verified_terms.json` como una proyección de etiquetas y
referencias por ID. El validador comprueba la huella de la proyección, el
build y el glosario. Tang corresponde a «Acre» como estado y se distingue de
«Azedo» para Sour. Las denominaciones editoriales conservan su identidad.

`python3 -B tool/pt_br_review_batches.py` muestra los cambios de revisión
pendientes del lote explícito. Con `--write` registra las revisiones de
fuente y contexto, incluidas las de equipamiento por ID. Después se regeneran
los overlays y el inventario con los comandos anteriores. La reutilización
conserva el donante y su base de revisión. Estas aprobaciones son revisiones
editoriales de Codex y no acreditan revisión por un hablante nativo.
