# Catálogo y coordinación Onix

Estado consultado en GitHub el 2026-12-02: PRs #3, #4, #7, #8 y #9 abiertos, draft, no fusionados. No se modificó ningún PR ni issue.

| PR | Cambio descrito | Relevancia para Extractor v2 |
|---|---|---|
| [#3](https://github.com/ByteShark-dev/aphidex/pull/3) | Limita nombre de perfil por grafemas con soporte Flutter y pruebas Unicode | No cambia catálogo ni extracción; útil como arreglo independiente de perfil. |
| [#4](https://github.com/ByteShark-dev/aphidex/pull/4) | Traduce etiqueta de tarjetas de perfil al ruso | No cambia los labels de criaturas del juego; no bloquea v2. |
| [#7](https://github.com/ByteShark-dev/aphidex/pull/7) | Reparación Unicode conservadora compartida, preserva texto válido y no repara fragmentos incompletos | Integrar antes de cualquier ingestión de strings/importación de traducciones. |
| [#8](https://github.com/ByteShark-dev/aphidex/pull/8) | Validador/export seguro; snapshots de índice/detalle canónicos, compare contra baseline | Integrar y revisar antes de ejecutar cualquier generador/importador sobre catálogo. Es protección contra pérdida de IDs/estadísticas/locale y recursos. |
| [#9](https://github.com/ByteShark-dev/aphidex/pull/9) | Inventario/delta de localización, memoria contextual, placeholders y protección JSON con glossary seed | Integrar antes de producir overlays/actualizaciones de localización; su autoría declara huecos en overlays nativos, escenarios inline y presentaciones G2. |

## Orden técnico sugerido (no ejecutado)

1. Rebase/actualizar cada draft sobre `main` actual (`b93fc88`); los cinco declaran una base antigua (`5f427411`). Inspeccionar solapamientos y CI actuales.
2. Integrar #8 después de validar que `--check`, export nuevo y compare protegen los seis pares por idioma y no escriben al canon.
3. Integrar #7 y verificar reparación idempotente/valores válidos. No reparar texto cuyo origen no demuestra mojibake.
4. Integrar #9 tras resolver dependencias/colisiones y verificar que el inventario dinámico sigue ejecutable y que datos oficiales/editoriales siguen separados.
5. #3 y #4 son independientes y se pueden integrar aparte según QA normal; no bloquean el extractor.

No se recomienda fusionar aquí: la decisión requiere revisión de CI y diffs contra la rama actual. Mantener IDs estables, paridad índice↔detalle, estadísticas existentes, assets locales y provenance al actualizar imports.

## Issue #10 — pt-BR

[Issue #10](https://github.com/ByteShark-dev/aphidex/issues/10) está abierto y marcado bloqueado por owner input. Solicita dumps privados de G1/G2 pt-BR y controles EN/es-MX del mismo build, requests/crosswalk y plataforma/build; prohíbe adjuntar archivos de juego, secretos y paths. Para G2 pide comprobar que el bestiario cambie de idioma y ejecutar el dumper por cultura; `aphidexdumpall` no acredita cultura porque puede conservar la tabla previa. G1 usa perfil Maine y extractor separado. Criterios: UTF-8, etiqueta real pt-BR vs fallback, join por stable ID/campo, faltantes/ambiguos/duplicados reportados, nombres oficiales separados de overrides editoriales y cobertura revisada.

La instalación Augusta sí conserva TSV UE4SS: 433 claves y estado `ok` por cada una de 13 culturas; las keys de pt-BR/EN/es-MX coinciden con el request list y 424 valores pt-BR difieren del control EN. No se puede demostrar con esos TSV el build, plataforma ni que se haya cambiado el idioma dentro del menú antes de cada dump. La exportación G1 y sus controles de mismo build no se validaron. Issue #10 sigue bloqueado y no debe cerrarse por tener `.locres`, filas `ok` o diferencias de texto sin la provenance pedida. Un lector directo puede reducir intervención, pero debe satisfacer los controles del mismo build antes de cierre o rollout.
