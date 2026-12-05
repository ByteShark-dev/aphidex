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

## Fase 4 — extracción estática ejecutada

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

La implementación usa CUE4Parse y las tablas identificadas por Asset Index. Registra hashes de locres/locmeta, referencias y resultados por snapshot/cultura en SQLite. El lector registra las culturas compiladas desde el `.locmeta` del proyecto antes de llamar `ChangeCulture`, porque CUE4Parse valida contra esa lista; en la disponibilidad reportada se cuenta solamente `.locres` del proyecto, no los recursos del motor.

**Ejecuciones del snapshot activo:** Maine (snapshot `7b047c0754b29f87b3681e5d`) descubrió 70 paquetes fuente, procesó 70, asoció 2,405 entidades y 10,111 referencias; Augusta `public_test_build` (snapshot `4ebd58b853427e6a11db6077`) descubrió y procesó 153 paquetes, asoció 3,841 entidades y 14,349 referencias. Estas son relaciones de origen, no nombres resueltos. Cada una de las culturas físicas en los archivos del proyecto se pudo cargar, pero sus `.locres` contenían solo una entrada; no hubo texto de gameplay resuelto de forma verificable por namespace/key.

En ambos juegos las referencias `StringTableID`/`StringID` aparecen en la serialización CUE4Parse como tokens numéricos. El extractor conserva el `StringTableID`, `StringID`, fila, campo y paquete; las clasifica `string_table_reference_unresolved` hasta encontrar una asociación directa con un asset StringTable. No las consulta como Namespace/Key ni inventa fuente de texto. El inventario Asset Index de esta corrida no encontró paquetes cuyo nombre/ruta indique `StringTable`; no se concluye que las tablas no existan, solo que falta el enlace técnico que convierte esos IDs en una ruta o entrada cargable.

Las culturas físicas de Maine en estos paquetes son `ar`, `de`, `en`, `es`, `es-MX`, `fr`, `it`, `ja`, `ko`, `pt`, `ru`, `th`, `tr`, `zh`, `zh-Hans` y `zh-Hant`. Augusta tiene `de`, `en`, `es`, `es-MX`, `fr`, `it`, `ja`, `ko`, `pt`, `zh` y `zh-Hans`. Aunque los `.locmeta` enumeran otras culturas compiladas, su ausencia de `.locres` del juego impide tratarlas como disponibles; PT-BR y ruso no están en Augusta. El recurso `Engine.locres` no se usa para afirmar traducciones de gameplay.

Las corridas están clasificadas como parciales por las referencias StringTable aún no resueltas. Las tablas y los exports de paquetes se reutilizan desde caché; detalles de resolución permanecen en el scratch local. La primera extracción procesó 70 paquetes de Maine (35,930,780 bytes JSON; 15,035,220 bytes de respuestas) en 59.2 s. Augusta procesó 153 paquetes (55,336,642 bytes JSON; 14,632,489 bytes de respuestas) en 101.6 s. Los inventarios de recursos completos pesaron 6,532,849 bytes en Maine y 43,312,979 bytes en Augusta; incluyen recursos del motor para auditoría, aunque el resolver no los usa para traducciones del juego. Son medidas locales de estos snapshots/builds.

La primera corrida de Maine reutilizó 35,954,538 bytes de exportaciones/manifest; Augusta generó las exportaciones por primera vez y reutilizó 15,020 bytes del manifiesto. La repetición de consulta puede reusar las respuestas y los JSON, pero todavía debe volver a leer y recorrer los JSON para asociar las referencias. El reingreso de las 161,776 filas Maine tomó 185 s en Toshiba. Se añadió un guard de firma/conteo para no reescribir filas ya persistidas; el test lo cubre, aunque no se vuelve a medir su efecto con una segunda pasada masiva de Augusta. No hay una medición verificable de tokens en esta integración.

Los 13 TSV del dumper siguen siendo evidencia histórica, pero no se pueden declarar paridad con esta extracción: carecen de build/cultura efectiva certificables y el lector directo todavía no asocia IDs numéricos a tablas cargables. No se copiaron textos de TSV, no se certificaron traducciones oficiales, no se incorporó pt-BR a producción y el Issue #10 permanece abierto.

Unreal `FText` conserva history además del string; Namespace + Key identifican texto localizado y Source String valida que el recurso no esté stale. Por eso `ToString()` runtime es una muestra resuelta, no una fuente de identidad. Referencia: [Epic Text Localization](https://dev.epicgames.com/documentation/unreal-engine/text-localization-in-unreal-engine).

## Recursos gráficos

- El catálogo Aphidex registra tarjetas normales/doradas e iconos como rutas de asset; los recursos ya empacados son PNG/WEBP. El importador G2 actual copia tarjetas de la exportación FModel y tiene asociaciones explícitas para algunos casos especiales.
- El export Augusta incluye 5,812 PNG además de JSON; Maine exportado solo incluye JSON. Esto acredita imágenes exportadas de G2 y metadata de assets de G1, no una extracción completa de cada clase gráfica.
- CUE4Parse expone `UTexture2D.Decode` y CUE4Parse-Conversion tiene exportadores de texturas/modelos. Por ello texturas independientes son una ruta probable directa. Atlas requieren extracción de regiones/material UV, sprites y materiales pueden requerir composición, y capturas de modelos en escena pueden requerir juego o renderizador externo. No se verificó la composición interna de cada recurso.
- No se encontró un automatizador de capturas versionado en este repo. `tool/import_aphidex_1_3.py` consume capturas externas con asociaciones explícitas y verificadas; capturas actuales parecen entrada curada. La ubicación y herramienta local de captura quedan desconocidas fuera de los scripts observados.
- No reemplazar imágenes del catálogo durante esta fase. En Fase 1 comparar una textura de tarjeta y un icono pequeños contra el PNG FModel existente, incluyendo dimensiones, alpha, color y hash, sin regenerar lote.
