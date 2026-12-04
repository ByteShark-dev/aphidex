# Asset Graph técnico — Fase 2B

## Estado

El lector ahora crea un grafo técnico incremental en SQLite al consultar paquetes. No indexa ni deserializa todos los assets. Cada `graph` limita profundidad a 0–5 y nodos a 250; `walk`, `impact`, `search` e `inspect` limitan por defecto a 50 resultados. El JSON de una propiedad consultada limita cada valor a 65,536 bytes y hasta 20 campos. Las consultas repetidas exactas usan una caché SQLite.

Los perfiles están aislados por juego: `grounded1` usa Maine y su perfil/mapping local; `grounded2` usa la instalación Steam activa tras validar rama, Steam Build ID y mapping contra el snapshot. Las filas G1 se aíslan por mapping, huella SHA-256 de contenedores y perfil; no se inventa un build de Steam para G1. Para G2 se conservan branch, Steam Build ID, releases internos, mapping y huella de contenedores como dimensiones separadas.

## Hechos almacenados

| Tabla | Uso |
|---|---|
| `snapshots` | Game, rama, build, releases, motor, mapping, manifiesto y huella de fuentes. |
| `snapshot_files`, `snapshot_assets` | Containers con hashes y rutas observadas por CUE4Parse. |
| `graph_scan_state` | Paquetes escaneados/fallidos por snapshot y versión del esquema. Un error queda como error y no se vuelve una eliminación. |
| `graph_nodes` | Paquetes y exports; clase, clase padre y digest semántico del objeto. |
| `graph_properties` | Nombre/tipo/digest canónico por propiedad; no persiste el payload completo. |
| `graph_rows` | RowName/tipo/digest por fila de DataTable. La API RowMap de CUE4Parse se lee por reflexión; objetos de fila se canonizan y bytes opacos se etiquetan como bytes serializados. |
| `graph_edges` | Imports, clase padre, campos de origen, referencias serializadas, paquete candidato/resuelto o pendientes. Las referencias de propiedad se marcan `unclassified` cuando CUE4Parse no permite distinguir con seguridad hard/soft. |
| `graph_query_cache` | Resumen compacto (conteos y truncamiento) de cada recorrido exacto; no duplica nodos ni edges. Se copia a otro snapshot solo si juego, huella completa de contenedores y mapping coinciden. |

El modelo no guarda vínculos editoriales, IDs de catálogo ni significado de gameplay. Una relación a un paquete cuyo export exacto no se validó mantiene estado explícito de candidato/no verificado. Una clase `/Script` se conserva como referencia externa. Los datos que requieren idioma, estado de partida o ejecución siguen fuera del grafo estático.

## Uso

```sh
python3 tool/game-reader-poc/phase2.py snapshot
python3 tool/game-reader-poc/phase2.py compare SNAPSHOT_ANTERIOR SNAPSHOT_ACTUAL
python3 tool/game-reader-poc/phase2.py diff SNAPSHOT_ANTERIOR SNAPSHOT_ACTUAL
python3 tool/game-reader-poc/phase2.py graph 'Releases/Release_0_6_0/Blueprints/Creatures/Termites/BP_Termite_King_Bestiary' --game grounded2 --depth 2 --limit 40
python3 tool/game-reader-poc/phase2.py graph 'Blueprints/Creatures/Spider/BP_Spider_Bestiary' --game grounded1 --depth 1 --limit 40
python3 tool/game-reader-poc/phase2.py search Termite --game grounded2 --limit 20
python3 tool/game-reader-poc/phase2.py inspect '/Game/Package.Export' --game grounded2 --fields Health,Damage
python3 tool/game-reader-poc/phase2.py walk '/Game/Package.Export' --game grounded2 --reverse --depth 2 --limit 40
python3 tool/game-reader-poc/phase2.py impact '/Game/Package' --game grounded2 --depth 2 --limit 40
python3 tool/game-reader-poc/phase2.py unresolved --game grounded2 --limit 50
python3 tool/game-reader-poc/phase2.py status --game grounded2
python3 tool/game-reader-poc/phase2.py walk '/Game/Package.Export' --game grounded2 --format graphml --limit 40
```

`inspect --fields` vuelve a abrir el objeto del perfil actual y solo consulta los campos solicitados; `inspect --cached` devuelve digests del grafo persistido. `walk --reverse` e `impact` recorren relaciones ya almacenadas. El reverse no es exhaustivo mientras falten paquetes por escanear. Las salidas JSON y GraphML representan únicamente el subgrafo limitado.

