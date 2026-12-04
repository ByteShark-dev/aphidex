# Data Engine — Fase 3

## Estado y alcance

El Data Engine conecta el proveedor CUE4Parse con el normalizador G2 v5.1.1 y con un capturador Maine que conserva evidencia propia de sus tablas sin asignar semántica G2. Produce resultados y provenance en staging SQLite; no escribe catálogos Aphidex. El proveedor FModel permanece disponible para exports históricos y no se etiqueta como estado actual del juego.

Grounded 1 no tiene normalizador v1. `--all` preserva filas Bestiary con referencias directas y valores fuente Maine como evidencia técnica parcial; salud, ataques, efectos, resistencias e inmunidades permanecen sin mapear. No se aplican valores Augusta.

## Comandos

Desde la raíz del repositorio:

```text
python tool/game-reader-poc/data_engine.py coverage grounded2
python tool/game-reader-poc/data_engine.py extract grounded2 TermiteKing
python tool/game-reader-poc/data_engine.py extract grounded2 --type creature --limit 2
python tool/game-reader-poc/data_engine.py extract grounded1 --type creature --all
python tool/game-reader-poc/data_engine.py extract grounded2 --type creature --all
python tool/game-reader-poc/data_engine.py extract grounded2 TermiteKing --provider fmodel
python tool/game-reader-poc/data_engine.py inspect grounded2 TermiteKing --fields stats,abilities --provenance
python tool/game-reader-poc/data_engine.py unresolved grounded2
```

La consulta compacta devuelve estados, conteos, digests y provenance sin volcar valores. `inspect --out <ruta-relativa>` escribe el detalle explícito dentro del scratch local configurado, con creación exclusiva. Los paquetes materializados del lector y la base de staging también viven en rutas locales ignoradas por Git.

## Contratos

- `AssetProvider`: `package_file(package)` y `ensure_packages(packages)`. `FModelProvider` resuelve JSON histórico sin escribirlo. `Cue4ParseProvider` agrupa solicitudes y materializa solo paquetes solicitados o referencias encontradas, con topes de dependencias y tamaño del CLI.
- Game Knowledge Registry: `tool/game-reader-poc/game_knowledge_registry.json`; contiene identificadores de tablas, categorías, muestras y punteros a reglas existentes, no copia normalizadores.
- Adaptador v1: carga la versión externa configurada y ejecuta `G2Extractor`/`ExportIndex` existentes (`modules/phase1/modules/core/extract_g2_v5_1_1.py`). Semillas: Bestiary, CharacterData y fallback AllItems. La salida conserva la forma normalizada de v1.
- Salida: `aphidex-data-engine-v1`. Cada campo mantiene estado/procedencia, snapshot, proveedor, paquetes y errores. Ausencias son desconocidas o no resueltas; no se convierten a cero.
- Persistencia: `data_engine_runs` guarda métricas del proceso; `data_engine_baselines` conserva entidades normalizadas, hashes semánticos y snapshot. No crea ni modifica tablas de catálogo.

## Dependencias y límites del v1

El normalizador también busca tablas por patrones en `Blueprints`, `Releases`, `_Dev` y `_Augusta`, indexa LiteData, aplica fallback por nombre y consulta Hatchery. En la ruta directa esas búsquedas quedan limitadas al materializado selectivo del snapshot: una ausencia puede dejar un campo parcial, no autoriza recorrer/exportar el juego entero. Los límites de dependencia de la corrida masiva están descritos abajo.

En G2, el slice de criaturas/combate recupera identidad, selección de CharacterData, estadísticas, ataques, efectos, debilidades y resistencias cuando están referenciados. Inmunidades quedan con cobertura baja; loot, spawns, buggies, equipo, eventos y recompensas no están conectados ni se consideran soportados por el solo hecho de aparecer en el Registry. Las reglas de mapas, disponibilidad y composición runtime siguen fuera del adaptador actual.

## Fase 3C — corrida masiva

El descubrimiento lee Bestiary/CharacterData (y AllItems en Augusta), selecciona filas Bestiary con referencia directa a `Creature.AssetPathName` y pasa toda la lista al normalizador en una sola ejecución por juego. Las dependencias se consultan por lotes de hasta 250, hasta 1,800 paquetes y 7 rondas. El lector materializa en caché por snapshot/fingerprint y las baselines guardan filas completas, parciales y fallidas con estados diferenciados. Un fallo no equivale a una entidad removida. Cambios del lector, core, registry o normalizador cambian la huella de normalización.

Resultado Maine local: 69 entidades descubiertas y 69 parciales. Se recuperaron las claves `id` y `bestiaryRow` para las 69; 29 tenían una clave coincidente de CharacterData. Salud/estadísticas, ataques, debilidades, resistencias, inmunidades, efectos, tier y tags siguen sin mapeo semántico. Se guardaron las filas fuente de Maine bajo la baseline privada. La corrida final midió 391 ms y reusó dos paquetes (653,042 bytes; 0 nuevos).

