# Aphidex Extractor v2 — índice de continuidad

**Estado:** operativo con cobertura parcial. La validación entre builds reales de Maine, Augusta Stable y `public_test_build` sigue pendiente. El extractor v1 de Grounded 2 se conserva como fallback histórico hasta verificar la siguiente actualización real.

Reconocimiento técnico realizado el 2026-12-02 y actualizado con la POC acotada de Fase 1C. La POC vive en `tool/game-reader-poc/`; esta documentación no contiene paquetes del juego, mappings, claves, rutas del dispositivo ni dumps.

## Cómo retomar

1. Leer este índice y luego solo el documento relacionado con el cambio pendiente.
2. Consultar `device.local.json` en esta misma carpeta para rutas de esta estación. Está ignorado por Git; no copiar sus valores a mensajes, issues ni documentación versionada.
3. Reutilizar los exports existentes. No lanzar los importadores históricos sin una revisión puntual: algunos reescriben catálogos y `tool/import_grounded2_v4_4.py` elimina imágenes de tarjetas que no encuentra referenciadas.
4. Marcar cada evidencia con estado: `verified`, `probable`, `unknown` o `blocked`. `coverage.csv` es la matriz consultable.
5. `device.local.json` conserva solo configuración específica de estación y está ignorado por Git. No copiar sus rutas a documentación o mensajes.
6. La POC de lectura y la infraestructura de snapshots no sobrescriben exports ni archivos del juego.

## Documentos

- [operations.md](operations.md): CLI estable del proyecto, flujo compacto para Codex, estado por dispositivo y QA integral de Fase 7.
- [licenses.md](licenses.md): inventario de licencias de las dependencias .NET efectivamente restauradas y obligaciones de redistribución.
- [environment.md](environment.md): host, DevKit, repositorio, herramientas y exportaciones.
- [fmodel-cue4parse.md](fmodel-cue4parse.md): perfiles, formatos, mappings y compatibilidad del lector.
- [extractor-v1-catalog.md](extractor-v1-catalog.md): pipeline v1, entradas/salidas, caché, consumidores y riesgos del catálogo.
- [localization-graphics.md](localization-graphics.md): idiomas, dumper, FText, recursos y capturas.
- [graphics-engine.md](graphics-engine.md): motor gráfico, extracción por lotes, validación PNG y almacenamiento híbrido de Fase 5.
- [update-engine.md](update-engine.md): orquestación incremental, detección de builds, staging privado, reanudación y resultados de Fase 6.
- [asset-graph.md](asset-graph.md): esquema SQLite y cobertura observada del grafo técnico Fase 2B.
- [data-engine.md](data-engine.md): adaptador de entrada v1, Game Knowledge Registry, baseline semántica y cobertura funcional de Fase 3.
- [structural-compatibility.md](structural-compatibility.md): matriz automatizada Maine/Augusta, comparación de filas y paquetes de criaturas compartidos, más hallazgos de Fase 3B.
- [onix-prs.md](onix-prs.md): estado observado de PR #3/#4/#7/#8/#9 e Issue #10.
- [architecture-roadmap.md](architecture-roadmap.md): contratos, comandos, snapshots históricos y límites de Fase 2B.

## Alcance y privacidad

Los nombres de proyectos Unreal y las referencias de código se documentan como metadatos técnicos. No guardar aquí valores de AES, contenido de mappings, rutas locales, JSON de paquetes ni traducciones sin validar. La publicación externa sigue sujeta a la licencia source-available de Aphidex y a los derechos de terceros; los datos y recursos de los juegos no se redistribuyen como parte de esta investigación.

## Estado al cierre