`diff` compara objetos y solo atribuye cambios a paquetes escaneados en ambos snapshots. Clasifica objetos agregados/removidos/modificados, hashes por propiedad, filas y edges. También informa contenedores binarios cambiados por SHA-256 y paquetes comunes todavía no comparados. No concluye “sin cambio” por igualdad de ruta. CUE4Parse no expone en este contrato bytes individuales de packages IoStore; por ello los cambios binarios de contenedor y los cambios semánticos deserializados se reportan por separado.

## Muestras verificadas en esta estación

- **Maine / G1 Spider Bestiary**: 7 paquetes, 34 nodos, 115 propiedades, 68 edges; se recorren relaciones SCS, animación, malla, materiales y texturas. Primera ejecución incluyendo los hashes de los contenedores Maine tomó aprox. 212 s; recorrido repetido con hashes persistidos, aprox. 6 s. No se hizo diff histórico de dos builds G1.
- **Augusta / G2 Termite King Bestiary, Steam `public_test_build` build `26399478`**: 8 paquetes bajo profundidad 2, 40 nodos límite, 127 propiedades, 156 edges; el resultado quedó truncado por el límite de nodos. Se observaron actor/bestiario, animación, meshes, materiales y nueve destinos de textura en el subgrafo consultado. Una consulta idéntica se resolvió desde la caché local.
- **Augusta / DataTable `DT_StatusEffects`**: 64 filas y 1 propiedad de esquema. CUE4Parse expone el RowMap como objetos de runtime, por lo que se generaron hashes canónicos sin guardar el contenido de las filas. La modificación de filas/valores se verifica actualmente con fixtures sintéticos, no con dos builds reales.
- Paridad de referencia existente: Termite King Bestiary coincide semánticamente con el JSON FModel del mismo paquete, 17 exports y cero rutas distintas. Esto no valida los edges de todo el grafo.
- El snapshot SQLite local creció a 73,404,416 bytes (aprox. 70 MiB), con 76 nodos y 224 edges sumados entre perfiles, además de 64 filas de DataTable en G2. Una verificación de diff contra el mismo snapshot tardó 3.36 s, reportó 9 paquetes escaneados y dejó 74,879 paquetes comunes como desconocidos. La búsqueda de `BP_Termite_King_Bestiary` se limita a 5 resultados por consulta.
- Al cierre, la base de esta estación mide 73,834,496 bytes. La migración compactó las 7 entradas de la caché de consultas; el chequeo de integridad SQLite dio `ok` y no quedan arrays de nodos/edges duplicados en esa tabla.
- En un set de seis consultas compactas (cache del grafo, diff idéntico, GraphML, inspect de campo y dos status), las salidas capturadas sumaron 6,356 bytes: 299 B el resultado de graph cache, 925 B el diff idéntico y 3,928 B el GraphML de 10 edges. `inspect` en vivo tardó 9.71 s y emitió 672 B. No se midió consumo de tokens del modelo; estos bytes son volumen CLI, no un equivalente de tokens.

## Límites verificados

- No se encontraron relaciones estáticas desde el Bestiary del Rey Termita consultado hacia stats, ataques, loot ni StringTables. No se infieren por nombre. Equipo e imágenes de criatura y recursos visuales sí aparecen en otros paquetes probados, pero esta muestra de Bestiary llega principalmente a recursos de animación, malla y material. Localización, stats/ataques/loot quedan parcial/no verificados hasta identificar las fuentes específicas y comprobar sus edges.
- Los paths de referencia serializados no acreditan por sí mismos si el campo Unreal original era hard o soft; se conserva nombre de propiedad y path, con tipo `unclassified`.
- Las referencias inversas son exhaustivas únicamente sobre paquetes ya escaneados. Imports no siempre se resuelven a un objeto exportado; quedan como unresolved.
- Las filas DataTable se identifican por key y digest de objeto serializado; los valores binarios opacos no se reinterpretan como esquema/propiedades.
- Cada paquete completado deja un checkpoint atómico de nodos/edges en scratch privado (directorios 0700 y archivos 0600), particionado por snapshot, root, profundidad, límite y schema. Si el proceso se interrumpe, la misma consulta reabre checkpoints correctos y continúa desde sus relaciones salientes; un checkpoint incompleto/corrupto se descarta y los paquetes fallidos se reintentan. Al confirmar el subgrafo en SQLite, los checkpoints temporales de esa consulta se eliminan. Se verificó una reanudación desde un checkpoint sintético construido a partir de un paquete ya escaneado; no se interrumpió artificialmente una lectura de juego.
- `semantic_binding` de Aphidex queda intencionalmente fuera de este módulo.