Resultado Augusta `public_test_build` Build ID `26399478`: 146 descubiertas, 145 parciales y una fallida (`Antlion`, `entity_or_primary_character_not_found`); completas 0. Entre las 145 resueltas, identidad, CharacterData, Blueprint, stats, abilities y tier se recuperaron; resistencias 111, debilidades 105, efectos 118 e inmunidades 12. Permanecen desconocidas por campo: resistencias 34, debilidades 40, efectos 27 e inmunidades 133. La ronda final alcanzó 0 dependencias pendientes; 8 errores agrupados como `KeyNotFoundException` en refs de paquetes. El batch pidió 997 paquetes, reusó 995 (60,219,327 bytes), materializó 0 bytes nuevos y tardó 60.1 s. El volumen JSON completo persistido fue 13,812,339 bytes; la salida compacta del CLI fue 72,438 bytes. Repetir `--all` produjo cache hit en ambos juegos.

Los 69 registros Maine y 145 resultados G2 son `present_in_files`; su disponibilidad runtime queda separada y desconocida por defecto. Las categorías posibles son `available`, `conditional`, `playgrounds_only`, `present_in_files` y `unknown`. Las notas oficiales de [Rot and Ruin](https://grounded2.obsidian.net/news/grounded-2/update-rot-and-ruin) describen al Termite King en Woodpile; las [notas del PTB 0.6](https://grounded2.obsidian.net/news/grounded-2/rotandruin-ptb) enumeran explícitamente `OGRR King` en la familia de termitas. Esto respalda `conditional` para contenido previsto en Woodpile/PTB 0.6, pero no prueba el spawn del build local ni disponibilidad general en supervivencia.

`TermiteKingOGRE` no aparece como clave Bestiary/CharacterData independiente; eso no prueba inexistencia. El índice del snapshot contiene paquetes del Termite King O.G.R.R., incluidos Blueprint de criatura/Bestiary, variante Mob, piezas y datos de invocación. Los CharacterData `Termite_King` y `Termite_King_Wave` refieren al Blueprint base; la tabla no aporta una fila OGRE separada. Tres Blueprints candidatos fallaron al abrir con el mapping activo: este snapshot usa perfil `GAME_UE5_7`, mientras el mapping configurado identifica UE5.6/release 0.5. No se atribuyeron estadísticas ni se forzó el resolver. La existencia de `OGRR King` en el PTB oficial 0.6 queda clasificada como condicional al contenido Woodpile/PTB; la lectura semántica del build local queda bloqueada hasta disponer de un mapping compatible.

Cobertura de otros dominios: loot, armas, armaduras, amuletos, buggies, spawns y eventos permanecen registrados pero sin adaptadores directos ni pruebas de importación en esta fase. Los importadores existentes requieren entradas de mapas, disponibilidad, políticas o composición runtime. Se preservan como bloqueados/no probados; registro no equivale a soporte.

La información editorial se marca `not_loaded_not_modified`. El caso de regresión del catálogo para la araña campana buceadora I.R.G.O. no se incorpora a la baseline técnica ni se edita. La comprobación final confirma que ningún archivo bajo `assets/data` o `lib` está modificado.

## Evidencia y rendimiento

- En el snapshot Augusta activo, la muestra Termite King normalizó usando 17 paquetes y 37,078,503 bytes de JSON selectivo. La ejecución agrupada más reciente tomó ~45.7 s y emitió 1,120 bytes compactos al CLI; una repetición idéntica fue hit de baseline y no volvió a materializar paquetes. Una corrida previa midió ~47.7 s y una repetición de paquetes ~5.1 s. Son medidas locales, no porcentajes extrapolados.
- Dos filas `data_engine_baselines` existen para la misma muestra: cada actualización de reglas/source fingerprint conserva baseline histórico en vez de sobrescribir otro snapshot semántico.
- El estado parcial se conserva: existe salida normalizada, pero al menos un grupo no está resuelto. No se certifica equivalencia completa contra FModel porque sus exports actuales contienen contenido de otro build (el Bestiary histórico tiene distinto número de filas que el paquete instalado).
- La comparación cruda previa de Termite King paquete a paquete contra el JSON FModel correspondiente fue exacta; esa verificación de serialización no prueba paridad del normalizador completo ni build de todos los paquetes.
- La respuesta JSON del comando de extracción contiene solo resumen, digests y estados; detalles no se envían a Codex salvo solicitud explícita.

## Verificación y bloqueos

Pruebas focalizadas: `test_data_engine.py` (13), `test_shared_extraction_core.py` (5) y `test_phase2.py` (17); 35 pasan con `ResourceWarning` tratado como error. Se ejecutó `py_compile`. En el lote G2, `Antlion` falla resolución primaria; la consulta histórica `TermiteKingOGRE` también falló, pero la evidencia oficial y los paquetes O.G.R.R. impiden inferir inexistencia. Las dos corridas finales `--all` fueron reproducibles por cache hit.

Fase 3B añade `shared_extraction_core.py` y la comparación de estructuras Maine/Augusta descrita en [structural-compatibility.md](structural-compatibility.md). El extractor masivo reutiliza únicamente el descubrimiento y staging comunes; G2 conserva sus normalizadores y Maine sus valores fuente sin reglas G2.

Pendiente: mapeo semántico Maine, mapping CUE4Parse compatible con UE5.7/release 0.6, clasificación runtime/Playgrounds, resolver referencias no cargables, adaptadores de loot/equipo/spawns/eventos y paridad FModel del mismo build. No se alteró el catálogo.