- Fase 0 consolidada en commit independiente; documentación revisada para evitar rutas del dispositivo, claves, mappings o dumps privados.
- Fase 1A: PR #8, #7, #3, #4, #9 y #12 integrados en `main`; QA focalizada y regresión completa aprobadas. Issues #1, #2, #5 y #6 cerrados; Issue #10 permanece bloqueado por evidencia del propietario.
- Entorno: JDK Temurin 21 recuperado desde la instalación existente en la configuración privada del DevKit; preflight Linux sin bloqueos. .NET SDK 10.0.404 aislado por usuario.
- CUE4Parse `1.2.2.202612` funciona en lectura directa con `net10.0`. El proyecto POC fija solo CUE4Parse core; la ruta de conversión gráfica está excluida hasta resolver advisories de su dependencia ImageSharp.
- Grounded 1 y Grounded 2 originales y exports están disponibles. Se verificaron cuatro mappings lógicas `.usmap`; Fase 3D valida el mapping 3178075 para el snapshot Steam Augusta 0.6.
- Lectura directa: verificada en muestras de Maine y Augusta instalados. La paridad G1 es exacta en tres paquetes de entidades y tres texturas; G2 solo en algunas muestras por diferencia entre el build instalado 0.5.0.1 y los exports FModel 0.6.0.0.
- FModel se conserva como respaldo y referencia. Su configuración UI/perfil activo sigue sin recuperarse, por lo que no se puede certificar que el mapping de `Ordenar` fuera el perfil activo de FModel.
- Fase 2: detector Steam de G2 y cache SQLite implementados. La instalación Steam activa detectada es `public_test_build`, build `26399478`. Rama, Steam Build ID, release interno, mapping y huellas de contenedores se almacenan por separado; misma rama y builds consecutivos son comparables. No hace falta instalar otra rama por separado.
- Mapping del snapshot `public_test_build`: 3178075, Unreal 5.7.4, Release 0.6.0.0 y engine `GAME_UE5_7`; la lectura dinámica confirma su huella contra el snapshot. Se validaron múltiples estructuras y tres OGRR Blueprints. Véase [fmodel-cue4parse.md](fmodel-cue4parse.md).
- Reutilización: primer índice 441.88 s; repetición con las cuatro sondas finales 60.35 s. Reutilizó cinco hashes de contenedores y el índice de 74,888 assets. Mediciones de esta estación/build, sin extrapolar ahorro.
- Fase 2B: SQLite guarda grafo técnico expandido bajo demanda; diff compara propiedades, filas, objetos y relaciones solo donde ambos snapshots tienen los paquetes escaneados. Los restantes quedan desconocidos. Consolidada en commit `b0a3a15`.
- Pruebas locales: grafo del Bestiary Spider Maine (7 packages) y Termite King Bestiary Augusta (8 packages al límite configurado); la tabla `DT_StatusEffects` produjo 64 filas. La muestra de criatura recorre animación/mallas/materiales/texturas. No encontró edges comprobados a loot, ataques, valores de stats o StringTables; esa cobertura sigue parcial, sin inferirla.
- Primera huella/construcción del grafo Maine tomó aprox. 212 s; con SHA almacenados una repetición tomó aprox. 6 s. Una consulta exacta de grafo G2 reutiliza el resultado local. No se deserializaron los 74,888 assets indiscriminadamente.
- El diff real entre dos builds está implementado; para reportar resultados de gameplay hacen falta snapshots de builds diferentes y escanear los mismos paquetes en ambos. Las pruebas semánticas actuales usan fixtures sintéticos.
- QA focalizada de Fase 2B: 17 pruebas unitarias locales pasan; `py_compile`, integridad SQLite y consulta exacta desde la caché verificados. El CLI C# construyó previamente con 0 errores y una advertencia de metadatos de una dependencia.
- Consolidación de Fase 2: commit `9e8c831`.
- Fase 5 Graphics Engine: CUE4Parse-Conversion decodifica PNG para snapshots Maine/Augusta; 22 tarjetas normales y 21 doradas por juego, hasta ocho iconos y seis/ dos recursos de mapa indexados en los lotes verticales acotados. Dimensiones, alfa y PNG se validan; el diff, caché, archivo y restauración están disponibles. La comparación de píxeles con FModel del mismo build sigue sin referencia equivalente. Detalles en [graphics-engine.md](graphics-engine.md).
- El SQLite activo continúa en SSD; se hizo respaldo consistente por API SQLite en Toshiba y se mantuvieron los originales. Uso asignado medido: 3,051,581,440 bytes dentro del presupuesto inicial de 5 GB.
- Issue #10 y oficialidad de localizaciones pt-BR siguen bloqueados por procedencia y evidencia del build/cultura.

## Fase 4 — Localization Resolver

