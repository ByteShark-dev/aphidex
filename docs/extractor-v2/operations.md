# Operación de Aphidex Extractor v2

## Punto de entrada

Desde la raíz del repositorio: `tool/aphidex <comando>`. El wrapper usa Python del sistema y reenvía operaciones a los motores existentes; no instala dependencias ni modifica DevKit global. La configuración privada está en `docs/extractor-v2/device.local.json` y nunca debe copiarse a Git o a reportes.

| Comando | Uso |
| --- | --- |
| `tool/aphidex doctor` | Preflight DevKit y disponibilidad local resumida. |
| `tool/aphidex status [g1|g2|all]` | Estado y cobertura resumidos. |
| `tool/aphidex update g1|g2|all [--dry-run] [--force]` | Actualización incremental; `all` es secuencial. |
| `tool/aphidex changes [g1|g2|all] [--limit N]` | Conteos y diferencias acotadas. |
| `tool/aphidex unresolved [g1|g2|all] [--limit N]` | Pendientes agrupados y limitados. |
| `tool/aphidex inspect OBJECT [--game g1|g2] [--fields FIELDS] [--live]` | Inspección del grafo cacheado; `--live` pide lectura de origen. |
| `tool/aphidex resume [g1|g2|all]` | Reanuda por juego sin mezclar corridas. |
| `tool/aphidex storage` | Cuota, consumo por componente y estado del SSD. |
| `tool/aphidex archive [status|create g1|g2|restore --file PATH]` | Consulta, archivo verificado sin expulsión o restauración. |
| `tool/aphidex validate` | Regresión Python completa con `ResourceWarning` como error. |

Las salidas ordinarias son JSON compacto. Para una investigación, elevar `--limit` o consultar una entidad; los motores conservan sus informes completos localmente. El wrapper no importa ni exporta catálogos de runtime.

## Flujo de trabajo para Codex

1. Identificar si se trabaja con G1, G2 o ambos.
2. Consultar `status` para ver instalación, rama/build y snapshot.
3. Ejecutar `update g1`, `update g2` o `update all`.
4. Si devuelve `no_change`, terminar sin releer paquetes.
5. Si hay diferencias, consultar `changes` con límite bajo.
6. Consultar `unresolved` e `inspect` selectivamente.
7. Investigar solo excepciones estructurales compartidas.
8. Añadir una regla reutilizable al Game Knowledge Registry cuando haya evidencia.
9. Ejecutar las regresiones afectadas.
10. Validar candidato con `validate`, `doctor`, `status` y `storage`; conservar staging editorial sin aplicarlo automáticamente.

Para localizaciones, gráficos, mapping, variantes o incidentes de almacenamiento, abrir el documento especializado enlazado desde [README.md](README.md). No introducir instrucciones de publicación en el flujo del extractor.

## Dispositivos

| Perfil | Estado | Uso previsto |
| --- | --- | --- |
| CachyOS/Linux | Verificado en esta sesión: preflight DevKit sin bloqueos, configuración local y herramientas de extracción disponibles; el estado exacto de juegos/mappings lo informa `doctor`. | Host principal: CUE4Parse, SQLite, Asset Index/Graph, Graphics Engine, SSD activo y Toshiba como archivo. |
| Termux | No configurado ni probado en esta sesión. | Consulta de reportes/snapshots transferidos o delegación futura; no instalar .NET, juegos ni SDK automáticamente. |
| ServerPlex | Sin acceso ni perfil local configurado; no probado. | Posible almacenamiento o ejecución delegada tras autorización y verificación de acceso a paquetes. |

No se crean servicios, conexiones remotas ni perfiles de servidor mediante esta integración. El DevKit local está identificado como v0.5.1 por sus instrucciones; el árbol instalado no contiene metadatos Git para contrastar ese número. Su CLI no ofrece un registro genérico de plugins/comandos; por eso el wrapper vive solo en `tool/` de Aphidex y llama a preflight sin cambiar archivos globales.

## QA de Fase 7

La suite completa contiene regresiones sintéticas de escenarios de cambios de build/contenido/estadísticas/variantes/localización/gráficos, mapping incompatible, grafo parcial, cuota, reanudación, archivo/restauración y protección editorial. Las ejecuciones reales de `update` validan instalaciones disponibles; los casos de falla física se ejercitan solo con fixtures, nunca provocando bloqueo del HDD. En el reporte final se separan datos reales, fixtures, cobertura parcial y capacidades no probadas.

## Matriz de capacidades al cierre de Fase 7

