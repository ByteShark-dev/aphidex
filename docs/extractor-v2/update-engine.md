# Incremental Update Engine

## Comandos

Ejecutar desde la raíz del repositorio con el Python del entorno de Extractor:

```sh
PYTHONPATH=tool/game-reader-poc python tool/game-reader-poc/update_engine.py update grounded1 --dry-run
PYTHONPATH=tool/game-reader-poc python tool/game-reader-poc/update_engine.py update grounded2 --dry-run
PYTHONPATH=tool/game-reader-poc python tool/game-reader-poc/update_engine.py update grounded2
PYTHONPATH=tool/game-reader-poc python tool/game-reader-poc/update_engine.py update grounded2 --resume
PYTHONPATH=tool/game-reader-poc python tool/game-reader-poc/update_engine.py update grounded2 --force
PYTHONPATH=tool/game-reader-poc python tool/game-reader-poc/update_engine.py status grounded2
PYTHONPATH=tool/game-reader-poc python tool/game-reader-poc/update_engine.py changes grounded2
PYTHONPATH=tool/game-reader-poc python tool/game-reader-poc/update_engine.py unresolved grounded2
```

`--config` acepta una configuración local ignorada por Git y se coloca antes del subcomando. Sin ella se usa `docs/extractor-v2/device.local.json`. `summary` es la salida predeterminada; `changes` y `unresolved` ofrecen consultas compactas y limitadas. El JSON completo del candidato queda en el scratch privado SSD. No se escribe en `assets/data`, `lib`, catálogos de runtime ni recursos editoriales.

## Detección e invalidación

Grounded 2 usa el detector Steam existente para rama activa, Steam Build ID, manifiesto, contenedores y mapping. Grounded 1 usa el perfil Maine local configurado. Ambos registran versión Unreal, hash del mapping, fingerprint de contenedores, snapshot y fingerprint de los motores, registry y esquema del orquestador. Se vuelve a revisar la identidad después de una extracción que procese motores; si cambia, el candidato no se consolida.

Un cambio de contenedor invalida de forma conservadora los tres motores porque CUE4Parse no mantiene hashes independientes completos por paquete y el Asset Graph sigue parcial. Un cambio solo de inventario invalida datos, localización y gráficos, pues las dependencias desconocidas impiden declarar independencia. Un mapping o fingerprint de herramientas distinto también invalida los tres. Un cambio de Steam Build ID con bytes/mapping iguales genera una actualización de metadatos, sin reprocesar dominios. La primera snapshot sin baseline obliga a ejecutar los motores. Los estados `unknown`, errores y fallos de lectura nunca se convierten en eliminaciones; una eliminación requiere prueba explícita de cobertura completa.

Los motores son invocados por sus interfaces permanentes: `data_engine.extract_all_domains`, `localization_engine.query/extract` y lotes de `graphics_engine.run_texture_batch`. Las etapas independientes continúan tras fallos; cada una persiste estado y número de intento. `--resume` exige que la rama, build y snapshot coincidan con el run incompleto, reutiliza etapas completadas y vuelve a intentar las demás. `--force` ejecuta los motores aun cuando la fingerprint no cambie.

## Staging, almacenamiento y privacidad

El candidato versionado se escribe atómicamente bajo el scratch privado del SSD y se registra en SQLite. Se archiva con checksum en el destino privado Toshiba únicamente si el punto de montaje está disponible; si el archivado falla, el candidato SSD se conserva y el run queda `pending_archive`. La cuota se valida con la configuración local antes de las escrituras. El orquestador no libera espacio ni elimina baselines. Salida y staging omiten campos de rutas locales.

La comprobación de archivos gráficos de fase 5 verificó cuatro archivos de archivo y 219/219 recursos restaurados, diferencia cero. Los 194 informados previamente eran los dos lotes más recientes (102+92); los dos primeros añadían 25 (12+13). Los originales y restauraciones se conservaron.

## Verificación de no-cambio (5 dic 2026)

| Juego | Rama/build | Unreal/mapping | Plan | Hashes reutilizados | Bytes de contenedores leídos | Exportaciones/escrituras de dry-run |
| --- | --- | --- | --- | ---: | ---: | ---: |
| Grounded 1 | local / configurado | UE4.27 / `0769305a…` | sin cambios; tres motores reutilizados | 5 | 0 | 0 / 0 |
| Grounded 2 | `public_test_build` / Steam `26399478` | UE5.7 / `5bebdee0…`; mapping 3178075, Release 0.6 | sin cambios; tres motores reutilizados | 5 | 0 | 0 / 0 |

Ambos detectores coincidieron con sus snapshots existentes. La validación de mapping G2 conservó cuatro sondas exitosas (criaturas, DataTable, equipamiento y release reciente). La reconciliación de archivo en ambas corridas reportó 4/4 archivos, 219 archivados y 219 restaurados con checksum válido. La base de datos y los datos originales no se modificaron durante `dry-run`; el único error observado fue la ausencia inicial de `update_runs`, corregida para tratarla como historial aún no creado.

Las ejecuciones reales `update` de no-cambio finalizaron para Maine y Augusta con estado `no_change`, las tres etapas reutilizadas y el snapshot SQLite reutilizado sin reindexación. Última medición: G1 11.2 s, G2 32.9 s; ambos reutilizaron cinco hashes, leyeron cero bytes de contenedor y verificaron su archivo de candidato. La diferencia de duración incluye el recorrido de presupuesto SSD y verificación de archivos históricos; no se interpreta como rendimiento relativo de los juegos. El estado SSD medido tras las corridas fue 3,055,960,064 bytes asignados de 5,000,000,000 iniciales (máximo 10,000,000,000); integridad SQLite `quick_check(1)=ok`. La consulta final posterior al nuevo plan emitió `status` (4,844 B), `changes` (3,875 B) y `unresolved --limit 10` (4,556 B), todos por debajo de 8 KB.

**Cobertura parcial:** los hashes binarios siguen siendo por contenedor; el grafo tiene cobertura parcial. Cambios internos de paquete se detectan como cambio de contenedor y fuerzan reprocesamiento amplio. Las tarjetas, iconos y mapas respetan el límite de 250 recursos por categoría por ejecución; los candidatos restantes se informan como parcial. Identificadores de traducción sin resolver permanecen pendientes, no se reportan como eliminados. No se aplica automáticamente ningún candidato al catálogo.

## Pruebas

`test_update_engine.py` comprueba invalidación por contenedor, inventario compartido y mapping; bloqueo cuando la nueva mapping carece de compatibilidad; primera baseline; metadata de build; reutilización sin reindex; diferencias sintéticas de variante/raid, rebalanceo, loot, traducción y textura; recuperación de etapa; fallo de archivo que conserva el candidato; eliminación solo con fuente completa; y rutas privadas en reportes. La suite de storage también valida el agotamiento de cuota sin borrar datos. Se ejecuta con `PYTHONWARNINGS=error::ResourceWarning`; 95 pruebas pasan. La recuperación completa del CLI tras una interrupción de proceso no se simuló contra instalaciones reales; se verificó la selección del último intento de cada etapa y el control de identidad permanece en `--resume`.
