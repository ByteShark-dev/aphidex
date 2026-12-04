# Extractor v1 y catálogo Aphidex

## Extractor v1

El extractor v1 vigente es un pipeline Python local, fuera del repo Flutter. Su entrada principal es el árbol `Augusta/Content` exportado por FModel; `main.py` y `run_aphidex_extractor.sh` exponen el pipeline, mientras el launcher `.bat` sirve al flujo Windows. Los módulos se agrupan en `modules/phase1`, `modules/equipment`, `modules/economy`, `modules/builds`, `modules/mixr`, `modules/final` y `tools/`.

**Entrada y salida:** JSON/PNG exportados, JSON de dominios/fases y reportes QA/manifest en directorio local de outputs. El JSON final compacto es el punto de entrada; conserva `schema`, `version`, `status`, `summary`, `domains` y `quality`. Hay `PASS_WITH_SOURCE_WARNINGS`, así que el resultado no es un pase limpio.

**Comportamiento comprobado por código/documentación v1:**

- Reglas de resolución de identidades, bestiario, stats, debilidades/resistencias, ataques, efectos, loot, mapas, disponibilidad, equipo, ammo/recetas, builds y MIX.R.
- Heartbeat visible por etapa (configurable; por defecto 5 s) y fallos propagados por comando hijo.
- Caché general con fingerprint SHA-256 calculado sobre ruta relativa/tamaño/mtime_ns para JSON y gráficos; hit reutiliza todo el pipeline. No es hash del contenido del archivo. Ammo Economy tiene caché incremental adicional.
- SQLite `cache/asset_index.sqlite` guarda path normalizado, raíz, extensión, tamaño y mtime. La implementación solo consulta este índice y no debe tratar su inventario actual como vigente; quedó desactualizado frente a Maine/Augusta.
- Modo `--character` produce evidencia selectiva de rebalanceo sin actualizar la caché completa ni sobrescribir outputs de dominio. Mantener esa propiedad.

### Clasificación para v2

| Parte | Acción recomendada |
|---|---|
| Normalizadores, políticas de dominio, ensambladores, QA, reportes y reglas con procedencia | Reutilizar sin cambios inicialmente; añadir lector nuevo como proveedor |
| Resolución de assets y paths | Adaptar a un `AssetProvider` común; preservar reglas de precedencia y evidencia |
| Inventario SQLite | Ampliar de archivo/export a assets y aristas tipadas; invalidación por huella de paquete/build |
| Caché principal | Ampliar para invalidación por paquete y dependencias; conservar hash de contenido/build cuando esté disponible |
| FModel export masivo como fuente única | Sustituir gradualmente por lecturas selectivas CUE4Parse; mantener fallback FModel |
| Reglas que dependen de runtime, visual QA o comportamiento en mundo | Investigar/usar UE4SS; no inventar desde datos estáticos |

**Conclusión de compatibilidad (Fase 3):** se comprobó un vertical G2 de criaturas/combate que entrega la forma normalizada de `G2Extractor` usando provider FModel histórico o CUE4Parse selectivo. El adaptador importa el normalizador v1 existente; no reimplementa reglas. La compatibilidad está verificada para la muestra parcial Termite King, no para todos los módulos/dominios. El materializado acotado limita los escaneos por patrón del `ExportIndex`; los faltantes se reportan como desconocidos y no como paridad. G1 continúa sin un normalizador v1 adaptado. Detalle y mediciones: `data-engine.md`.

## Importadores y consumidores

Consumidores localizados en el repo actual: `tool/import_aphidex_1_3.py`, `tool/import_release_0_6.py`, `tool/import_grounded2_v4_4.py`, `tool/import_combat_recommendations.py`, `tool/import_weapon_properties.py` y `tool/generate_creature_assets.dart`. Cada uno resuelve una fuente distinta y conserva campos editoriales/históricos de forma diferente. No deben unificarse a ciegas.

El runtime carga el catálogo mediante `lib/data/enemy_repository.dart`; hay cobertura relacionada en `test/creature_asset_generation_test.dart`, `test/enemy_repository_optimized_test.dart`, `test/aphidex_1_3_data_test.dart` y las pruebas de integración de catálogo. El test set se inspeccionó por referencias, pero no se ejecutó en Fase 0. En el extractor externo, los validadores están en `validate_aphidex_extractor_v1.py` y `tests/test_texture_resolution.py`; `report_aphidex_differences.py` y `generate_gap_analysis.py` consumen outputs e índice.

Riesgos verificados:

- El generador actual elimina el árbol de `assets/data/creatures`, canonicaliza y modifica `assets/data/enemies_g1.json`/`enemies_g2.json`, y luego recrea índices/detalles en `en`, `es`, `ru`. Puede borrar datos que no estén representados en sus fuentes; PR #8 propone por defecto validar snapshots y exportar solo a destino nuevo.
- `tool/import_grounded2_v4_4.py` contiene limpieza de imágenes no referenciadas (`unlink`) y rutas heredadas de FModel/UE4SS. Requiere ejecución aislada y revisión explícita de los efectos de escritura antes de usarlo.
- `tool/import_aphidex_1_3.py` mezcla fuentes técnicas, snapshots históricos, overrides editoriales y capturas. Reutilizar sus reglas, no sus rutas hard-coded.
- Los IDs de runtime aparecen en pares índice/detalle: `assets/data/creatures/<locale>/index_g1|g2.json` y `details/<id>.json`. El usuario depende de paridad y rutas de assets locales.

## Catálogo y origen de datos

El catálogo runtime actualmente tiene 80 entradas G1 y 143 G2 por locale para `en`, `es` y `ru`. `assets/data/enemies_g1.json` contiene `id`, `speciesKey`, ataques, estadísticas, loot, weakpoints, resistencias, entorno e interacción; G2 añade `technicalId`, `bestiaryId`, `dataRevision`, variantes/contexto, transformaciones de loot, efectos especiales y más campos. Estos nombres son esquema observado, no aprobación de cada valor.

Hasta que PR #8 se integre y se verifique en `main`, tratar los pares runtime existentes como snapshots que deben preservarse y `enemies_g*.json` como input histórico/editorial que no se regenera automáticamente. Separar en futuras cargas: dato técnico con source/build/path/row, texto oficial del juego con locale y referencia, y override editorial Aphidex con revisión/autoría propias. Mantener stable ID y hacer diffs por ID, no por nombre localizado.
