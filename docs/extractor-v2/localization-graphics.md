# Localización y gráficos

## Localización

El export Augusta contiene 11 `.locres` y un `.locmeta`. Sus culturas de recurso observadas son `de`, `en`, `es`, `es-MX`, `fr`, `it`, `ja`, `ko`, `pt`, `zh` y `zh-Hans`. No aparece `pt-BR` ni `ru` en ese inventario. La presencia del archivo no prueba que el texto esté completo ni que una traducción corresponda al build activo. Maine también tiene export JSON, pero no se inventarió un juego de locres validado para este reporte.

La copia de investigación `AphidexLocalizationDumper_v1` contiene:

- `build_creature_localization_requests.py`: busca `Table_CharacterData.json` y `Table_Items_KeyItems.json`, recorre referencias FText con `StringTableID`/`StringID` y emite requests ordenadas por entidad/campo/IDs en TSV.
- `Scripts/main.lua`: requiere UE4SS; carga `BP_CreativeModeSettings`, crea un portador de IDs y llama `UserInterfaceStatics:IsValidLocalizedString`/`GetLocalizedString`, luego escribe `localization_<culture>.tsv` con cultura, fuente, entidad, campo, IDs, texto y estado.
- `cultures.txt` lista 13 culturas candidatas, incluido `pt-BR`; no significa por sí solo que estén realmente disponibles/resueltas en la instalación.

En la instalación Augusta se encontró el mod habilitado por carpeta con 13 TSV (`de`, `en`, `es-ES`, `es-MX`, `fr`, `it`, `ja`, `ko`, `pt`, `pt-BR`, `ru`, `zh-Hans`, `zh-Hant`). Cada archivo observado tiene 433 filas `ok`; sus claves `(source, entity, field, stringTableId, stringId)` coinciden exactamente con las 433 requests. En pt-BR, 424 de 433 valores difieren del control EN y 9 son iguales; los valores no se copiaron ni publicaron. Esto comprueba que los TSV contienen resultados resueltos y diferenciados, no que el menú cambió antes de cada dump ni que correspondan al mismo build actual: los archivos no contienen build/plataforma y el juego no se inició en Fase 0.

El mod depende de objetos y funciones del juego cargados, del idioma efectivo y de la resolución runtime del `FText`. Cambiar cultura en el juego antes de cada dump evita aceptar un texto que siga usando la tabla/cultura cargada previamente; `aphidexdumpall` no es evidencia de cambio efectivo. Confirmar siempre que el bestiario del menú cambió y contrastar con mismo-build EN/es-MX. Los TSV locales son evidencia de investigación, pero sin build ni verificación del menú no satisfacen todos los criterios del Issue #10. Un fallback o fila no resuelta nunca se cataloga como traducción oficial.

Un lector estático podría resolver `FText` con namespace/key y fuente si encuentra `locmeta` + `locres` compatibles; `StringTable`/DataTable/row names se pueden recorrer en paquetes y unir con references por ID. CUE4Parse puede leer objetos y localisation resources, pero no garantiza evaluar todos los tipos de history, argumentos de formato, valores generados, entradas cargadas en runtime o tablas construidas por código. Comparar salida directa contra dump existente por (build, culture, stable ID, field, namespace/key), reportando missing/ambiguous/fallback, sin sobrescribir una etiqueta por similitud de texto. Para texto dinámico/actual-culture o valores de instancia, UE4SS sigue siendo el método de referencia.

Unreal `FText` conserva history además del string; Namespace + Key identifican texto localizado y Source String valida que el recurso no esté stale. Por eso `ToString()` runtime es una muestra resuelta, no una fuente de identidad. Referencia: [Epic Text Localization](https://dev.epicgames.com/documentation/unreal-engine/text-localization-in-unreal-engine).

## Recursos gráficos

- El catálogo Aphidex registra tarjetas normales/doradas e iconos como rutas de asset; los recursos ya empacados son PNG/WEBP. El importador G2 actual copia tarjetas de la exportación FModel y tiene asociaciones explícitas para algunos casos especiales.
- El export Augusta incluye 5,812 PNG además de JSON; Maine exportado solo incluye JSON. Esto acredita imágenes exportadas de G2 y metadata de assets de G1, no una extracción completa de cada clase gráfica.
- CUE4Parse expone `UTexture2D.Decode` y CUE4Parse-Conversion tiene exportadores de texturas/modelos. Por ello texturas independientes son una ruta probable directa. Atlas requieren extracción de regiones/material UV, sprites y materiales pueden requerir composición, y capturas de modelos en escena pueden requerir juego o renderizador externo. No se verificó la composición interna de cada recurso.
- No se encontró un automatizador de capturas versionado en este repo. `tool/import_aphidex_1_3.py` consume capturas externas con asociaciones explícitas y verificadas; capturas actuales parecen entrada curada. La ubicación y herramienta local de captura quedan desconocidas fuera de los scripts observados.
- No reemplazar imágenes del catálogo durante esta fase. En Fase 1 comparar una textura de tarjeta y un icono pequeños contra el PNG FModel existente, incluyendo dimensiones, alpha, color y hash, sin regenerar lote.
