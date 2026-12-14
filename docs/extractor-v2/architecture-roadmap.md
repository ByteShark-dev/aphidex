# Arquitectura preliminar y Fase 2

## Módulos y contratos

| Módulo | Contrato de salida/entrada |
|---|---|
| Game Reader | `GameSource(game, build, containerRoots, versionProfile, keyRef, mappingRef)`; monta PAK/IoStore y carga un asset/objeto pedido, no dump masivo. Secretos se resuelven desde almacenamiento local. |
| Maine / Augusta adapters | Definen version container, reglas de paths y diferencias por juego; retornan objetos tipados más evidencia. No mezclan IDs entre juegos. |
| Asset Index / Asset Graph | Índice SQLite de packages/exports y edges técnicos, con digest/schema/build. Consulta por path, clase, nombre, tabla y refs. |
| Extractor v1 Adapter | Convierte exports CUE4Parse a JSON normalizado equivalente al proveedor FModel; conserva shape, fields, paths, IDs, provenance y errores consumidos por v1. |
| Localization Resolver | Emite `TextCandidate(id, locale, namespace, key, sourceText, value, origin, status)` y deja unknown/fallback explícitos; no decide traducción oficial. |
| Graphics Engine | Recibe `AssetRef`; devuelve recurso normalizado y manifest con source, hash, formato, dimensión, alpha, método de composición y estado. |
| Incremental Diff Engine | Compara snapshots por build/IDs, hashes de package/row y refs; informa añadidos, removidos, modificados e impacto inverso. |
| Catalog Validator | Valida schema, stable ID, locale, índice/detalle, referencias de imagen, estadísticas/provenance y delta frente a snapshot canónico; modo predeterminado read-only. |
| Update Orchestrator | Coordina `inventory`, `inspect`, `extract`, `diff`, `validate`, `measure`; escribe manifiestos intermedios fuera del catálogo runtime hasta aprobación editorial. |
| DevKit Integration | Preflight de host, rutas locales ignoradas, versión/config efectiva y métricas; no guarda secrets ni mueve archivos de juego. |

Intercambio recomendado: JSON Lines UTF-8 para eventos/manifestes acotados y JSON versionado para batch por dominio; TSV para comparar labels humanos. Cada dato lleva `game`, `build`, `sourceAsset`, `sourceField/row`, `resolver`, `confidence` y revisión. Binary graphics viven fuera del JSON, referidas por ruta relativa y SHA-256.

Rutas: (1) CUE4Parse como lector normal; (2) FModel como respaldo/manual para aislar problemas de decode/propiedad; (3) UE4SS solo para valores que dependan de ejecución/cultura/estado del mundo. Owner input se solicita solo después de aislar un caso no resoluble por datos instalados.

## Roadmap

1. **Fase 1C, completada parcialmente**: CLI C# read-only con CUE4Parse para ambos juegos. Muestras de Blueprint, variante, equipamiento y tabla. G1 obtuvo paridad completa en tres paquetes; G2 probó montaje, pero la pareja build 0.5 local/export 0.6 impide aceptar paridad completa. Metadata JSON de tres texturas coincide, sin conversión a píxeles.
2. **Siguiente POC cuando se disponga de build alineado**: volver a comparar exports G2 de 0.5 o conseguir paquetes originales G2 0.6; escoger un objeto de bestiario reciente, tabla y gráfico. Resolver dependencia segura de conversión antes de probar píxeles y alpha.
3. Criterios pendientes: referencias hard/soft identificadas, stable ID crosswalk sin join por nombre, cache hit selectivo, outputs reproducibles, adaptador v1 formal y validación read-only del catálogo.
4. **Fase 2, consolidada**: detección Steam G2, mapping compatible probado, snapshots y cache SQLite. El branch se preserva como metadata, mientras cache y comparador usan identidad de contenido/mapping. Se pueden comparar builds históricos de la misma rama por snapshot ID; otra rama requiere que su snapshot haya sido observado, no una instalación separada obligatoria.
5. **Fase 2B, grafo/diff selectivo implementado**: packages, exports, propiedades, filas de DataTable y referencias serializadas se guardan por snapshot. Añadir adaptador v1 y diffs con builds reales tras capturar snapshots consecutivos; no promover datos a runtime.
6. Después de aceptar equivalencia contra build alineado, portar un dominio v1 al proveedor directo; no migrar otros dominios hasta QA de datos.