- El CLI de localización está en `tool/game-reader-poc/localization_engine.py` y el acceso CUE4Parse a `.locmeta`/`.locres` en `Program.cs`. Usa Asset Index como lista acotada de tablas fuente y persiste identidades, resultados, cobertura y ejecuciones en SQLite por snapshot.
- Fase 4C indexó los 83 `StringTableBundleSet` de Maine/Augusta, resolvió bundles incrementales por tabla y release y completó cobertura por juego/cultura/categoría. Ladybug Saddled `(2,2058)` se recupera desde Augusta Release 0.3; quedan 806 identidades no resueltas en Maine por cultura, y 1,470 ausentes + 2 ambiguas en Augusta por cultura. Requests UE4SS deduplicados están preparados en scratch privado; el Issue #10 sigue abierto. Métricas y excepciones en [localization-graphics.md](localization-graphics.md).
- El SQLite activo, el Asset Index/Graph y el scratch residen en el almacenamiento privado XDG del SSD. El presupuesto inicial es 5,000,000,000 bytes, warning a 4 GB, reserva de 1 GB por operación y tope de 10,000,000,000 bytes; `tool/game-reader-poc/storage_budget.py` registra uso y protege las escrituras sin eliminar baselines. Esa misma cuota reserva espacio para el futuro Graphics Engine. Los originales de Toshiba se conservan.
- Se descubrieron 10,111 referencias de texto para 2,405 entidades en Maine y 14,349 para 3,841 en Augusta. Los bundles culturales distinguen `en`, `es-MX`, `es-ES` y `pt-BR`; la cultura genérica `es` no se mapea como alias. El resolver no convierte `DefaultText`, fallback ni dumps de otro build en traducciones oficiales.
- El mecanismo runtime UE4SS sigue requerido para pares ausentes de los bundles y valores generados/cargados durante la ejecución. Los 13 TSV históricos solo sirven como evidencia de requests previas, no como fuente ni certificación del build activo. pt-BR no se incorpora a producción y el Issue #10 permanece abierto.
- Comandos permanentes, perfiles/culturas detectadas, cobertura y excepciones se detallan en [localization-graphics.md](localization-graphics.md). No cambian catálogos ni recursos editoriales.

## Fase 6 — Incremental Update Engine

- `tool/game-reader-poc/update_engine.py` coordina los motores existentes y ofrece `update --dry-run`, `update`, `update --resume`, `update --force`, `status`, `changes` y `unresolved`. Detecta metadata y fingerprints de Maine/Augusta, decide reutilización o invalidación conservadora, conserva desconocidos como pendientes y escribe candidatos privados sin aplicar cambios editoriales.
- Las corridas reales `dry-run` del 5 dic 2026 confirmaron no-op de ambos juegos, 5/5 hashes de contenedores reutilizados, 0 bytes de contenedores leídos, 0 exports y 0 escrituras. G2 activo fue `public_test_build` Build ID 26399478 con mapping UE5.7 / 3178075, Release 0.6; ambas pasadas reconciliaron los archivos gráficos archivados y restaurados (219/219). Detalles, límites y QA: [update-engine.md](update-engine.md).
- Las ejecuciones `update` reales terminaron `no_change` en Maine y Augusta y reutilizaron el snapshot sin reindexación. Suite Python completa: 95 pruebas; SQLite `quick_check(1)` devolvió `ok`; consumo del SSD 3.06 GB dentro del presupuesto inicial de 5 GB. Las salidas de `status`, `changes` y `unresolved` muestreadas fueron menores a 8 KB.

## Fase 3 — estado

- Data Engine y CLI de consulta implementados para el slice de criaturas/combate G2, reutilizando el normalizador v1 y con providers CUE4Parse/FModel.
- La baseline es local, por snapshot, y no muta catálogos. Fase 3 y sus límites están descritos en [data-engine.md](data-engine.md).
- Fase 3C dejó las primeras baselines históricas. En Fase 3D, Maine recupera relaciones CharacterData vía referencia de Blueprint, salud para 67/69 e inmunidad explícita para 47/69. Augusta descubre 152 claves, procesa 151 y mantiene Antlion sin resolver. Los datos se mantienen por juego y snapshot.
- Se conectó el dominio G2 Buggies desde el normalizador v1 existente: 6 definiciones, 6 actores base, 4 variantes de carrera; hatchery/hatching quedan pendientes. Armas, armaduras, amuletos, materiales/consumibles, eventos/recompensas y ubicaciones/spawns siguen sin adaptador Data Engine.
- Las salidas de extracción admiten `summary`, `changes`, `entity` y `full`; el modo predeterminado es compacto y los detalles completos se guardan en scratch local.
- Fase 3B compara las formas de todas las filas Bestiary/CharacterData y sigue claves Bestiary compartidas a paquetes de criaturas en Maine/Augusta. La matriz es por snapshot y no copia valores de gameplay ni infiere disponibilidad runtime; véase [structural-compatibility.md](structural-compatibility.md).

## Fase 7 — Integración DevKit y QA integral

- La interfaz estable `tool/aphidex` delega en los motores existentes y resume por defecto. Se integra con el preflight del DevKit, sin cambios a la instalación global. Instrucciones de operación y límites por dispositivo: [operations.md](operations.md).
