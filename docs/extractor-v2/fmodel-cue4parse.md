# FModel y CUE4Parse

## Instalación y perfiles observables

- El binario FModel local es PE Windows x64; las cadenas de metadatos confirman FModel `4.4.4.0` y commit de aplicación `39a465a2ebef70f45b5357d9616571f0289576f3`. Incluye .NET 10 app host y referencias a `CUE4Parse`, `CUE4Parse_Conversion` y `CUE4Parse-Natives`.
- Los árboles exportados usan los nombres de proyecto `Maine` (Grounded 1) y `Augusta` (Grounded 2). Esto verifica el nombre exportado; el perfil seleccionado y sus ajustes de UI son `probable`, no verificados.
- No se pudo determinar la versión de Unreal seleccionada por perfil, build objetivo exacto de FModel, el SHA de CUE4Parse embebido, mapping activo/procedencia, idioma/export options configurados ni ajustes personalizados. FModel no se ejecutó porque el host no tiene Windows/WSL y no se quiso tocar su configuración bajo Wine.
- Un directorio local candidato contiene un archivo `.usmap`; otra carpeta de mappings está vacía. No se inspeccionó ni copió su contenido. La selección activa por FModel sigue desconocida.

## Archivos y conversión

- Grounded 1: paquetes de instalación incluyen `.pak`, `.ucas` y `.utoc`; el export existente Maine es JSON-only.
- Grounded 2: instalación IoStore con `.pak`, `.utoc` y `.ucas`; el export Augusta contiene JSON y PNG además de 11 archivos `.locres` y un `.locmeta`.
- Los JSON de FModel representan exports serializados y sus propiedades/referencias. Las imágenes ya exportadas son PNG. El export no demuestra que cada DataTable, paquete o clase esté completo.
- Para propiedades unversioned se necesita un `.usmap` compatible con el build. Contenedores cifrados requieren su AES key. Ambas son dependencias de montaje/decodificación; las claves y mapping binario se mantienen privados.

## Viabilidad CUE4Parse

**Probable: sustituir FModel como lector de producción para objetos seleccionados**, preservando FModel como inspector manual de respaldo. CUE4Parse ofrece `DefaultFileProvider`, carga de paquetes/objetos, imports, tablas, FText y referencias; su repositorio oficial documenta `.pak`, `.utoc`, `.ucas`, `.uasset`/`.umap`, `.usmap` y `UTexture2D.Decode`. CUE4Parse-Conversion añade exportadores de tipos gráficos. El formato de entrada del v1 ya es JSON normalizado, por lo que se recomienda un adaptador desde objetos CUE4Parse a ese contrato en lugar de reescribir la lógica de dominio.

El proyecto upstream es Apache-2.0, separado del FModel GPL-3.0. La release upstream observada el 2026-12-02 es `1.2.2.202612`; esta no identifica la versión embebida por FModel. Deben fijarse versiones y revisar avisos/licencias transitivas al crear el proyecto .NET. Referencias: [CUE4Parse](https://github.com/FabianFG/CUE4Parse), [releases](https://github.com/FabianFG/CUE4Parse/releases), [FModel submodule](https://github.com/4sval/FModel/blob/dev/.gitmodules).

La compatibilidad Maine/Augusta aún requiere prueba real. El host de esta fase carece de .NET, así que no se instaló SDK ni se montaron paquetes con CUE4Parse. Un lector directo deberá comprobar version container, claves, mapping, serialización de DataTable/Blueprint y referencias contra muestras exportadas pequeñas.

## CLI/MCP existentes

No se descargó ni ejecutó ningún proyecto externo.

- [sinnafuls/cue4parse-mcp](https://github.com/sinnafuls/cue4parse-mcp) ofrece CLI/MCP, búsqueda, propiedades, DataTables, JSON, texturas y dependencias, pero apunta a Windows x64 y requiere revisar su dependencia ImageSharp 3.1.12 señalada en su propio README con advisories. También puede descargar mappings/keys configurados, lo que no conviene automatizar para este flujo.
- [f14XuanLv/CUE4Parse-MCP](https://github.com/f14XuanLv/CUE4Parse-MCP) se describe como read-only con paginación y consultas acotadas, pero requiere .NET 10. Licencia, mantenimiento y compatibilidad exacta con Maine/Augusta siguen sin comprobarse.

Para producción conviene un CLI Aphidex pequeño, determinista y versionado sobre CUE4Parse NuGet. Mantener `CUE4Parse` y `CUE4Parse-Conversion` fijados a la misma versión, revisar dependencias transitivas/licencias y comenzar con muestras existentes pequeñas; la conversión trae ImageSharp y SkiaSharp, por lo que la ruta de texturas requiere revisión específica. Un MCP podría ser una interfaz opcional de investigación; no debe ser dependencia permanente ni transmitir dumps a un modelo.

## Fase 1R: selección del SDK y condición de POC

La versión estable observada de ambos paquetes es `1.2.2.202612`, con destino `net10.0`; se selecciona SDK .NET 10 LTS por compatibilidad directa. La instalación local es aislada y no modifica proyectos ni SDK globales. El CLI mínimo propio sigue siendo preferible a adaptar proyectos externos MCP/CLI, que añaden dependencias y todavía no demuestran compatibilidad Maine/Augusta.

**Bloqueado para leer paquetes:** el host conserva instalaciones/exportaciones y un candidato de mapping, pero no hay evidencia verificable del perfil activo de FModel, su Unreal version/build ni que el mapping candidato corresponda a cada juego. No cargarlo por nombre ni generar/reemplazar mappings. Recuperar la configuración de la estación Windows donde FModel funcionaba y confirmar mapping/build/plataforma; después ejecutar una POC desechable y pequeña con JSON FModel de comparación.