## Fase 2 — ejecución local

El módulo `tool/game-reader-poc/phase2.py` utiliza Python estándar (VDF, SQLite, SHA-256) y el CLI .NET de CUE4Parse:

```sh
python3 tool/game-reader-poc/phase2.py detect
python3 tool/game-reader-poc/phase2.py snapshot
python3 tool/game-reader-poc/phase2.py compare SNAPSHOT_ANTERIOR SNAPSHOT_ACTUAL
python3 tool/game-reader-poc/phase2.py diff SNAPSHOT_ANTERIOR SNAPSHOT_ACTUAL
python3 tool/game-reader-poc/phase2.py graph 'Releases/Release_0_6_0/Blueprints/Creatures/Termites/BP_Termite_King_Bestiary' --game grounded2 --depth 2 --limit 40
python3 tool/game-reader-poc/phase2.py inspect '/Game/Package.Export' --game grounded2 --fields Health,Damage
python3 tool/game-reader-poc/phase2.py walk '/Game/Package.Export' --game grounded2 --reverse --depth 2 --limit 40
python3 tool/game-reader-poc/phase2.py impact '/Game/Package' --game grounded2 --depth 2 --limit 40
python3 tool/game-reader-poc/phase2.py search Termite --game grounded2 --limit 20
python3 tool/game-reader-poc/phase2.py unresolved --game grounded2 --limit 50
python3 tool/game-reader-poc/phase2.py status --game grounded2
```

`detect` descubre el manifiesto Steam del AppID Grounded 2 (2661300) a partir de Steam roots conocidas/locales y `libraryfolders.vdf`; lee `UserConfig.BetaKey` y `buildid`. BetaKey vacío/`public` se clasifica como `stable`, `public_test_build` como esa rama; una rama desconocida o varias instalaciones sin selección privada se rechazan. Los metadatos branch/build no se infieren del nombre de carpeta. Layouts reconocidos: `Augusta/Content/Paks` y `Content/Augusta/Content/Paks`.

La selección de mapping busca `.usmap` solo en el `Augusta/Binaries` de la instalación detectada y en candidatos ya declarados en configuración local. Requiere magic USMAP, perfil Unreal explícito, release compatible/único y lectura real de muestras CUE4Parse. La prueba actual consulta un Blueprint de criatura, una DataTable, un Blueprint de equipamiento y, si hay paquete marcado con release superior al mapping, una muestra de ese release. Si falta mapping único o fallan las sondas, la extracción semántica queda bloqueada. Rutas, Steam library y cache DB viven en `device.local.json` ignorado.

SQLite guarda `snapshots` con branch/build internos/source fingerprint/mapping digest y `snapshot_files` / `snapshot_assets` con las listas de cada ejecución. El branch no identifica por sí solo un contenido: snapshots de la misma rama con builds distintos coexisten; snapshots de diferentes ramas se pueden comparar mediante sus IDs. El fingerprint excluye branch y build, y el package index puede reutilizarse cuando coincidan los nombres de contenedores y sus SHA-256. El hash por ruta se reusa cuando size, mtime, ctime e inode coinciden; si el archivo cambia de instalación o firma, se vuelve a leer.

`compare` compara rutas de assets y hashes de containers para ramas o IDs. `diff` añade comparaciones de exports, hashes canónicos por propiedad, filas y relaciones, pero solo en paquetes escaneados de ambos snapshots. Cambios de contenedor y cambios semánticos se clasifican por separado. G2 activo no necesita instalar otra rama; se guarda otro snapshot después de que Steam actualice el build. La comparación entre ramas queda disponible si existen snapshots verificables de ambas.