| Capacidad | Estado | Evidencia vigente y límite |
| --- | --- | --- |
| Game Reader Maine/Augusta | Validada con datos reales | CUE4Parse lee ambas instalaciones y mantiene snapshots independientes. En esta estación G1 usa Maine/UE4.27; G2 detecta `public_test_build`, Steam Build `26399478`, UE5.7 y mapping Release 0.6. G1 sigue sin build certificado. |
| Mapping Manager | Validada con datos reales en G2; parcial en G1 | Mapping Augusta pasa sondas y se reutiliza con el snapshot activo. La correspondencia de Maine queda limitada al perfil local conocido; no declarar un build de Steam. |
| Asset Index | Validada con datos reales | Maine 52,625 paquetes y Augusta 74,888 en las mediciones documentadas. El inventario y hashes se reutilizan; no se reconstruyó en esta fase. |
| Asset Graph | Implementada, cobertura parcial | Relaciones consultables y dependencias directas funcionan. El grafo observado cubre una muestra de paquetes, no todas las referencias/inversas; el status actual aún agrupa referencias pendientes. |
| Data Engine y normalizador v1 | Validada con datos reales en el slice conectado | Normalizador G2 v1 completo funciona a través de CUE4Parse. Loot, armas/escudos y Buggies tienen adaptadores ejecutables, con límites de dependencias documentados. Maine cubre criaturas/salud e identifica referencias de combate, pero la semántica de ataques, daño, resistencias y debilidades permanece parcial. Armaduras, amuletos, materiales, consumibles, recetas y eventos/spawns no están soportados como dominios completos. |
| Localization Resolver | Implementado, cobertura parcial | Bundles estáticos fueron indexados y resolvieron 2,073 identidades Maine y 148 Augusta en la medición Fase 4C. Permanecen IDs sin fila, release/contexto ambiguo y campos runtime. Fallback UE4SS está disponible como mecanismo, pero requests actualizadas y certificación de cultura/build siguen pendientes. Issue #10 permanece abierto. |
| Graphics Engine | Validada mediante muestras y lotes selectivos; cobertura parcial | Tarjetas, gold cards, iconos y algunos recursos de mapa se decodifican y validan. La reconciliación de archivo verificó 219/219 elementos. La composición completa de mapas, atlas/materiales dinámicos y asociaciones de ciertos iconos no está resuelta. |
| Incremental Update Engine | Validada con datos reales | `update g1` y `update g2` terminaron `no_change`; reutilizaron 5 hashes cada uno, leyeron 0 bytes de contenedor y reutilizaron los tres motores. La detección de contenido/rebalanceo/variantes/traducción/gráficos, mapping incompatible, grafo incompleto, reanudación y protección editorial también tiene fixtures. Solo la rama G2 public_test está instalada aquí; Stable no se probó en una instalación activa durante Fase 7. |
| Storage Budget y archivo/restauración | Validada con datos reales y fixtures | Consumo reportado 3.056 GB dentro del presupuesto inicial de 5 GB y máximo autorizado de 10 GB. Las consultas de archivo muestran 2 ejecuciones verificadas por juego; la evidencia previa confirma 219/219 al restaurar. Fallo de cuota/archivado y restauración segura tienen pruebas con fixtures, sin inducir fallos físicos del HDD. |
| Conservación editorial | Validada con fixtures y corridas sin cambio | Las corridas guardan staging privado, declaran `catalog_mutation: false` y no escriben en `assets/data`, `lib` ni recursos gráficos de producción. No se hizo importación editorial en esta fase. |
| Termux / ServerPlex | Pendiente / no probado | No hay perfil Termux ni acceso/configuración de ServerPlex verificados; no se instalaron herramientas ni configuraron conexiones. |
| Riesgo de paquetes .NET | Validado de nuevo antes del commit | La comprobación del SDK aislado de Aphidex no detectó paquetes vulnerables conocidos en el feed NuGet. No se restauraron ni actualizaron dependencias. |
| Licencias .NET | Revisadas para los 43 paquetes restaurados | Metadatos `.nuspec`, textos de licencia incluidos y avisos upstream cotejados. Casos con términos particulares: SixLabors.ImageSharp solo aparece como dependencia transitiva; Microsoft.NETCore.Platforms y NETStandard.Library incluyen los términos redistribuibles de Microsoft .NET Library; FixedMathSharp incluye condiciones de atribución y uso de marca; StbImageWriteSharp carece de SPDX/archivo de licencia empaquetado y su upstream declara Public Domain. Detalle y fuentes: [licenses.md](licenses.md). La licencia del wrapper Oodle no concede derechos sobre la biblioteca nativa Oodle ni sobre datos del juego. |

## QA y eficiencia observada en Fase 7

- CLI: `doctor`, `status`, `changes`, `unresolved`, `storage`, `archive status` y `update --dry-run` se ejecutaron en el host. `doctor` devolvió cero bloqueos; mostró tres advertencias de entorno Android/Flutter/Gradle que no bloquean el extractor .NET.
- Corrida real por CLI: `update all` terminó en 10.6 s para Maine y 32.1 s para Augusta; ambos `no_change`, reusaron los tres motores, hashes 5/5 y 0 bytes de contenedor leídos. Sin exportaciones ni invalidación de snapshot.
- QA Python completa: **110 pruebas** (95 motor + 15 CLI/otras), `ResourceWarning` elevado a error; todas pasaron.
- Una muestra de salida CLI midió: doctor 696 B; status-all 1,232 B; changes-all con límite 3, 2,587 B; unresolved G2 con límite 3, 1,377 B; storage 642 B; archive status 138 B; dry-run-all 1,869 B. No se miden tokens directamente.
- Auditoría de repositorio, dependencias, licencias y privacidad: Fase 7; no se hizo build Flutter ni se tocaron sus dependencias porque los cambios son exclusivos del extractor y documentación. Los paquetes `.NET` no se instalaron ni actualizaron. La revisión manual de licencias incluyó páginas NuGet de [CUE4Parse (Apache-2.0)](https://www.nuget.org/packages/CUE4Parse/1.2.2.202612), [AssetRipper.TextureDecoder (MIT)](https://www.nuget.org/packages/AssetRipper.TextureDecoder/2.6.2), [Blake3 (BSD-2-Clause)](https://www.nuget.org/packages/Blake3/3.0.2), [GenericReader (MIT)](https://www.nuget.org/packages/GenericReader/2.3.0), [Oodle.NET (MIT)](https://www.nuget.org/packages/Oodle.NET/2.2.0), [LZMA-SDK (MIT)](https://www.nuget.org/packages/LZMA-SDK/22.1.1), [NAudio.Core (MIT)](https://www.nuget.org/packages/NAudio.Core/2.2.1) y [Zlib-ng.NET (MIT)](https://www.nuget.org/packages/Zlib-ng.NET/1.2.0). Algunas dependencias aún requieren verificar el texto de su licencia incluida antes de distribuir.
