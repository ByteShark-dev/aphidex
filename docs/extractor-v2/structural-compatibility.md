# Compatibilidad estructural Maine / Augusta

## Alcance

`tool/game-reader-poc/structure_matrix.py compare` exporta en lote cuatro paquetes base de cada snapshot activo (Blueprint normal y ORC de Black Ox, `Table_Bestiary` y `Table_CharacterData`) y, a partir de las referencias `Creature.AssetPathName` de Bestiary, descubre y compara los paquetes de criaturas para claves compartidas. La matriz persistente contiene solo nombres, formas/tipos, herencia, filas y referencias serializadas; descarta valores escalares. Queda en scratch local por par de snapshots y versión del analizador. La ronda actual comparó las 55 filas compartidas con referencias directas; 38 conservan la misma ruta de paquete y 17 tienen rutas distintas.

La muestra observada corresponde a Maine `GAME_UE4_27` configurado y Augusta `public_test_build`, Build ID `26399478`, `GAME_UE5_7`. No es un diff de builds del mismo juego. Una identidad `BlackOx`/`BlackOxBeetle` se usa como crosswalk técnico por claves de tablas y la misma ruta Blueprint, no como prueba de aparición en el mundo.

## Matriz verificada

| Estructura | Maine | Augusta | Clasificación observada |
|---|---:|---:|---|
| `BP_BlackOxBeetle_C` | 4 propiedades | 4 propiedades | Estructura idéntica; mismo padre `SurvivalCreature` en `/Script/Maine` |
| `Default__BP_BlackOxBeetle_C` | 33 propiedades | 44 propiedades | Equivalente con diferencias: 32 nombres y formas idénticos, 1 solo Maine, 12 solo Augusta; sin drift de forma en los campos comunes |
| `BP_BlackOxBeetle_ORC_C` | 4 propiedades | 4 propiedades | Estructura idéntica; mismo padre |
| `Default__BP_BlackOxBeetle_ORC_C` | 23 propiedades | 35 propiedades | Equivalente con diferencias: 22 comunes, 1 solo Maine, 13 solo Augusta; un paquete de referencia exclusivo por juego |
| `Table_Bestiary` | 74 filas | 151 filas | Las filas `BlackOx` y `TermiteKing` tienen nombres y forma anidada idénticos; 3 paquetes de referencia observados por fila en cada juego |
| `Table_CharacterData` | 118 filas | 279 filas | `BlackOxBeetle` y `BlackOxBeetle_ORC` aparecen en ambos con 12 campos comunes y 13 campos adicionales de Augusta por fila |

La matriz también compara automáticamente todas las formas de fila de las dos tablas. En Bestiary hay 59 nombres de fila comunes (58 con forma idéntica, uno con diferencias de campos), 15 nombres solo Maine y 92 solo Augusta. En CharacterData hay 95 nombres comunes (los 95 presentan diferencias de forma), 23 solo Maine y 184 solo Augusta. “Mismo nombre” no equivale a entidad equivalente: es una clasificación estructural por clave, sin asignación automática de semántica.

En los 55 paquetes Blueprint descubiertos desde claves Bestiary compartidas, las clases se clasificaron como 19 `identical_structure`, 7 `equivalent_with_differences` y 29 `partially_compatible`; los objetos por defecto como 38 `equivalent_with_differences` y 17 `partially_compatible`. La clasificación usa nombres y formas de propiedades/referencias y no valores escalares. `partially_compatible` significa que existe una base comparable pero faltan o difieren estructuras/referencias; no autoriza por sí sola a aplicar un normalizador de G2 a datos Maine.

Los nombres de las propiedades exclusivas aparecen en el JSON local de la matriz para consultas posteriores. El CLI solo devuelve conteos y clasificación. La prueba no compara ni transfiere salud, daño, resistencias, inmunidades ni ningún otro valor de gameplay. Maine y Augusta conservan cada una sus propias fuentes.

Paquetes Blueprint compartidos por nombre:

- `/Game/Blueprints/Creatures/BlackOxBeetle/Base/BP_BlackOxBeetle`
- `/Game/Blueprints/Creatures/Ominent/BlackOx/BP_BlackOxBeetle_ORC`

