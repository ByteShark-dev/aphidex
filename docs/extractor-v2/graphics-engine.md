# Graphics Engine — Fase 5

Estado: **vertical validada; lote selectivo ejecutable; cobertura parcial**. No modifica assets de producción, catálogos ni UI.

## Comandos

La herramienta usa `device.local.json` ignorado por Git. Las rutas, .NET SDK, caché y scratch privados se resuelven desde esa configuración.

```sh
python tool/game-reader-poc/graphics_engine.py doctor
python tool/game-reader-poc/graphics_engine.py discover grounded1 --type creature-card --limit 20
python tool/game-reader-poc/graphics_engine.py extract grounded2 --asset 'Augusta/Content/Blueprints/Items/Icons/CreatureCards/T_UI_Tier0_Aphid.uasset' --type creature-card --entity-id aphid
python tool/game-reader-poc/graphics_engine.py extract-batch grounded1 --type gold-card --limit 20
python tool/game-reader-poc/graphics_engine.py coverage grounded2
python tool/game-reader-poc/graphics_engine.py unresolved grounded2 --type map --limit 20
python tool/game-reader-poc/graphics_engine.py diff grounded2
python tool/game-reader-poc/graphics_engine.py archive grounded1
python tool/game-reader-poc/graphics_engine.py restore --archive /ruta/privada/graphics.tar.gz
python tool/game-reader-poc/graphics_engine.py backup-db
```

`extract-batch` limita por defecto a 50 y admite hasta 250 rutas indexadas por ejecución. Cada lote inicia una sola sesión CUE4Parse y reutiliza el provider durante la decodificación. Los lotes admiten tarjetas normales/doradas, iconos y recursos de mapa. `texture` genérico solo se exporta por ruta explícita; el inventario completo de texturas no se decodifica de forma indiscriminada. Los fallos quedan en logs privados y no se convierten en filas de eliminación.

Las rutas del Asset Index conservan el prefijo Maine/Augusta; el nombre relativo se adapta al lector CUE4Parse. Una migración local al abrir SQLite corrige filas gráficas anteriores únicamente cuando encuentra una ruta exacta equivalente en `snapshot_assets`.

## Lectura y decodificación

