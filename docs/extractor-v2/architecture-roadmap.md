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
4. **Fase 2, implementada para snapshots de instalación**: detección de Steam, build, layout, mapping candidato, pruebas de lectura e índice SQLite separado por rama/build. Stable requiere una instalación Steam real para crear su snapshot.
5. Comparar dos snapshots Steam reales; luego ampliar el digest de contenedores a digest de paquetes/filas para diferenciar cambios dentro de un UCAS. No promover todavía datos a runtime.
6. Después de aceptar equivalencia contra build alineado, portar un dominio v1 al proveedor directo; no migrar otros dominios hasta QA de datos.

## Fase 2 — ejecución local

El módulo `tool/game-reader-poc/phase2.py` utiliza Python estándar (VDF, SQLite, SHA-256) y el CLI .NET de CUE4Parse:

```sh
python3 tool/game-reader-poc/phase2.py detect
python3 tool/game-reader-poc/phase2.py snapshot
python3 tool/game-reader-poc/phase2.py compare stable public_test_build
```

`detect` descubre el manifiesto Steam del AppID Grounded 2 (2661300) a partir de Steam roots conocidas/locales y `libraryfolders.vdf`; lee `UserConfig.BetaKey` y `buildid`. BetaKey vacío/`public` se clasifica como `stable`, `public_test_build` como esa rama; una rama desconocida o varias instalaciones sin selección privada se rechazan. Los metadatos branch/build no se infieren del nombre de carpeta. Layouts reconocidos: `Augusta/Content/Paks` y `Content/Augusta/Content/Paks`.

La selección de mapping busca `.usmap` solo en el `Augusta/Binaries` de la instalación detectada y en candidatos ya declarados en configuración local. Requiere magic USMAP, perfil Unreal explícito, release compatible/único y lectura real de muestras CUE4Parse. La prueba actual consulta un Blueprint de criatura, una DataTable, un Blueprint de equipamiento y, si hay paquete marcado con release superior al mapping, una muestra de ese release. Si falta mapping único o fallan las sondas, la extracción semántica queda bloqueada. Rutas, Steam library y cache DB viven en `device.local.json` ignorado.

SQLite guarda `snapshots` con branch/build/source fingerprint/mapping digest y `snapshot_files` / `snapshot_assets` con las listas de cada ejecución. El identificador incluye branch, build, hash multiset de contenedores y hash del mapping; un cambio de rama no reemplaza la rama anterior. Los contenedores `.pak/.utoc/.ucas` se verifican por SHA-256. El hash por ruta se reutiliza si size, mtime, ctime e inode no cambian; el inventario CUE4Parse se cachea por fingerprint de contenido de todo el conjunto. Un hash coincidente en ramas distintas se reconoce como contenido reusable.

`compare` toma snapshots más recientes por rama o IDs y reporta rutas de assets agregadas/removidas, containers agregados/removidos/cambiados y SHA idénticos reutilizables. **No compara todavía bytes por asset ni valores de propiedades**, y no es aún el Asset Graph. Para una comparación Stable↔test real se necesita tomar un snapshot de cada rama tras el cambio de branch en Steam; el snapshot anterior se conserva en SQLite.

Medidas verificadas en esta estación: snapshot inicial de public_test_build (5 contenedores, 18,760,804,285 bytes, 74,888 `.uasset/.umap`) tardó 441.88 s; repetición con las cuatro sondas finales tardó 60.35 s y reportó 5 hashes reutilizados e índice reutilizado. Stable Steam no está presente, así que su snapshot y el diff real entre ramas siguen pendientes.

## Bloqueos pendientes

- La instalación Steam Stable no está disponible en esta estación; su snapshot/diff real frente a public_test_build queda pendiente.
- El mapping activo del perfil UI de FModel sigue desconocido porque no se recuperó la configuración de Windows.
- La conversión gráfica espera una dependencia revisada sin advisories activos.

## Métricas de recursos

Escribir un `run-metrics.json` por ejecución con duración total/por etapa, bytes de source/output, packages solicitados/parseados, objetos/archivos emitidos, errores/retries, items y bytes reutilizados de caché, fingerprint/build, minutos de intervención humana anotados, bytes enviados a Codex y tokens solo si la plataforma los reporta. Mantener baseline v1 con la misma muestra/build. No inferir ahorro de tokens a partir de tamaño de archivo; reportar cada medida observada sin extrapolar.
