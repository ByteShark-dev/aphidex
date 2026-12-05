# Localización y gráficos

## Localización

El export Augusta contiene 11 `.locres` y un `.locmeta`. Sus culturas de recurso observadas son `de`, `en`, `es`, `es-MX`, `fr`, `it`, `ja`, `ko`, `pt`, `zh` y `zh-Hans`; no aparece `pt-BR` ni `ru` en ese inventario `.locres`. Maine tampoco tiene un conjunto `.locres` validado en esta inspección. Los bundles `StringTableBundleSet` de ambos juegos son una fuente distinta y sí incluyen EN, es-MX, es-ES y pt-BR. La presencia de un archivo no prueba que su texto esté completo ni que una traducción corresponda a un build activo.

La copia de investigación `AphidexLocalizationDumper_v1` contiene:

- `build_creature_localization_requests.py`: busca `Table_CharacterData.json` y `Table_Items_KeyItems.json`, recorre referencias FText con `StringTableID`/`StringID` y emite requests ordenadas por entidad/campo/IDs en TSV.
- `Scripts/main.lua`: requiere UE4SS; carga `BP_CreativeModeSettings`, crea un portador de IDs y llama `UserInterfaceStatics:IsValidLocalizedString`/`GetLocalizedString`, luego escribe `localization_<culture>.tsv` con cultura, fuente, entidad, campo, IDs, texto y estado.
- `cultures.txt` lista 13 culturas candidatas, incluido `pt-BR`; no significa por sí solo que estén realmente disponibles/resueltas en la instalación.

En la instalación Augusta se encontró el mod habilitado por carpeta con 13 TSV (`de`, `en`, `es-ES`, `es-MX`, `fr`, `it`, `ja`, `ko`, `pt`, `pt-BR`, `ru`, `zh-Hans`, `zh-Hant`). Cada archivo observado tiene 433 filas `ok`; sus claves `(source, entity, field, stringTableId, stringId)` coinciden exactamente con las 433 requests. En pt-BR, 424 de 433 valores difieren del control EN y 9 son iguales; los valores no se copiaron ni publicaron. Esto comprueba que los TSV contienen resultados resueltos y diferenciados, no que el menú cambió antes de cada dump ni que correspondan al mismo build actual: los archivos no contienen build/plataforma y el juego no se inició en Fase 0.

El mod depende de objetos y funciones del juego cargados, del idioma efectivo y de la resolución runtime del `FText`. Cambiar cultura en el juego antes de cada dump evita aceptar un texto que siga usando la tabla/cultura cargada previamente; `aphidexdumpall` no es evidencia de cambio efectivo. Confirmar siempre que el bestiario del menú cambió y contrastar con mismo-build EN/es-MX. Los TSV locales son evidencia de investigación, pero sin build ni verificación del menú no satisfacen todos los criterios del Issue #10. Un fallback o fila no resuelta nunca se cataloga como traducción oficial.

Un lector estático podría resolver `FText` con namespace/key y fuente si encuentra `locmeta` + `locres` compatibles; `StringTable`/DataTable/row names se pueden recorrer en paquetes y unir con references por ID. CUE4Parse puede leer objetos y localisation resources, pero no garantiza evaluar todos los tipos de history, argumentos de formato, valores generados, entradas cargadas en runtime o tablas construidas por código. Comparar salida directa contra dump existente por (build, culture, stable ID, field, namespace/key), reportando missing/ambiguous/fallback, sin sobrescribir una etiqueta por similitud de texto. Para texto dinámico/actual-culture o valores de instancia, UE4SS sigue siendo el método de referencia.

## Fase 4B — resolución directa de los IDs de StringTable

El comando permanente es `python tool/game-reader-poc/data_engine.py localization ...`:

```text
python tool/game-reader-poc/data_engine.py localization cultures grounded1
python tool/game-reader-poc/data_engine.py localization extract grounded2 --all-locales
python tool/game-reader-poc/data_engine.py localization extract grounded1 --locale es
python tool/game-reader-poc/data_engine.py localization resolve grounded2 Aphid --locale en
python tool/game-reader-poc/data_engine.py localization coverage grounded2
python tool/game-reader-poc/data_engine.py localization unresolved grounded2
python tool/game-reader-poc/data_engine.py localization diff grounded2
```

Acciones: `cultures`, `extract --locale <culture>` o `extract --all-locales`, `resolve <entity_id> [--locale <culture>]`, `coverage`, `unresolved` y `diff`. `summary` es la salida predeterminada; `changes` compara snapshots y `full --out <ruta-relativa>` guarda registros detallados bajo el scratch privado. No hay escritura en `assets/data`, `lib` ni catálogos.