Los `Creature`/`Stats` del row Bestiary incluyen referencias a otros paquetes; la matriz registra rutas y conteos sin guardar los valores de esas filas. Esto justifica seguir dependencias por lotes. La existencia de un paquete, una fila o una tarjeta no demuestra que la criatura esté habilitada o aparezca durante el juego. Para certificar disponibilidad faltan relaciones de spawn y/o una observación runtime.

## Core compartido y adaptadores

`shared_extraction_core.py` centraliza JSON canónico/digests, descripción de formas sin valores, lectura de referencias, comparación de nombres/filas y el contrato de staging que separa datos técnicos de contenido editorial. `structure_matrix.py` aporta el descubrimiento automático por fila y los adaptadores Maine/Augusta para perfiles, snapshots, cachés y lotes. Las reglas de normalización de gameplay no se infieren por similitud estructural: se reutilizarán solo campo por campo tras una prueba semántica independiente con fuentes de Maine.

`MaineAdapter` y `AugustaAdapter` en `structure_matrix.py` resuelven perfiles y snapshots por separado, exportan el mismo conjunto de paquetes a sus cachés independientes y alimentan al core compartido. Augusta conserva su normalizador G2 v5.1.1 en `data_engine.py`; Maine no usa ni busca un normalizador v1 inexistente. La matriz permite compartir mapping de esquema solo cuando las formas coinciden. No se ha implementado todavía una normalización completa del catálogo G1.

## Casos G2 pendientes resueltos / clasificados

- `TermiteKingOGRE`: el snapshot actual solo contiene `TermiteKing` en las filas relevantes de Bestiary/CharacterData; el ID `TermiteKingOGRE` no tiene fila primaria. El adaptador registra `entity_or_primary_character_not_found`. Se conserva como fallo de resolución y no se sustituye por `TermiteKing`.
- Inmunidades de `TermiteKing`: Bestiary y CharacterData no tienen una propiedad de inmunidad en esta muestra. El normalizador v1 deriva la lista de efectos de combate clasificados como `Immunity`, pero la ejecución no produjo efectos resolubles. El estado permanece desconocido; falta evidencia para llamarlo vacío o inexistente.

## Baseline, lotes y separación editorial

- El CLI G2 resume `entities_discovered`, `entities_processed`, parciales, fallidas, causas, campos sin resolver, errores y paquetes de dependencia. La ronda de dos IDs registró 2 descubiertas, 1 procesada parcial, 1 fallida, 17 paquetes reutilizados y 0 bytes materializados nuevos.
- El upsert conserva una baseline `verified_sample` cuando llega un resultado parcial. Los fallos de resolución quedan en `data_engine_runs.error_json`; no escriben una baseline de entidad.
- El contrato `staging_envelope` mantiene datos extraídos y campos editoriales en ramas distintas, copia el contenido editorial sin mutarlo y marca `catalogWrite: disabled`. Una prueba sintética con `SpiderDivingBellOGRE` cubre descripciones, estrategia y recurso confirmado. No se tocó `assets/data` ni `lib`.
- La corrida ampliada pidió 4 paquetes base más 54 paquetes únicos de criatura por juego (55 filas crosswalk; hay una ruta duplicada por lado): 3,959,209 bytes materializados en Maine y 4,553,561 en Augusta; cero fallos. La repetición tuvo cache hit de matriz y reutilizó los 4+54 paquetes por lado. La corrida inicial tardó 52.6 s y la repetición 32.6 s, incluyendo inicialización de readers; medidas locales de estos snapshots.

## Ejecución y pruebas

```text
python tool/game-reader-poc/structure_matrix.py compare
python tool/game-reader-poc/data_engine.py extract grounded2 --type creature --limit 2
python tool/game-reader-poc/data_engine.py unresolved grounded2
```

Verificación focalizada de Fase 3B: pruebas del core compartido, Data Engine y phase2; compilación Python; exportaciones CUE4Parse directas de 58 solicitudes por juego (4 base y 54 paquetes únicos de criaturas); segunda corrida con cache hit. Los exports detallados permanecen en el scratch local configurado. No se reexportaron los juegos completos ni se modificaron snapshots originales.
