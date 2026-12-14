# FModel y CUE4Parse

## Instalación, mappings y perfiles observables

- El binario FModel local es PE Windows x64; las cadenas de metadatos confirman FModel `4.4.4.0` y commit de aplicación `39a465a2ebef70f45b5357d9616571f0289576f3`. Incluye .NET 10 app host y referencias a `CUE4Parse`, `CUE4Parse_Conversion` y `CUE4Parse-Natives`.
- Los árboles exportados usan los nombres de proyecto `Maine` (Grounded 1) y `Augusta` (Grounded 2). Esto verifica el nombre exportado; el perfil seleccionado y sus ajustes de UI son `probable`, no verificados.
- La configuración de FModel no se ejecutó ni se recuperó en esta estación. El perfil UI activo, Unreal seleccionado en FModel, SHA de CUE4Parse embebido, mapping activo, idioma y opciones personalizadas permanecen desconocidos.

### Archivos encontrados y compatibilidad comprobada

Las cuatro mappings lógicas son binarias `.usmap` (firma/magic USMAP `0x30C4`), no JSON ni configuraciones de FModel; la 3178075 tiene copia en `Ordenar` y en la instalación. Las rutas, hashes y bytes permanecen únicamente en el config local ignorado.

| Candidato | Juego/build indicado | Procedencia y fecha | Prueba CUE4Parse | Estado |
|---|---|---|---|---|
| `Mappings.usmap` | Maine / Grounded 1; build no codificado | Está en `Ordenar`; ZIP hermano fechado 2025-07-31, mtime del archivo 2026-08-09. La fecha real de generación y autor no son verificables. | `GAME_UE4_27`, instalación Maine actual: 2 contenedores, 64,145 paquetes. Wolf Spider normal 23 exports, infectada 32, Koi Armor 6; todos los campos serializados comparados exactamente contra FModel (0 rutas distintas). | **Verificado para las muestras y build local**; probable que sirva como mapping Maine esperado. No se certifica que FModel lo tuviera activo. |
| `Augusta-5.7.4-3178075+++Augusta+release-0.6.0.0-5e627997.usmap` | Augusta / Release 0.6.0.0 / Unreal changelist 3178075 / Unreal 5.7.4 | En `Ordenar`; mtime 2026-10-09. La etiqueta aporta versión, pero no se encontró registro del evento de generación. | `GAME_UE5_7`, snapshot Steam activo: Bestiary, StatusEffects, equipamiento, marker, Termite King, OGRR King y Antlion; varias estructuras comparadas con exports FModel existentes. | **Verificado para las estructuras probadas del snapshot `public_test_build`**; no certifica Stable ni todo el contenido. |
| Augusta `5.6.1-2991639`, release 0.4.2.2 | Augusta / build 2991639 | Empaquetado con UE4SS bajo la instalación G2; mtime 2026-08-09. | Archivo USMAP parseable. No se usó para certificar la lectura de la instalación actual. | **Parcial**; origen exacto/invocación no registrado. |
| Augusta `5.6.1-3052596`, release 0.5.0.1 | Augusta / build 3052596 | Empaquetado con UE4SS; mtime 2026-08-11. `UE4SS-settings.ini` fija major/minor 5.6 y el log confirma UE 5.6. La guía/changelog local documenta el dumper USMAP de UE4SS. | `GAME_UE5_6`, instalación G2 actual: 2 contenedores, 110,343 paquetes, cero AES requeridas. ORC Ant Soldier 13 exports, Acorn Armor 7, `DT_StatusEffects` 1 export. | **Verificado para montar y leer esas muestras**; probable UE4SS DumpUSMAP, pero el log no acredita el evento concreto de generación. |