Además de `.locres`/`.locmeta`, ambos juegos contienen recursos `StringTableBundleSet` bajo rutas localizadas. Los paquetes empaquetan una lista ordenada de tablas; `StringTableID` numérico indexa esa lista desde 1 y `StringID` numérico identifica la fila por `Value.ID`. Esto se verificó con pares reales y textos asociados, no inferido de la similitud entre números. No es un `FTextHistory::StringTableEntry` estándar ni se encontró un `UStringTable` independiente: la identidad serializada es un par de enteros y `StringTableName` puede ser `None`. La función runtime propia `UserInterfaceStatics:IsValidLocalizedString`/`GetLocalizedString` continúa siendo necesaria para identidades que no aparecen en los bundles.

El resolver estático usa CUE4Parse, Asset Index y bundles del snapshot. Selecciona automáticamente el bundle `Release_n_n` más reciente para Augusta y conserva recursos separados `enus`, `esmx`, `eses` y `ptbr`; la cultura genérica `es` no se usa como alias. Guarda los textos de bundle una sola vez por identidad/cultura/recurso y enlaza las filas de entidades en SQLite. Los paquetes fuente y bundles se cachean; salida detallada se mantiene en el scratch privado.

**Muestras directas verificadas:** Maine `(StringTableID=2, StringID=1065)` resuelve el nombre de `BestiaryBlackOx` y `1066` su descripción; los recursos EN, es-MX, es-ES y pt-BR producen valores propios. Augusta Release 0.6 resuelve, entre otras, `BestiaryTermiteNymph` (`2/3578` nombre, `2/3579` descripción) en las cuatro culturas. Esto prueba resolución de esas entradas del snapshot, no certifica por sí solo oficialidad editorial.

**Cobertura de las corridas activas:** Maine descubrió 70 paquetes fuente, asoció 2,405 entidades y 10,111 referencias; resolvió 8,292 pares identidad/cultura mediante bundles (2,073 identidades × cuatro culturas). Augusta `public_test_build`, build `26399478`, descubrió 153 paquetes, asoció 3,841 entidades y 14,349 referencias; resolvió 592 pares (148 × cuatro culturas). Las ejecuciones duraron aproximadamente 87.3 s y 153.9 s, respectivamente. Maine reutilizó 53,652,728 bytes de caché; Augusta realizó su primera exportación selectiva de 153 paquetes fuente y cuatro bundles, no una exportación completa del juego. Los resultados quedan parciales: las identidades numéricas sin fila correspondiente siguen sin resolver.

Un ejemplo no resuelto en Augusta es `BestiaryLadybugSaddled` `(2,2058)`; sus recursos de Release 0.6 no contienen esa fila. Su descripción usa `StringID=-1`. No se asigna un texto por coincidencia de nombre u otra referencia histórica. `.locres` del juego tiene una entrada por recurso cultural y no resuelve estas identidades numéricas.

Las culturas del juego observadas en los bundles son `en`, `es-MX`, `es-ES` y `pt-BR` para ambos títulos. El asset `OptionsLanguages` de Augusta distingue español de México, español de España y portugués de Brasil; la existencia de un bundle demuestra contenido del build, no certificación editorial. Otros `.locres` culturales no se convierten en idiomas de texto de juego cuando no hay bundle ni entrada que resuelva la identidad.

La clasificación queda parcial por pares no presentes en los bundles, referencias no válidas y campos runtime. Los TSV históricos no fueron fuente de traducción ni referencia de igualdad: son dumps requestados con UE4SS, carecen de build certificado y no incluyen `(2,2058)`. El dumper solo procesa pares explícitos de su TSV; para cerrar las identidades residuales el propietario debe ejecutar el mod contra la instalación/build activo y las culturas efectivas, exportando esas requests faltantes. No es necesario volver a exportar los paquetes ya indexados. No se certificaron traducciones oficiales, no se incorporó pt-BR a producción y el Issue #10 permanece abierto.

Los nombres visibles de G2 incluyen formato/cultura del juego y pueden depender de la cultura runtime. Mantener por separado identidad numérica, cultura del bundle, texto extraído y procedencia. Un fallback, `DefaultText` sin cultura coincidente o TSV sin build validado no se etiqueta como traducción oficial.

