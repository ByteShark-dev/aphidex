# Entorno y artefactos locales

## Estación y proyecto

- Host Linux x86_64 CachyOS; shell configurada `/bin/fish`. La Toshiba está montada como NTFS (`ntfs3`); su UUID y todas las rutas concretas están solo en `device.local.json`.
- Repo canónico: `ByteShark-dev/aphidex`, rama `main`, HEAD `b93fc88dc9e4c5a9ec6349df91f3004dc38d48be`, limpio y alineado con `origin/main` al iniciar la fase. Había tres stashes preexistentes; se preservaron.
- La carpeta de sesión no era el repo. La copia canónica de Aphidex está bajo la raíz Toshiba configurada localmente; no se creó una copia nueva.
- Política DevKit declarada: v0.5.1. El `devkit.py` local no publica una versión de paquete verificable. El preflight Linux reconoció el perfil y Toshiba sin bloqueo. Avisó diferencias de Flutter/PATH, variables Android SDK no configuradas y JDK bajo Temp; no se alteraron.

## Herramientas detectadas

| Herramienta | Estado observado |
|---|---|
| Python | Python 3.14.10 disponible |
| Flutter | 3.47.7 stable, build del 2026-10-08 |
| Dart | 3.13.5 incluido en Flutter; el shim `/usr/bin/dart` falla con `unionfs failed`, pero el Dart empaquetado por Flutter funciona |
| .NET SDK/runtime | SDK 10.0.404 / runtime 10.0.15 disponible en toolchain aislada por usuario; no añadido al PATH global |
| PowerShell, Windows y WSL | `pwsh`, `powershell.exe`, `wsl.exe` y `wslpath.exe` no encontrados |
| Wine | 11.22 disponible; no se usó para lanzar FModel ni UE4SS |
| Android | SDK Linux registrado en DevKit y SDK Windows en Toshiba; no relevantes para leer paquetes UE |

El SDK .NET se instaló en un directorio de toolchain local ya existente, con descarga oficial verificada por SHA-512 (243,138,887 bytes); dependencias base de Linux presentes. No se instalaron paquetes de sistema.

La estación activa no es Windows ni WSL. Los árboles NTFS comparten artefactos con formato Windows; los scripts shell/Python del extractor v1 consumen exports sobre el montaje Linux. Esto hace probable el flujo histórico Windows/FModel → NTFS → Linux/Python, pero no prueba qué host hizo cada export ni la configuración de la sesión FModel.

## Instalaciones y exportaciones

Las raíces concretas de Grounded, Grounded 2, FModel, UE4SS, extractor v1, dumper y exports se guardan en `device.local.json`.

| Recurso | Evidencia y tamaño observado |
|---|---|
| Grounded 1 | Instalación local presente con proyecto interno `Maine`, ejecutable WinGDK y paquetes `.pak`/`.ucas`/`.utoc`; el contenedor principal UCAS observado mide 10,574,850,896 bytes. |
| Grounded 2 | Instalación local presente con proyecto interno `Augusta`, ejecutable WinGDK y paquetes `.pak`/`.ucas`/`.utoc`; el contenedor principal UCAS observado mide 37,998,286,192 bytes. |
| FModel exports Maine | 51,976 JSON, 2,163,898,133 bytes (aprox. 2.02 GiB). No hay imágenes en ese árbol exportado. |
| FModel exports Augusta | 81,534 archivos, 8,329,936,956 bytes (aprox. 7.76 GiB): 75,707 JSON, 5,812 PNG, 11 LOCRES, 1 LOCMETA y 3 ZIP. |
| Extractor v1 | Raíz local de aprox. 4.4 GiB con múltiples outputs; un output principal inventariado contiene 108 archivos/588,219,230 bytes y QA `PASS_WITH_SOURCE_WARNINGS`. No se regeneró. |
| UE4SS Localization Dumper | Mod `AphidexLocalizationDumper` presente en la instalación Augusta; `Output` contiene dumps TSV de 13 culturas con 433 filas por archivo. No se cambió ni ejecutó el juego. |
| Espacio Toshiba | 824 GiB libres de 1.9 TiB observados en `df` durante la inspección. |

Las cifras de export son inventarios actuales; no equivalen a tamaño de instalación total ni a número de paquetes únicos. El índice SQLite del v1 contiene 81,475 filas solo para Augusta (~8,324,033,372 bytes) y ninguna para Maine. Por tanto está desfasado respecto de los árboles actuales: faltan Maine y 59 archivos/~5.9 MB de Augusta. No usarlo como inventario actual ni refrescarlo durante Fase 0.

