# Catálogo y coordinación Onix

Actualizado 2026-12-03 tras integrar los cambios en el orden aprobado. Se conservaron commits de merge de GitHub y las ramas trazables. No se generó release.

| PR | Estado | Resultado y QA relevante |
|---|---|---|
| [#8](https://github.com/ByteShark-dev/aphidex/pull/8) | Merged | Canon runtime protegido; añade validación de imágenes, rutas y flags de tarjetas. Se ejecutó `dart tool/generate_creature_assets.dart --check` (675 archivos) y 4 pruebas focalizadas. No hubo importación intencional ni regeneración de catálogos. Issue #6 cerrado. |
| [#7](https://github.com/ByteShark-dev/aphidex/pull/7) | Merged | Reparación Unicode conservadora. Pruebas para portugués, cirílico, español, emoji, secuencias compuestas, NBSP, idempotencia y fragmentos incompletos (3/3). Auditoría determinista de 214,254 nodos existentes: 0 valores alterados. Issue #5 cerrado. |
| [#3](https://github.com/ByteShark-dev/aphidex/pull/3) | Merged | Límite por grafemas en nombre de perfil; extensión `StringCharacters`, sin dependencia directa ni cambios de pubspec/lock. 3 pruebas focalizadas. Issue #2 cerrado. |
| [#4](https://github.com/ByteShark-dev/aphidex/pull/4) | Merged | Etiqueta rusa de tarjeta de perfil; 21 pruebas focalizadas, sin cambio de dependencias. Issue #1 cerrado. |
| [#9](https://github.com/ByteShark-dev/aphidex/pull/9) | Merged | Infraestructura de inventario/delta incremental; 9 pruebas Python y 1 Flutter. Se documentaron límites del validador plural: no aplica reglas CLDR por locale ni ordinales/offsets/`#`. No se incorporó pt-BR a producción. Sin issue vinculado. |
| [#12](https://github.com/ByteShark-dev/aphidex/pull/12) | Merged | Confirmación editorial del encuentro de O.G.R.R. Diving Bell Spider EN/ES/RU. QA focalizada de 15 pruebas Flutter, 3 de dificultad y test Python sintético de importación. IDs, tarjetas, combate y loot preservados. Sin issue vinculado. |

## Regresión integrada

- `python3 -B -m unittest discover -s tool/tests -v`: 10 pruebas aprobadas.
- `flutter test --no-pub --reporter compact`: 348 pruebas aprobadas.
- `flutter analyze --no-pub lib test`: sin incidencias.
- La validación de catálogo reportó 675 archivos existentes. Las dependencias declaradas y `pubspec.lock` no cambiaron.
- No había checks CI publicados en las cabezas de PR consultadas. Un primer comando focal sin `--no-pub` provocó resolución de paquetes ya declarados y una migración automática de `analysis_options.yaml`; se restauró ese único archivo inmediatamente y el conjunto aceptado se ejecutó después con `--no-pub`.

## Catálogo, generadores e importadores

Los catálogos runtime se mantienen como canon. Los archivos históricos de fuentes continúan siendo insumo de importación controlada, no un generador que deba ejecutarse automáticamente. Los consumidores conocidos son `tool/import_aphidex_1_3.py`, `tool/import_grounded2_v4_4.py` y `tool/import_release_0_6.py`; no se ejecutaron durante esta integración. PR #8 agrega protección para assets y banderas de tarjetas, y conserva el flujo explícito de comparación/check. Las estadísticas deben compararse contra baseline además de validar el esquema, porque un cambio puede ser válido estructuralmente y aun así ser una regresión.

## Issues

- Cerrados por integración: #1, #2, #5 y #6.
- [Issue #10](https://github.com/ByteShark-dev/aphidex/issues/10) permanece abierto y bloqueado por evidencia del propietario: dumps G1/G2 y controles del mismo build/plataforma, cambio de cultura demostrado y provenance oficial. Los 13 TSV históricos no certifican esos criterios. No cerrar todavía.

La selección de PRs para Extractor v2 fue: #8 y #7 son salvaguardas antes de nuevas importaciones; #9 habilita QA incremental de localización con límites conocidos; #3 y #4 son correcciones independientes de perfil/localización UI; #12 es contenido editorial y debe conservar separación de datos confirmados y valores oficiales de gameplay.