Unreal `FText` conserva history además del string; Namespace + Key identifican texto localizado y Source String valida que el recurso no esté stale. Por eso `ToString()` runtime es una muestra resuelta, no una fuente de identidad. Referencia: [Epic Text Localization](https://dev.epicgames.com/documentation/unreal-engine/text-localization-in-unreal-engine).

## Fase 4C — cobertura de bundles incrementales

El Asset Index activo contiene 17 `StringTableBundleSet` de Maine y 66 de Augusta. Los 17 de Maine corresponden a BaseGame; sus tags de cultura incluyen `en`, `enus`, `eses`, `esmx`, `ptbr` y `ruru` entre otros recursos. Augusta contiene seis releases (`Release_0_1` a `Release_0_6`) por cada una de 11 culturas (`de-DE`, `en`, `es-ES`, `es-MX`, `fr-FR`, `it-IT`, `ja-JP`, `ko-KR`, `pt-BR`, `zh-CN`, `zh-TW`); no se encontró ruso en sus bundles. CUE4Parse exportó los 83 paquetes indexados sin errores. Los JSON suman 74,329,675 bytes para Maine y 64,199,969 para Augusta. La clasificación de culturas refleja recursos presentes, no certificación editorial.

Augusta distribuye contenido de forma incremental: Release 0.1 contiene 176 tablas/10,625 entradas; 0.2, 12/242; 0.3, 23/2,388; 0.4, 17/602; 0.5, 133/3,816; y 0.6, 24/751. `StringTableID` es un índice local al bundle, no una clave global. El índice 33 cambia de nombre de tabla entre releases; para 129 de los 176 índices se observaron nombres de tabla distintos en al menos una release. La unión valida `table_key`, preserva release y deja cruces de contexto ambiguos; 15 claves de tabla/ID repetidas en EN tuvieron textos idénticos en la muestra comparada.

**Muestra Ladybug Saddled:** la identidad `(2,2058)` está referenciada por `Table_Items_RacingBuggies` en el snapshot Augusta activo (`public_test_build`, build `26399478`). El par sí aparece en `Release_0_3`, tabla `game/items`, con el texto inglés “Ladybug Buggy”; no está en Release 0.6. Se conserva la procedencia Release 0.3, sin describirlo como entrada de la release más reciente. La unión multi-release explica por qué elegir únicamente el bundle más reciente reducía la cobertura. `StringTableID=2` corresponde a `game/items` en las seis releases.

El primer inventario de identidades Augusta consultadas encontró 2,601 pares resolubles al unir releases y 1,470 ausentes de todos los bundles; dos pares (`13/55`, `13/52`) cruzan contextos incompatibles y son ambiguos. Estos conteos no equivalen a cobertura de entidades o textos visibles, y deben recalcularse con el índice de referencias completo. En la base de Fase 4B, el denominador anterior de Augusta era 4,073 identidades únicas de texto, 14,349 referencias de origen y 3,841 entidades; Maine era 2,405 entidades asociadas, 10,111 referencias y 2,073 identidades en cuatro culturas. No mezclar estos denominadores ni equiparar referencias internas con nombres/descripciones visibles.

El resolver de Fase 4C indexa cada bundle una vez por hash, almacena valores por identidad y contexto/release, escribe por transacción y reporta ambigüedades. La relectura de cachés confirmó 17/17 índices Maine y 66/66 Augusta reutilizados, con 32,573,693 y 27,621,844 bytes de índices respectivamente. Se añadieron tags de cultura Russian para Maine; `extract --all-locales` excluye `en-generic`, que no debe confundirse con EN. Las medidas completas por cultura/categoría siguen pendientes porque la lectura de exports fuente se detuvo por espera de I/O del Toshiba (`blk_mq_get_tag`); no se interpreta como fallo de CUE4Parse ni como ausencia de entradas. La baseline 4B permanece intacta.

Se añadieron comandos `localization runtime-requests` y `runtime-import` para solicitar pares numéricos sin resolver al dumper existente y traer resultados a `localization_runtime_values`, separado de valores estáticos y editoriales. Cada solicitud lleva snapshot, build, cultura solicitada y pares deduplicados; el propietario debe confirmar cultura efectiva, plataforma y fecha UTC antes de importar. El dumper actual consulta solo pares TSV y no enumera tablas completas. No se generaron solicitudes runtime en esta sesión debido al bloqueo de lectura del almacenamiento; tampoco se inició el juego ni se cambió su idioma. Para continuar, resolver la I/O del Toshiba, correr muestras pequeñas desde la caché estática y después generar TSV por cultura. No cerrar el Issue #10.

## Recursos gráficos

- El catálogo Aphidex registra tarjetas normales/doradas e iconos como rutas de asset; los recursos ya empacados son PNG/WEBP. El importador G2 actual copia tarjetas de la exportación FModel y tiene asociaciones explícitas para algunos casos especiales.
- El export Augusta incluye 5,812 PNG además de JSON; Maine exportado solo incluye JSON. Esto acredita imágenes exportadas de G2 y metadata de assets de G1, no una extracción completa de cada clase gráfica.
- CUE4Parse expone `UTexture2D.Decode` y CUE4Parse-Conversion tiene exportadores de texturas/modelos. Por ello texturas independientes son una ruta probable directa. Atlas requieren extracción de regiones/material UV, sprites y materiales pueden requerir composición, y capturas de modelos en escena pueden requerir juego o renderizador externo. No se verificó la composición interna de cada recurso.
- No se encontró un automatizador de capturas versionado en este repo. `tool/import_aphidex_1_3.py` consume capturas externas con asociaciones explícitas y verificadas; capturas actuales parecen entrada curada. La ubicación y herramienta local de captura quedan desconocidas fuera de los scripts observados.
- No reemplazar imágenes del catálogo durante esta fase. En Fase 1 comparar una textura de tarjeta y un icono pequeños contra el PNG FModel existente, incluyendo dimensiones, alpha, color y hash, sin regenerar lote.