## Configuración local y reservas

`device.local.json` contiene solamente rutas de dispositivo, perfiles privados del lector y observaciones locales de mappings. No contiene AES keys ni el binario mapping. Los perfiles UI de FModel y su mapping activo siguen desconocidos; los `.usmap` se inspeccionaron y probaron directamente por separado. Los TSV de UE4SS no incluyen identificador de build/plataforma.

## Fase 1R/1C: toolchain y lector directo

- Se recuperó un JDK Temurin 21 existente usado por Gradle 8.14 y se corrigió únicamente la ruta privada de DevKit, que apuntaba a un directorio temporal de QA ya no estable. Java y `javac` ejecutables; preflight posterior sin bloqueos. No se instaló otro JDK ni se cambió Minty Goals.
- .NET SDK 10.0.404 (runtime 10.0.15) instalado aisladamente bajo el toolchain local ya existente. Procedencia: Microsoft builds oficial; SHA-512 de release metadata validado antes de extraer; tamaño descargado 243,138,887 bytes; tamaño instalado medido localmente. No requiere paquetes globales ni sudo.
- NuGet CUE4Parse y CUE4Parse-Conversion `1.2.2.202612` apuntan a `net10.0`. El lector recomendado continúa siendo un CLI Aphidex pequeño sobre NuGet oficial.
- Los perfiles permanecen separados: `grounded1` = Maine y `grounded2` = Augusta; sus valores locales van en `device.local.json`. Fase 1 validó la copia Augusta 0.5 con mapping 5.6.1. Fase 2 detectó aparte la instalación Steam `public_test_build`, build `26399478`, Unreal 5.7 y mapping 5.7.4/build 3178075.
- POC de lectura acotada implementada en `tool/game-reader-poc/`: `doctor`, `list`, `inspect`, `export`, `references`, `texture`. Se validaron ambos providers y muestras semánticas contra exports FModel. La textura detecta y exporta metadatos JSON, pero no decodifica imagen.
- G1 Maine `.usmap` en `Ordenar` verificado con tres paquetes y paridad completa. G2 mapping 5.6.1/build 3052596 monta la copia Augusta 0.5; la instalación Steam public_test_build monta con mapping 5.7.4/build 3178075 y pasa cuatro sondas estructurales.
- G2 FModel export parece pertenecer a 0.6 (probable) mientras que la instalación local está en 0.5 (verificado). La paridad G2 entre muestras que no son Acorn Armor queda inconclusa hasta alinear builds. No se repitieron exports ni se regeneraron mappings.
- Issue #10 permanece abierto; el dumper UE4SS de mapping está disponible pero no existe evidencia de una generación automática configurada.

## Fase 2: snapshots de ramas

- El detector consume manifiestos Steam y `libraryfolders.vdf`; no confunde la copia Augusta 0.5 con la instalación Steam activa.
- SQLite local mantiene snapshots independientes por rama, Steam Build ID, releases internos, huella de contenedores y mapping. El primer snapshot `public_test_build` indexó 74,888 assets; la segunda ejecución reutilizó cinco SHA-256 y el inventario de paquetes.
- La rama queda como metadata y comparación no se limita a la rama; la identidad de contenido/mapping permite reusar el índice entre snapshots verificables que coincidan. No se necesita una instalación Stable separada para continuar.

## Fase 2B: grafo técnico

- Maine: la consulta del Bestiary Spider recorrió 7 packages, 34 nodos, 115 propiedades y 68 edges. Tras la primera verificación de SHA de los containers, una repetición usó las caches y tardó cerca de 6 s.
- Augusta: Termite King Bestiary recorrió 8 packages al límite de 40 nodos y persistió 127 propiedades/156 edges. Se observaron recursos de animación, malla, material y textura; no se certificaron referencias a gameplay o StringTables desde esa muestra.
- DataTable `DT_StatusEffects`: CUE4Parse RowMap permitió persistir 64 filas por key/hash. Las filas contienen objetos runtime serializados y se comparan por digest; no se exporta cada valor.
- Fase 2B mantiene `device.local.json` para datos privados y no modifica archivos de juego. El esquema/versionado del grafo invalida solo esa cache derivada, dejando intactos snapshots y hashes de containers.
