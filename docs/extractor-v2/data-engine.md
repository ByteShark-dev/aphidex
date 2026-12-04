# Data Engine — Fase 3

## Estado y alcance

El vertical inicial conecta el proveedor CUE4Parse con el normalizador de criaturas de Grounded 2 v5.1.1. Produce resultados normalizados y provenance en staging SQLite; no escribe catálogos Aphidex. El proveedor FModel permanece disponible para exports históricos y no se etiqueta como estado actual del juego.

Grounded 1 está parcialmente preparado: existen pruebas previas de paridad cruda, pero no se encontró un normalizador v1 G1 reutilizable; la extracción semántica responde `blocked` en vez de inventar reglas.

## Comandos

Desde la raíz del repositorio:

```text
python tool/game-reader-poc/data_engine.py coverage grounded2
python tool/game-reader-poc/data_engine.py extract grounded2 TermiteKing
python tool/game-reader-poc/data_engine.py extract grounded2 --type creature --limit 2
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

El normalizador también busca tablas por patrones en `Blueprints`, `Releases`, `_Dev` y `_Augusta`, indexa LiteData, aplica fallback por nombre y consulta Hatchery. En la ruta directa esas búsquedas quedan limitadas al materializado selectivo del snapshot: una ausencia puede dejar un campo parcial, no autoriza recorrer/exportar el juego entero. Las rondas siguen referencias halladas en filas y resultados hasta cuatro rondas y cien paquetes.

El slice implementado es criaturas/combate: identidad, selección de CharacterData, estadísticas, ataques, efectos, debilidades y resistencias cuando están referenciados. Inmunidades, loot, spawns, buggies, equipo, eventos y recompensas no se consideran completos; sus módulos v1 y dependencias se enumeran en el Registry. Las reglas de mapas, disponibilidad y composición runtime siguen fuera del adaptador actual.

La información editorial se marca `not_loaded_not_modified`. El caso de regresión del catálogo para la araña campana buceadora I.R.G.O. no se incorpora a la baseline técnica ni se edita. La comprobación final confirma que ningún archivo bajo `assets/data` o `lib` está modificado.

## Evidencia y rendimiento

- En el snapshot Augusta activo, la muestra Termite King normalizó usando 17 paquetes y 37,078,503 bytes de JSON selectivo. La ejecución agrupada más reciente tomó ~45.7 s y emitió 1,120 bytes compactos al CLI; una repetición idéntica fue hit de baseline y no volvió a materializar paquetes. Una corrida previa midió ~47.7 s y una repetición de paquetes ~5.1 s. Son medidas locales, no porcentajes extrapolados.
- Dos filas `data_engine_baselines` existen para la misma muestra: cada actualización de reglas/source fingerprint conserva baseline histórico en vez de sobrescribir otro snapshot semántico.
- El estado parcial se conserva: existe salida normalizada, pero al menos un grupo no está resuelto. No se certifica equivalencia completa contra FModel porque sus exports actuales contienen contenido de otro build (el Bestiary histórico tiene distinto número de filas que el paquete instalado).
- La comparación cruda previa de Termite King paquete a paquete contra el JSON FModel correspondiente fue exacta; esa verificación de serialización no prueba paridad del normalizador completo ni build de todos los paquetes.
- La respuesta JSON del comando de extracción contiene solo resumen, digests y estados; detalles no se envían a Codex salvo solicitud explícita.

## Verificación y bloqueos

Pruebas focalizadas: `test_data_engine.py` (10), `test_shared_extraction_core.py` (5) y `test_phase2.py` (17); los tres grupos pasan. Se ejecutó `py_compile`. La compilación de C# se volvió a ejecutar con el SDK privado: 0 errores y la advertencia MSB3246 de metadatos de dependencia ya observada en la POC. En el lote G2 de dos IDs, Termite King produjo un baseline parcial; TermiteKingOGRE falló con `entity_or_primary_character_not_found` porque no existe su fila primaria en las tablas activas. No se sustituyó por Termite King. La repetición de Termite King confirmó `cache_hit: true`. La baseline verificada se conserva ante resultados parciales posteriores.

Fase 3B añade `shared_extraction_core.py` y la comparación de estructuras Maine/Augusta descrita en [structural-compatibility.md](structural-compatibility.md). Maine sigue sin normalización completa de gameplay; la matriz no utiliza valores de Augusta como sustitutos.

Pendiente para una fase posterior: normalizadores G1; conectar dominios de loot/equipo/spawns/eventos; resolver errores de dependencia reportados por el v1; paridad semántica con exports del mismo build; segundo snapshot real para deltas de gameplay. No exportar masivamente ni cambiar el catálogo para sortear estos límites.
