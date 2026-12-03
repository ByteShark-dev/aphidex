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

1. **Fase 1C, completada parcialmente**: CLI C# read-only con CUE4Parse para ambos juegos. Muestras de Blueprint, variante, equipamiento y tabla. G1 obtuvo paridad completa en tres paquetes; G2 probó montaje, pero la pareja build 0.5 local/export 0.6 impide aceptar paridad completa. Metadata JSON de tres texturas coincide, sin conversión a píxeles.
2. **Siguiente POC cuando se disponga de build alineado**: volver a comparar exports G2 de 0.5 o conseguir paquetes originales G2 0.6; escoger un objeto de bestiario reciente, tabla y gráfico. Resolver dependencia segura de conversión antes de probar píxeles y alpha.
3. Criterios pendientes: referencias hard/soft identificadas, stable ID crosswalk sin join por nombre, cache hit selectivo, outputs reproducibles, adaptador v1 formal y validación read-only del catálogo.
4. Después de aceptar esos criterios: portar un dominio v1 al proveedor directo; no migrar otros dominios hasta equivalencia de QA.

## Bloqueos pendientes de POC

Hace falta alinear los paquetes originales/export de Grounded 2 al build 0.6.0.0 para validar ese mapping. Para identificar con certeza el mapping activo de FModel se requiere la configuración funcional de la estación Windows. La conversión gráfica espera una dependencia revisada sin advisories activos.

## Métricas de recursos

Escribir un `run-metrics.json` por ejecución con duración total/por etapa, bytes de source/output, packages solicitados/parseados, objetos/archivos emitidos, errores/retries, items y bytes reutilizados de caché, fingerprint/build, minutos de intervención humana anotados, bytes enviados a Codex y tokens solo si la plataforma los reporta. Mantener baseline v1 con la misma muestra/build. No inferir ahorro de tokens a partir de tamaño de archivo; reportar cada medida observada sin extrapolar.
