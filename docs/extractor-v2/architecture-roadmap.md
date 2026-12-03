# Arquitectura preliminar y Fase 1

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

1. **Fase 1 POC**: CLI C# pequeño y pinned CUE4Parse. Abrir los mismos builds locales de G1 y G2; consultar un DataTable bestiary, un Blueprint normal, un jefe/variante reciente, y una textura/card por juego. No enumerar/exportar todos los paquetes. Entregar JSONL de schema/refs y una imagen por juego a scratch local.
2. Comparar JSON objeto/filas/campos con el export FModel ya existente y una muestra equivalente v1; comparar imagen pixel dimensions/alpha/hash con PNG actual. Devolver diferencias por campo y errores, no reemplazar el catálogo.
3. Aceptación POC: montaje verificable de ambos formatos de contenedor, mapping/versioning explicitados, referencias hard/soft identificadas, stable ID crosswalk sin join por nombre, cache hit selectivo tras segunda consulta, outputs reproducibles y validación read-only del catálogo.
4. Después de aceptación: portar un dominio v1 a proveedor directo; no migrar otros dominios hasta equivalencia de QA.

## Bloqueo de Fase 1

En esta estación no está instalado .NET y no hay Windows ni WSL ejecutable. No instalar durante Fase 0. Para ejecutar la POC se requiere un host .NET autorizado o decisión posterior sobre instalar SDK/runtime; el código del v1 y los exports ya están disponibles para diseñar el contrato.

## Métricas de recursos

Escribir un `run-metrics.json` por ejecución con duración total/por etapa, bytes de source/output, packages solicitados/parseados, objetos/archivos emitidos, errores/retries, items y bytes reutilizados de caché, fingerprint/build, minutos de intervención humana anotados, bytes enviados a Codex y tokens solo si la plataforma los reporta. Mantener baseline v1 con la misma muestra/build. No inferir ahorro de tokens a partir de tamaño de archivo; reportar cada medida observada sin extrapolar.