El ZIP/mtime solo son fechas observadas, no prueba de la fecha real de creación. UE4SS incluye dumper de mappings: la [documentación oficial](https://docs.ue4ss.com/dev/feature-overview/dumpers.html) y [API `DumpUSMAP`](https://docs.ue4ss.com/dev/lua-api/global-functions/dumpusmap.html) confirman que puede producir `Mappings.usmap` desde el juego. La [changelog de UE4SS](https://github.com/UE4SS-RE/RE-UE4SS/blob/main/assets/Changelog.md) atribuye el port a UnrealMappingsDumper de OutTheShade. Esto hace probable el origen de los candidatos Augusta empaquetados junto al mod, pero no demuestra cuándo ni quién generó cada archivo. El log no registra una acción de dump ni hay automatización de regeneración configurada. No se regeneró ninguno.

### Build actual frente a exports existentes

En esta estación coexisten la instalación G2 no-Steam con paquetes UE5.6/Release 0.5 y el snapshot de la instalación Steam `public_test_build`, UE5.7/Release 0.6. Son fuentes separadas y no se debe comparar una contra la otra como si fueran el mismo build. El perfil dinámico de Phase 2 selecciona el snapshot Steam y el mapping 3178075. El fallback estático de `device.local.json` permanece apuntando a 3052596/UE5.6 y ya no se usa para la lectura del snapshot.

La comparación siguiente es histórica y corresponde a la instalación G2 no-Steam Release 0.5. Acorn Armor coincide exactamente (7 exports); ORC ant variante tiene diferencias de serialización/campos visuales y `DT_StatusEffects` difiere en 8 rutas de fila/valor. Por la disparidad de build, esos resultados son **inconclusos** respecto a los exports 0.6. La instalación Steam de 0.6 y sus pruebas aparecen en “Fase 2” y la actualización “Fase 3D” de `data-engine.md`.

### Fase 2: instalación Steam activa

La búsqueda dirigida de los Steam roots locales detectó el AppID Grounded 2 [2661300](https://store.steampowered.com/app/2661300/Grounded_2/). El manifiesto instalado registra branch `public_test_build` y build Steam `26399478`; el layout de paquetes es `Augusta/Content/Paks`. Esta instalación no coincide con la copia local 0.5 descrita arriba. Branch, Steam Build ID, release interno, mapping y huellas de contenido se almacenan por separado. No se exige instalar otra rama para comparar builds históricos.

El snapshot Steam tiene Steam Build ID `26399478`, branch `public_test_build`, engine `GAME_UE5_7`; su mapping elegido corresponde a Unreal 5.7.4/changelist 3178075/Release 0.6.0.0. CUE4Parse leyó tablas, equipamiento, criaturas y entidades recientes con el perfil dinámico. La extracción OGRR produjo 43/43, 33/33 y 19/19 objetos comunes frente a exports locales; dos paquetes son iguales y un default object difiere solo en `Flags`. Es evidencia compatible con exports 0.6, pero la configuración UI de FModel no se recuperó y no se certificó qué build exacto produjo todos sus exports. No demuestra cobertura de cada paquete ni de Stable.

La detección considera `UserConfig.BetaKey` del manifiesto local y `buildid`; vacío/`public` se clasifica como Stable y `public_test_build` se conserva como metadata. Valve documenta la rama predeterminada `public` y la enumeración de betas en [ISteamApps](https://partner.steamgames.com/doc/API/iSteamApps). La rama activa solo se acepta si hay una única instalación; varios manifiestos requieren una selección privada explícita. Una branch no reconocida se rechaza en vez de convertirse a Stable.

Se guardó un snapshot de `public_test_build` en SQLite local. Snapshot inicial: 5 contenedores, 18,760,804,285 bytes, 441.88 s. Repetición con las cuatro sondas finales: 60.35 s, 5 hashes reutilizados y package index reutilizado. `compare` consulta rutas y SHA-256 de contenedores; `diff` añade semántica de objetos, propiedades, filas y relaciones para paquetes escaneados en los dos snapshots. Los paquetes restantes se marcan desconocidos y la igualdad de rutas no equivale a igualdad de contenido. CUE4Parse no expone aquí hashes de bytes para cada package IoStore; binario y semántica se informan separadamente.

El Asset Graph técnico consulta bajo demanda: Maine Spider Bestiary produjo 7 paquetes/34 nodos; Augusta Termite King Bestiary, 8 paquetes/40 nodos límite; y `DT_StatusEffects` expuso 64 filas. El subgrafo de criatura alcanzó animación, mallas, materiales y texturas; todavía no se comprobaron desde esta muestra edges a stats, ataques, loot o StringTables. Ver [asset-graph.md](asset-graph.md) para el detalle y límites.

## Archivos y conversión

- Grounded 1: paquetes de instalación incluyen `.pak`, `.ucas` y `.utoc`; el export existente Maine es JSON-only.
- Grounded 2: instalación IoStore con `.pak`, `.utoc` y `.ucas`; el export Augusta contiene JSON y PNG además de 11 archivos `.locres` y un `.locmeta`.
- Los JSON de FModel representan exports serializados y sus propiedades/referencias. Las imágenes ya exportadas son PNG. El export no demuestra que cada DataTable, paquete o clase esté completo.
- Para propiedades unversioned se necesita un `.usmap` compatible con el build. Contenedores cifrados requieren su AES key. Ambas son dependencias de montaje/decodificación; las claves y mapping binario se mantienen privados.

## Viabilidad CUE4Parse

**Verificado en la POC: lectura directa sustituye las exportaciones manuales de FModel para muestras Maine y Augusta** usando CLI mínimo propio, CUE4Parse core y perfiles privados. FModel sigue siendo respaldo de investigación. CUE4Parse lee `DefaultFileProvider`, objetos, tablas, imports y referencias observables. G1 obtuvo igualdad semántica en 3 paquetes (Spider normal, Infected y Koi Armor); G2 obtuvo igualdad en Acorn Armor y disparidad de build en otras muestras. El contrato JSON de v1 se puede alimentar desde exportaciones CUE4Parse serializadas sin cambiar reglas, pero el adaptador formal todavía no está implementado.

Se exportaron los JSON de propiedades de una Creature Card normal, Gold Card y un icono de equipamiento. Cada uno es un `Texture2D` y cada export serializado coincidió con FModel (1/1, cero rutas distintas). **La conversión a imagen sigue bloqueada/no probada**: dimensiones, alpha, formato final y correspondencia de píxeles no se comprobaron. CUE4Parse-Conversion `1.2.2.202612` trae ImageSharp 3.1.12 con advisories de seguridad activos en la fuente consultada; por eso el proyecto POC solo fija CUE4Parse core y no escribe imágenes.

El proyecto upstream es Apache-2.0, separado del FModel GPL-3.0. La release upstream observada el 2026-12-02 es `1.2.2.202612`; esta no identifica la versión embebida por FModel. Referencias: [CUE4Parse](https://github.com/FabianFG/CUE4Parse), [releases](https://github.com/FabianFG/CUE4Parse/releases), [FModel submodule](https://github.com/4sval/FModel/blob/dev/.gitmodules).

## CLI/MCP existentes

No se descargó ni ejecutó ningún proyecto externo.

- [sinnafuls/cue4parse-mcp](https://github.com/sinnafuls/cue4parse-mcp) ofrece CLI/MCP, búsqueda, propiedades, DataTables, JSON, texturas y dependencias, pero apunta a Windows x64 y requiere revisar su dependencia ImageSharp 3.1.12 señalada en su propio README con advisories. También puede descargar mappings/keys configurados, lo que no conviene automatizar para este flujo.
- [f14XuanLv/CUE4Parse-MCP](https://github.com/f14XuanLv/CUE4Parse-MCP) se describe como read-only con paginación y consultas acotadas, pero requiere .NET 10. Licencia, mantenimiento y compatibilidad exacta con Maine/Augusta siguen sin comprobarse.

Para producción conviene un CLI Aphidex pequeño, determinista y versionado sobre CUE4Parse NuGet. Mantener `CUE4Parse` y `CUE4Parse-Conversion` fijados a la misma versión, revisar dependencias transitivas/licencias y comenzar con muestras existentes pequeñas; la conversión trae ImageSharp y SkiaSharp, por lo que la ruta de texturas requiere revisión específica. Un MCP podría ser una interfaz opcional de investigación; no debe ser dependencia permanente ni transmitir dumps a un modelo.

## Fase 1C: lector directo y límites de la POC

La POC versionada está en `tool/game-reader-poc/`. Comandos: `doctor`, `list`, `inspect`, `export`, `references` y `texture`. `export` limita salida al scratch configurado localmente y usa `CreateNew`; `references` separa imports del paquete de rutas halladas en propiedades, sin adjudicar aún semántica hard/soft. `texture` identifica la clase y no decodifica píxeles. Pruebas de paquete se hicieron en lectura; no hay extracción masiva ni DB/Asset Graph.

SDK .NET 10 aislado y CUE4Parse `1.2.2.202612` (`net10.0`) compilan la POC; `dotnet list package --vulnerable --include-transitive` informó cero paquetes vulnerables en ese proyecto. No se añadió Conversion por su dependencia ImageSharp con advisories. El build final no reportó advertencias.

Medición puntual no extrapolada: un `doctor` G1 tardó 5.04 s y montó 2 contenedores con 64,145 paquetes indexados. Cuatro JSON de muestras ya presentes en el scratch sumaban 13,508 bytes; tres corresponden a las texturas comparadas. El tiempo depende del montaje y caché de este host; no representa una extracción por lote ni ahorro medido frente a FModel.

La CLI propia es preferible a adaptar MCP/CLI externos: menos dependencias, límites de salida y sin servidor permanente. El formato v1/serialización equivale en las muestras, pero falta implementar y validar el adaptador oficial.

### Bloqueos concretos que siguen

- Para comprobar cambios internos reales: guardar dos snapshots de builds consecutivos y escanear los mismos packages; los cambios semánticos actuales se validaron con fixtures sintéticos.
- Para afirmar qué mapping/perfil estaba activo en FModel: recuperar el archivo de configuración/perfil de la estación Windows funcional; no se halló en este host y no se inventó.
- Para entregar PNG: resolver una dependencia de conversión sin advisories y validarla contra formatos/dimensiones/píxeles; por ahora solo está demostrada la lectura y paridad de JSON de textura.
- La automatización de mapping UE4SS no está configurada. El dumper se puede invocar desde Lua, pero automatizarlo necesita decidir/controlar una operación runtime en el juego y validar el build producido.