- CLI .NET aislado existente: SDK 10.0.404, compilación en scratch SSD; no se instaló otro SDK.
- `CUE4Parse` y `CUE4Parse-Conversion` `1.2.2.202612`; `StbImageWriteSharp` `1.16.7` para PNG.
- Conversion invoca `AssetRipper.TextureDecoder` `2.6.2` en el grafo resuelto de NuGet. El nuspec de Conversion declara ImageSharp `3.1.12`, pero no apareció en el grafo de ejecución resuelto por `dotnet list package --include-transitive`; se dejó el pin central `3.2.1`. `dotnet list package --vulnerable --include-transitive` informó cero paquetes vulnerables con las fuentes disponibles el 2026-12-05. Repetir esa comprobación al cambiar versiones.
- Fuentes/licencias: [CUE4Parse](https://github.com/FabianFG/CUE4Parse) (Apache-2.0), [AssetRipper.TextureDecoder](https://github.com/AssetRipper/AssetRipper.TextureDecoder) (MIT), [StbImageWriteSharp](https://github.com/StbSharp/StbImageWriteSharp) (MIT o dominio público), [CUE4Parse-Conversion](https://github.com/FabianFG/CUE4Parse/tree/master/CUE4Parse-Conversion). FModel no se incorpora como dependencia.
- La conversión normaliza RGBA/BGRA/RGB/G8 a RGBA y rechaza formatos no implementados. Valida dimensiones, canales, transparencia, longitud decodificada, CRC de cada chunk, descompresión IDAT y hash PNG frente a los metadatos del lector.

## Cobertura real de las muestras

Snapshots: Maine `7b047c0754b29f87b3681e5d`; Augusta `4ebd58b853427e6a11db6077` (`public_test_build`, Steam Build `26399478`). Las rutas y salidas completas están en el SQLite/logs privados; no se versionan imágenes de juego.

| Juego | Categoría | Validado en SQLite | Muestra vertical | Resultado observado |
|---|---:|---:|---|---|
| Grounded 1 | tarjeta normal | 22 | Aphid y tarjetas de jefes | 128×128, 8 mips, alfa presente |
| Grounded 1 | tarjeta dorada | 21 | Aphid Gold | 128×128, 8 mips, alfa presente |
| Grounded 1 | icono de objeto/equipamiento | 8 | Black Ox Sword, Acorn Chest, Acorn | 128×128, 8 mips, alfa presente |
| Grounded 1 | mapa | 6 | `T_UI_MapData_Oak` | 1024×1024, 1 mip, alfa presente |
| Grounded 2 | tarjeta normal | 22 | Aphid y tarjetas de jefes | 128×128, 1 mip, alfa presente |
| Grounded 2 | tarjeta dorada | 21 | Aphid Gold | 128×128, 1 mip, alfa presente |
| Grounded 2 | icono de objeto/equipamiento | 8 | Black Ox Sword, Acorn Chest, Acorn | 128×128, 1 mip, alfa presente |
| Grounded 2 | mapa | 2 | `T_UI_DataImage` y `T_UI_MapMarker_01` | 512×512 opaco y 64×64 transparente |

Las corridas por lote iniciales seleccionaron 20 tarjetas normales y 20 doradas, 5 iconos y 5 rutas de mapa por juego (además de las muestras verticales previas). Grounded 2 devolvió 1 textura de mapa en ese lote; cuatro rutas candidatas fallaron agrupadas con `InvalidDataException: Selected package has no UTexture2D export`. Una vez corregida la clave de Asset Index, Grounded 1 normal procesó 20/20; las 2 ya presentes se reutilizaron. Los lotes se limitan a candidatos nombrados, no son una promesa de cobertura total.

Los Aphid Gold de Maine y Augusta tienen el mismo hash fuente y los mismos hashes de RGBA y PNG (`159f829b…` para PNG): contenido idéntico comprobado. Los Aphid normales difieren entre juegos. La vista de ambas tarjetas normales confirma orientación legible y transparencia; dimensiones y alfa se validan automáticamente en todas las imágenes exportadas.

Los nombres encontrados en carpetas de iconos solo son candidatos: la presencia en el Asset Index no certifica asociación semántica. La extracción individual admite `--entity-id`; el lote registra el paquete y deja la asociación sin resolver si el Asset Graph/importador no la aporta.

## Comparación y límites

- No se halló una imagen FModel del mismo recurso y build para comparar píxel a píxel. La paridad visual contra FModel queda **no probada**. Los metadatos de texturas ya habían coincidido en exports serializados, pero eso no valida orientación/color final.
- `T_UI_DataImage` de Augusta es una textura opaca de 512×512, mientras `T_UI_MapMarker_01` es un marker de 64×64; no se presentan como capas equivalentes. La composición total del mapa, sprites/atlas, materiales dinámicos y recursos de Buggies siguen parcialmente investigados.
- La salida PNG preserva RGBA decodificado. No se genera un derivado optimizado ni se normalizan dimensiones; los originales gráficos del juego y los recursos de producción Aphidex no se alteran.
- `diff` compara hashes de mip original y separa snapshots/builds; no infiere eliminaciones desde fallos de lectura. Identidad de contenido requiere que coincidan el mip, RGBA decodificado, PNG y versión del decodificador.

## Archivo e híbrido SSD/HDD

El SQLite activo, índices, paquetes NuGet y scratch siguen en el almacenamiento XDG del SSD. Los PNG, sidecars y logs temporales se procesan allí. `archive` crea TAR.GZ agrupados por juego/snapshot en el destino privado `graphicsArchiveRoot`, verifica cada hash del manifiesto y el checksum del contenedor, y registra ruta/procedencia en SQLite. No expulsa archivos activos por defecto; `--evict` es una opción explícita que solo elimina después de verificar el archivo. `restore` valida rutas seguras y hashes al recuperar.

`backup-db` usa `sqlite3.Connection.backup` hacia un archivo temporal en Toshiba, verifica `integrity_check`, tamaño/páginas y hash, y publica el destino mediante renombrado atómico con manifiesto lateral. Las baselines originales se conservan.

Mediciones de la muestra previa a la última tanda: 3,045,974,016 bytes asignados; después de los lotes, `storage_budget.py --no-record` informó **3,051,581,440 bytes** y `within_initial_budget` (límite inicial 5,000,000,000; no se acercó al máximo autorizado de 10,000,000,000). Se crearon cuatro archivos de graphics agrupados: 219 ficheros, 4,063,680 bytes sin comprimir y 3,588,107 bytes comprimidos. No se eliminaron copias SSD. `PRAGMA quick_check(1)` devolvió `ok` después de las filas gráficas.

El respaldo SQLite creado mediante API ocupa 713,543,680 bytes; SHA-256 `0f5a9213924661ef39cc793bd01c7bc716aff7e767e6c854691d5b1bfed26cbf`. La copia devolvió `integrity_check=ok` y conserva 110 registros gráficos. El manifiesto y la copia permanecen en el archivo privado de Toshiba.

El diagnóstico acotado no mostró errores recientes para Toshiba. Un worker global en estado D era `kworker/u33:3-i` (`rb_allocator`), sin proceso extractor en estado D ni descriptor de usuario hacia el HDD. El archivo se completó sin bloqueo; no se atribuye causa raíz a los bloqueos históricos.

## QA

```sh
python -m py_compile tool/game-reader-poc/graphics_engine.py tool/game-reader-poc/test_graphics_engine.py
PYTHONPATH=tool/game-reader-poc PYTHONWARNINGS=error::ResourceWarning python -m unittest test_graphics_engine
```

Las regresiones cubren clasificación de recursos, PNG/canales/alfa/CRC, rutas seguras, archivo/verificación/restauración, expulsión explícita y respaldo SQLite consistente. Se valida manualmente una tarjeta normal por juego. No se inicia Fase 6.