La capa `Asset Graph` vive en `asset-graph.md`. El comando `graph` expande bajo demanda con límites; `inspect` consulta los valores seleccionados directamente desde el package; `search`, `walk --reverse`, `impact`, `unresolved` y `status` consumen el índice limitado. `walk --format graphml` exporta un subgrafo acotado. Imports/exports, class parent y rutas de referencias son hechos técnicos; las referencias cuyo tipo hard/soft no se puede distinguir quedan `unclassified`.

Medidas verificadas en esta estación: snapshot inicial G2 (5 contenedores, 18,760,804,285 bytes, 74,888 `.uasset/.umap`) tardó 441.88 s; repetición reutilizando los cinco hashes y el índice tardó 60.35 s. Consulta inicial del grafo G2 de Termite King (8 packages, 40 nodos límite) tardó aproximadamente 11 s; la repetición exacta retornó del query cache. Primera consulta del grafo Maine incluyó el hash inicial de contenedores y tomó aproximadamente 212 s; el recorrido repetido con hashes reutilizados tomó aproximadamente 6 s. Son medidas de esta estación/build, no porcentajes ni proyecciones.

## Bloqueos pendientes

- El mapping activo del perfil UI de FModel sigue desconocido porque no se recuperó la configuración de Windows.
- La conversión gráfica espera una dependencia revisada sin advisories activos.
- Para diffs reales de cambios internos G2 hacen falta dos builds consecutivos observados y reescanear el mismo paquete en ambos snapshots. Pruebas actuales de valor numérico, adiciones/bajas de propiedades, filas, edges, ciclos y caché son fixtures sintéticos.
- El grafo de criaturas consultado aún no resuelve localización y gameplay completo; véase cobertura concreta en `asset-graph.md`.

## Métricas de recursos

Escribir un `run-metrics.json` por ejecución con duración total/por etapa, bytes de source/output, packages solicitados/parseados, objetos/archivos emitidos, errores/retries, items y bytes reutilizados de caché, fingerprint/build, minutos de intervención humana anotados, bytes enviados a Codex y tokens solo si la plataforma los reporta. Mantener baseline v1 con la misma muestra/build. No inferir ahorro de tokens a partir de tamaño de archivo; reportar cada medida observada sin extrapolar.

## Fase 3 — Data Engine

`tool/game-reader-poc/data_engine.py` mantiene providers de FModel histórico y CUE4Parse por lotes, materializa paquetes bajo demanda y conecta el slice de criaturas/combate de Grounded 2 al normalizador existente v5.1.1. `game_knowledge_registry.json` registra reglas, clases, tablas y evidencia mediante referencias; no duplica reglas de negocio. Los comandos `coverage`, `extract`, `inspect` y `unresolved` producen resúmenes compactos. La baseline semántica y las métricas quedan en staging SQLite local, separadas del catálogo.

La muestra Termite King procesó 17 paquetes (~37.1 MB, ~47.7 s); su repetición reutilizó los 17 paquetes (~5.1 s). Fue extracción parcial. Las exportaciones históricas FModel no corresponden al mismo conjunto de filas/build, así que no se reclama paridad semántica completa. Grounded 1 carece de normalizador v1 identificado y sigue bloqueado para adaptación semántica. Los demás dominios G2 están registrados, aún no conectados. Véase [data-engine.md](data-engine.md).

## Fase 3B — cobertura estructural compartida

La matriz automatizada (`tool/game-reader-poc/structure_matrix.py`) compara las formas de todas las filas de Bestiary y CharacterData y sigue las 55 claves Bestiary compartidas hasta sus referencias `Creature` en Maine/Augusta (54 paquetes únicos por juego). El core compartido mantiene digest/formas/refs sin valores; los adaptadores resuelven perfiles separados. La corrida identificó clases idénticas, equivalentes y parciales y objetos por defecto equivalentes/parciales. Baseline y exports selectivos permanecen en scratch local. No se transfieren valores de stats ni se infiere disponibilidad jugable. `TermiteKingOGRE` falta como fila primaria en el snapshot actual; inmunidades permanece desconocido cuando los efectos clasificables no se resuelven. Detalle: [structural-compatibility.md](structural-compatibility.md).
