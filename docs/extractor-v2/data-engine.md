# Data Engine — Fase 3

## Estado y alcance

El Data Engine conecta el proveedor CUE4Parse con el normalizador G2 v5.1.1 y con un capturador Maine que conserva evidencia propia de sus tablas sin asignar semántica G2. Produce resultados y provenance en staging SQLite; no escribe catálogos Aphidex. El proveedor FModel permanece disponible para exports históricos y no se etiqueta como estado actual del juego.

Grounded 1 no tiene normalizador v1. `--all` preserva filas Bestiary con referencias directas y valores fuente Maine como evidencia técnica parcial; salud, ataques, efectos, resistencias e inmunidades permanecen sin mapear. No se aplican valores Augusta.

## Comandos

Desde la raíz del repositorio:

```text
python tool/game-reader-poc/data_engine.py coverage grounded2
python tool/game-reader-poc/data_engine.py extract grounded2 TermiteKing
python tool/game-reader-poc/data_engine.py extract grounded2 --type creature --limit 2
python tool/game-reader-poc/data_engine.py extract grounded1 --type creature --all
python tool/game-reader-poc/data_engine.py extract grounded2 --type creature --all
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

El normalizador también busca tablas por patrones en `Blueprints`, `Releases`, `_Dev` y `_Augusta`, indexa LiteData, aplica fallback por nombre y consulta Hatchery. En la ruta directa esas búsquedas quedan limitadas al materializado selectivo del snapshot: una ausencia puede dejar un campo parcial, no autoriza recorrer/exportar el juego entero. Los límites de dependencia de la corrida masiva están descritos abajo.

Al corte de Fase 3C, en G2 el slice de criaturas/combate recuperaba identidad, selección de CharacterData, estadísticas, ataques, efectos, debilidades y resistencias cuando estaban referenciados. Inmunidades quedaban con cobertura baja; loot, spawns, buggies, equipo, eventos y recompensas no estaban conectados. Fase 3D conecta parcialmente Buggies; los demás dominios siguen fuera del adaptador.

## Fase 3C — corrida masiva (baseline histórica)

El descubrimiento lee Bestiary/CharacterData (y AllItems en Augusta), selecciona filas Bestiary con referencia directa a `Creature.AssetPathName` y pasa toda la lista al normalizador en una sola ejecución por juego. Las dependencias se consultan por lotes de hasta 250, hasta 1,800 paquetes y 7 rondas. El lector materializa en caché por snapshot/fingerprint y las baselines guardan filas completas, parciales y fallidas con estados diferenciados. Un fallo no equivale a una entidad removida. Cambios del lector, core, registry o normalizador cambian la huella de normalización.

En ese corte Maine tenía 69 entidades parciales; solo 29 filas CharacterData coincidían por clave. Fase 3D añadió las relaciones directas y extracción de componentes documentadas abajo; este párrafo conserva la baseline histórica, no la cobertura vigente.

Resultado Augusta `public_test_build` Build ID `26399478`: 146 descubiertas, 145 parciales y una fallida (`Antlion`, `entity_or_primary_character_not_found`); completas 0. Entre las 145 resueltas, identidad, CharacterData, Blueprint, stats, abilities y tier se recuperaron; resistencias 111, debilidades 105, efectos 118 e inmunidades 12. Permanecen desconocidas por campo: resistencias 34, debilidades 40, efectos 27 e inmunidades 133. La ronda final alcanzó 0 dependencias pendientes; 8 errores agrupados como `KeyNotFoundException` en refs de paquetes. El batch pidió 997 paquetes, reusó 995 (60,219,327 bytes), materializó 0 bytes nuevos y tardó 60.1 s. El volumen JSON completo persistido fue 13,812,339 bytes; la salida compacta del CLI fue 72,438 bytes. Repetir `--all` produjo cache hit en ambos juegos.

Los 69 registros Maine y 145 resultados G2 son `present_in_files`; su disponibilidad runtime queda separada y desconocida por defecto. Las categorías posibles son `available`, `conditional`, `playgrounds_only`, `present_in_files` y `unknown`. Las notas oficiales de [Rot and Ruin](https://grounded2.obsidian.net/news/grounded-2/update-rot-and-ruin) describen al Termite King en Woodpile; las [notas del PTB 0.6](https://grounded2.obsidian.net/news/grounded-2/rotandruin-ptb) enumeran explícitamente `OGRR King` en la familia de termitas. Esto respalda `conditional` para contenido previsto en Woodpile/PTB 0.6, pero no prueba el spawn del build local ni disponibilidad general en supervivencia.

El diagnóstico del párrafo de Fase 3C atribuyó el error de lectura a una discrepancia del mapping. Fase 3D determinó que el lector pasaba el fallback estático y no el perfil dinámico. Ahora las tres Blueprints OGRR se leen con el perfil correcto; no se infiere una fila primaria ni se transfieren stats del Termite King base.

Cobertura de otros dominios al corte de 3C: loot, armas, armaduras, amuletos, buggies, spawns y eventos permanecían registrados pero sin adaptadores directos. Fase 3D añade Buggies en modo parcial; el resto sigue no probado/bloqueado por las dependencias indicadas más abajo.

La información editorial se marca `not_loaded_not_modified`. El caso de regresión del catálogo para la araña campana buceadora I.R.G.O. no se incorpora a la baseline técnica ni se edita. La comprobación final confirma que ningún archivo bajo `assets/data` o `lib` está modificado.

## Evidencia y rendimiento

- En el snapshot Augusta activo, la muestra Termite King normalizó usando 17 paquetes y 37,078,503 bytes de JSON selectivo. La ejecución agrupada más reciente tomó ~45.7 s y emitió 1,120 bytes compactos al CLI; una repetición idéntica fue hit de baseline y no volvió a materializar paquetes. Una corrida previa midió ~47.7 s y una repetición de paquetes ~5.1 s. Son medidas locales, no porcentajes extrapolados.
- Dos filas `data_engine_baselines` existen para la misma muestra: cada actualización de reglas/source fingerprint conserva baseline histórico en vez de sobrescribir otro snapshot semántico.
- El estado parcial se conserva: existe salida normalizada, pero al menos un grupo no está resuelto. No se certifica equivalencia completa contra FModel porque sus exports actuales contienen contenido de otro build (el Bestiary histórico tiene distinto número de filas que el paquete instalado).
- La comparación cruda previa de Termite King paquete a paquete contra el JSON FModel correspondiente fue exacta; esa verificación de serialización no prueba paridad del normalizador completo ni build de todos los paquetes.
- La respuesta JSON del comando de extracción contiene solo resumen, digests y estados; detalles no se envían a Codex salvo solicitud explícita.

## Verificación y bloqueos

Pruebas focalizadas: `test_data_engine.py` (13), `test_shared_extraction_core.py` (5) y `test_phase2.py` (17); 35 pasan con `ResourceWarning` tratado como error. Se ejecutó `py_compile`. En el lote G2, `Antlion` falla resolución primaria; la consulta histórica `TermiteKingOGRE` también falló, pero la evidencia oficial y los paquetes O.G.R.R. impiden inferir inexistencia. Las dos corridas finales `--all` fueron reproducibles por cache hit.

Fase 3B añade `shared_extraction_core.py` y la comparación de estructuras Maine/Augusta descrita en [structural-compatibility.md](structural-compatibility.md). El extractor masivo reutiliza únicamente el descubrimiento y staging comunes; G2 conserva sus normalizadores y Maine sus valores fuente sin reglas G2.

Pendiente al cierre de 3C: mapeo Maine, mapping UE5.7/Release 0.6, disponibilidad runtime, resolver referencias no cargables y adaptadores de dominios. Fase 3D resuelve parcialmente Maine, mapping, referencias fuera de índice y Buggies, sin modificar el catálogo.

## Fase 3D — mapping activo, reglas Maine y lotes

La anotación anterior de que el mapping activo era UE5.6/Release 0.5 describía el fallback estático en `device.local.json`, no el perfil que Phase 2 selecciona para el snapshot. `load_context()` devolvía el perfil dinámico, pero el proveedor CUE4Parse y la búsqueda inicial de criaturas recibían la configuración estática; el CLI C# cargaba entonces el mapping equivocado. El proveedor ahora recibe el perfil activo y le pasa un `--config` temporal con permisos privados. La caché de paquetes de G2 usa un espacio separado que incorpora el schema del perfil y la huella del mapping; no se invalidó ni borró la caché histórica ni la de Maine.

### Mapping Augusta

| Dato | Evidencia observada | Estado |
| --- | --- | --- |
| Steam | rama `public_test_build`, Steam Build ID `26399478` | Verificado |
| Perfil Unreal del snapshot | `GAME_UE5_7` | Verificado |
| Mapping elegido | UE5.7.4, changelist `3178075`, Release `0.6.0.0` | Verificado |
| Correspondencia del archivo | La huella del mapping activo coincide con el snapshot | Verificado |
| Sondas | Termite King, Bestiary, StatusEffects, equipamiento, marcador de release; OGRR King (actor, Mob y Bestiary); Antlion Roamer y Pit | Leídas con CUE4Parse |
| Paridad exportada | En los tres paquetes OGRR hay 43/43, 33/33 y 19/19 objetos comunes; Mob y Bestiary son iguales, el actor base difiere solo en `Flags` del objeto default. | Parcial; los exports FModel existentes tienen esas rutas, pero el perfil UI y la asociación a un Build ID de FModel no se certificaron |

Build ID de Steam, changelist/build Unreal y release del mapping son valores distintos. La huella de paquetes de la estación se comprobó contra el mapping 3178075. No se regeneró mapping ni se alteró el juego. El inventario de las cuatro mappings lógicas permanece en [fmodel-cue4parse.md](fmodel-cue4parse.md); las dos copias físicas del 3178075 son duplicados del mismo archivo lógico.

### Augusta: corrida final

Con el perfil correcto, `extract grounded2 --type creature --all` descubrió 152 entradas en Bestiary; 151 fueron normalizadas y una continúa sin candidato primario. Frente a la baseline Fase 3C de 146, se encontraron seis claves adicionales (`Centipede`, `SpiderDivingBellOGRE`, `TermiteKingOGRE`, `TermiteNymph`, `TermiteSoldierORC`, `TermiteWorkerORC`) y ninguna desapareció. Esta diferencia refleja descubrimiento de filas; no afirma disponibilidad en supervivencia. Se recuperaron `id`, `bestiaryRow`, `blueprint`, `characterRow`, tags, stats, abilities y tier para 151. Resistencias 114, debilidades 107, efectos de estado 121 e inmunidades 12; faltan 37, 44, 30 y 139 respectivamente. Se informan como desconocidas, sin fabricar ceros o listas vacías. La cobertura de gameplay de la rama activa queda parcial.

La corrida con lectura limpia bajo el mapping correcto tardó 169.8 s, materializó 1,035 paquetes y 30,761,675 bytes, y reutilizó 22 paquetes (34,857,419 bytes). La repetición final tomó 68.0 s, pidió 1,045 paquetes, reutilizó 1,045 y materializó 0 bytes. Persisten 15 referencias a rutas que no aparecen en el índice de contenedores; ya no se mandan al lector ni aparecen falsamente como `KeyNotFoundException`. El total de salida JSON resumida fue 1,189 bytes; una consulta `entity` a Termite King produjo 20,534 bytes con solo sus 22 paquetes fuente. La exportación detallada completa queda en scratch local y las baselines anteriores siguen consultables.

`Antlion` conserva su fallo de candidato primario. El Bestiary apunta a `BP_Antlion_Pit`; la fila `CharacterData.Antlion` refiere a `BP_Antlion_Roamer` y su `BestiaryItem` apunta explícitamente a `Table_Items_PlaygroundBestiary`, que la regla G2 existente no trata como ficha de Bestiary principal. No se fuerza la equivalencia. Las dos Blueprints Antlion sí se leen con el mapping nuevo.

`TermiteKingOGRE` tampoco es fila Bestiary primaria propia. Los assets OGRR se leen con el mapping correcto, pero no se reasignan estadísticas al Termite King base. La documentación pública del PTB registra OGRR King; el estado de aparición en supervivencia del build local sigue sin determinar.

### Maine: adaptador semántico

Maine asocia Bestiary con CharacterData primero mediante la referencia `CharacterData` del objeto default del Blueprint y, cuando procede, la coincidencia del actor. No usa una coincidencia de texto simple para forzar variantes. Esto aumentó las asociaciones comprobables de 29 a 69 de 69. Muestras verificadas: `SpiderWolf` (araña lobo normal), `SpiderWolfInfected`, `BlackOx`, `Ladybug` y `Aphid`; cada una conserva su propia ruta de Blueprint y fila Maine. La procedencia de salud, tags e inmunidades se registra como referencia directa de Maine, sin atribuirla al normalizador G2.

El adaptador lee directamente `HealthComponent.MaxHealth` e `ImmunityTags` cuando están serializados. En 69 entidades recuperó salud para 67 y tags de inmunidad para 47. Permanecen desconocidos ataques, debilidades, resistencias, efectos, loot concreto y stats ausentes. Los tags de `CharacterData` se guardan como tags, no se reinterpretan como daño o resistencia. Estado final: 69 parciales, 0 fallidas; 70 paquetes consultados, todos cacheados, 5,543,233 bytes, 0 bytes nuevos, 0.9 s.

### Otros dominios y salida

Se conectó el extractor existente `G2Extractor.extract_buggies` al comando local `extract-domain grounded2 buggies`. El snapshot contiene 6 definiciones: se resolvieron los 6 actores base y 4 variantes de carrera. Recetas de hatchery e incubación no se resolvieron; 6 entidades quedan parciales. La corrida requirió 147 paquetes (46,009,543 bytes reutilizados, 0 nuevos), tomó 9.4 s y no produjo errores de dependencia. Loot, equipo (armas, armaduras, amuletos), materiales/consumibles, eventos/recompensas y spawns/ubicaciones no quedaron conectados a un importador directo de este Data Engine; disponibilidad runtime, composición, mapas o semántica editorial aún son dependencias sin resolver. Registry o assets por sí solos no cuentan como soporte.

### Fase 3E — relaciones de variantes y Antlion

El adaptador Maine conserva `characterRow` como enlace primario por compatibilidad e incorpora `characterRelations[]` para representar relaciones uno a muchos entre Bestiary, CharacterData y actores. Cada fila mantiene su propio actor y evidencia; no se fusionan estadísticas. La cobertura automatizada debe tratar el identificador de variante como entidad técnica independiente.

**Observación del propietario (no inferida del juego):** Grounded 1 tiene dos variantes Antlion que comparten una entrada Bestiary; Grounded 2 Antlion aún no está disponible dentro del juego, aunque sus archivos existen. **Comprobación técnica local:** Maine `Table_Bestiary.Antlion` referencia `BP_Antlion_Pit`; CUE4Parse leyó ambos Blueprints por separado: Pit `MaxHealth=1200`, padre `SurvivalCreature`; Roamer `MaxHealth=750`, padre `BurrowSurvivalCharacter`. Ambos CDO refieren a `CharacterData.Antlion` y comparten identidad de texto. `CharacterData` contiene `Antlion` y `Antlion_Wave`, ambos referidos al actor Roamer. La extracción semántica ahora devuelve ambas relaciones con health 750 independiente y conserva Pit como la entrada Bestiary/Blueprint con health 1200; no crea una segunda tarjeta. Augusta conserva Bestiary -> Pit y CharacterData -> Roamer con enlace Playground. Las referencias y valores serializados no prueban disponibilidad.

La auditoría del v1 confirma reglas no limitadas a Bestiary: `_resolve_characters_from_bestiary`, marcadores/compatibilidad, selección primaria y composición de `encounterVariants`, `contextVariants`, `summonedVariants` y `technicalVariants` residen en `modules/phase1/modules/core/extract_g2_v5_1_1.py`. La ejecución real v5.1.1 sobre exports históricos locales (sin reexportar FModel, sin buggies ni combate indirecto) procesó 158 filas Bestiary, enlazó 152 criaturas y produjo 20 encounter/named, 56 context/wave/raid, 1 summoned y 17 technical variants. Detectó 11 bosses con señales/fases y 13,635 spawn references; resolvió 641/641 ataques base y 389/389 ataques de variantes. Tardó 88.3 s; el JSON local ocupa 18,083,803 bytes.

Esta corrida es baseline de v1, no prueba paridad v2. El v2 todavía solo garantiza paquetes de tablas y referencias directas que descubre en ellas; no materializa sistemáticamente los seeds y dependencias de raids/encounters, bosses/minibosses, componentes y modificadores, ni ejecuta la composición completa para variantes. Por tanto, la matriz de regresión v1/v2 y la paridad siguen **pendientes**. Tampoco se aplica el normalizador G2 a Maine sin evidencia de compatibilidad semántica.

La salida de extracción acepta `--output summary|changes|entity|full`. `summary` es el default compacto y mantiene errores explícitos; `changes` compara hashes con la baseline semántica anterior; `entity` limita el detalle de respuesta a una entidad; `full` requiere `--out` y escribe el documento completo dentro del scratch local con permisos privados, sin enviarlo por stdout. `--out` no sobrescribe archivos existentes.

### Ejecución completa del normalizador v1 mediante Data Engine

El comando `python3 tool/game-reader-poc/data_engine.py extract-v1-full [--provider cue4parse|fmodel] [--out RUTA_PRIVADA]` llama directamente `G2Extractor.extract_bestiary` v5.1.1. Los paquetes de DataTables se seleccionan del Asset Index; después de cada pasada, referencias `/Game/` del resultado se intersectan con el inventario del snapshot, se materializan en lotes CUE4Parse de hasta 250 y se repite hasta estabilizar o alcanzar siete rondas/1,800 dependencias. La interfaz original del v1 permanece sin modificar. Full se escribe en scratch privado y stdout devuelve solo resumen.

| Comprobación | FModel histórico | CUE4Parse instalado | Estado |
|---|---:|---:|---|
| Filas Bestiary / criaturas | 158 / 152 | 158 / 152 | Conservado; el FModel usado es histórico y su build no está certificado contra el snapshot activo |
| Encounter/named | 20 | 20 | Conteo conservado |
| Context/wave/raid | 56 | 56 | Conteo conservado |
| Summoned / technical | 1 / 17 | 1 / 17 | Conteos conservados |
| Bosses con fases estructuradas | 11 | 11 | Conteo conservado |
| Ataques base resueltos | 641/641 | 641/641 | Conteo conservado |
| Ataques de variantes resueltos | 389/389 | 389/389 | Conteo conservado |
| Referencias spawn | 13,635 | 12,823 | 812 menos en snapshot CUE; no se atribuye a regresión entre builds |
| Dependencias técnicas pendientes | 0 reportadas por FModel | 31 referencias ausentes del índice activo; 0 errores de exportación | Parcial |

La nueva interfaz FModel coincide exactamente con la baseline histórica por resumen e igualdad profunda de los 152 registros normalizados (0 cambiados; mismos IDs). CUE4Parse usó snapshot `public_test_build`, Steam Build ID `26399478`: primera corrida 394.3 s, pidió 754 paquetes, exportó 683 (50,529,198 bytes), reusó 71 y dejó 31 referencias fuera del Asset Index sin errores de exportación. Con caché caliente, corrida de control 71.0 s, 363 paquetes reutilizados (77,534,758 bytes), 0 exportados. Las variantes, fases y ataques anteriores quedaron presentes; `spawn_references` difiere entre fuentes/builds y no es comparable como regresión sin referencia FModel del mismo build.

Los resultados completos permanecen en scratch privado (`phase3e/v1-fmodel-adapter.json` y `phase3e/v1-full-<snapshot>.json`); no se versionan. Las referencias pendientes incluyen assets de TazT/SubjectV, algunas rutas de audio/FX y referencias faltantes o truncadas como `/Game/Blueprints` y `/Game/R`. Por tanto, el normalizador completo sí se ejecutó mediante CUE4Parse, pero el grafo de dependencias del snapshot queda **parcial**, y referencias spawn no se declaran plenamente equivalentes.

### Fase 3F — dominios ejecutados y límites explícitos

El cierre de dependencias del normalizador ahora expone referencias fuera del índice, dependencias diferidas, y si se agotó el presupuesto de rondas o paquetes. La regresión de `MAX_DEPENDENCY_ROUNDS=7` evita declarar completa una ejecución cuando quedan referencias conocidas sin materializar. De las 31 referencias pendientes reportadas en la pasada anterior, el análisis por ruta clasifica 18 como comportamiento/combate, 5 como arte/materiales de presentación, 6 como audio y 2 como referencias sin forma resoluble. Las de combate quedan pendientes; las visuales/audio no bloquean loot u otros dominios estáticos.

Grounded 1 se extrajo masivamente de 69 entidades con CUE4Parse: 67 con salud, 47 con etiquetas de inmunidad explícitas, 199 referencias de habilidad resueltas, 28 referencias de ataque directo (19 resueltas) y 376 referencias de efectos de estado resueltas. La corrida duró 16.6 s, reutilizó 71 paquetes/5,626,101 bytes y materializó 18/4,217,567 bytes. El snapshot Maine no tiene filas en `snapshot_assets`; los paquetes disponibles vinieron de referencias serializadas y paquetes que el lector pudo recuperar. Debilidades, resistencias y conversión de efectos a daño de gameplay siguen desconocidas; no se aplicaron estadísticas de Augusta.

En Augusta, el importador existente de loot procesó el resultado completo de criaturas del v1 servido desde la caché CUE4Parse: 152 criaturas, 246 perfiles entre base y variantes, 241 perfiles resueltos, 3 sin propiedad de loot y 2 con Blueprint faltante. Registró 258 grupos de tiradas duplicadas y comparó 150 perfiles; sus diferencias permanecen como valores fuente, sin asumir que una variante aumente o reduzca loot. Tardó 6.1 s. La relevancia por alcance usa el baseline de mapa histórico y no certifica el build activo.

El normalizador de armas v1 corrió sobre `Table_AllItems` y dependencias activas en caché CUE4Parse: 58 armas, 9 escudos, 67 filas de roster, 403 referencias de ataque, 53 armas mejorables, 158 rutas de mejora y 52 armas con upgrade de tier. En 38 s materializó 257 paquetes (15,392,070 bytes) y reusó 47. No equivale a cobertura de armadura, amuletos, materiales, consumibles ni recetas.

El adaptador de Buggies se ejecutó nuevamente: 6 definiciones y actores base, 4 variantes de carrera, 10 etapas gated; sin errores de dependencia, pero hatchery e incubación siguen sin resolverse. MIX.R/defensas, Ice Sickles/eventos, oleadas, recompensas, spawns/mapas y coordenadas no tuvieron una extracción nueva en esta fase y permanecen no soportados por el Data Engine. Para G1, ataques y efectos están como referencias resueltas; no hay aún normalizador semántico que derive daños/debilidades/resistencias con reglas propias de Maine.

### QA y limitaciones

41 pruebas de `test_data_engine.py`, `test_shared_extraction_core.py` y `test_phase2.py` pasan con `ResourceWarning` tratado como error; `py_compile` y `git diff --check` pasan. Se añadieron regresiones para el perfil dinámico privado, aislamiento de mapping/caché, referencias ausentes del índice, extracción Maine explícita, procedencia propia de Maine y formatos de salida. Los estados sin evidencia se mantienen desconocidos, no `not_applicable`. El mod UE4SS de generación de mappings no se ejecutó porque el 0.6 activo ya supera las sondas estructurales y de paridad, y regenerar mappings está expresamente fuera del alcance autorizado.

### Fase 3G — índice Maine y dominios permanentes

La rama Maine de `_active_reader_profile` guardaba archivos y contenedores, pero no enumeraba assets ni insertaba filas en `snapshot_assets`. Además, `_inventory` construía el lector como `g2`. Ahora se genera el inventario con el perfil CUE4Parse `g1`, se indexa por `source_fingerprint` y se reutiliza sin reconstruir SQLite. La instalación activa produjo **52,625 paquetes**; reutilizó cinco hashes de contenedores y materializó el inventario una vez. `status` confirmó 0 paquetes fallidos; búsqueda por Black Ox encontró paquetes; las consultas del grafo registraron 78 nodos/163 aristas en nueve paquetes, con 0 fallos. La consulta inversa de la muestra Blueprint no encontró dependientes; el índice de aristas quedó operativo, pero esa muestra no demuestra una relación inversa concreta.

La extracción Maine se repitió tras reparar el índice y otra vez tras corregir el tratamiento de propiedades ausentes. En la última corrida procesó **69/69** entidades en 9.2 s: salud 67, inmunidades explícitas 47, referencias de habilidades 52 y efectos 59. Se reutilizaron 89 paquetes/9,843,668 bytes, con 0 paquetes nuevos. **Corrección de exactitud:** una propiedad de combate ausente en el Blueprint ahora permanece desconocida; ya no se convierte en `[]`. En consecuencia, 17 entidades no tienen evidencia de habilidades y 10 no tienen evidencia de efectos. Maine todavía no tiene una regla validada que convierta esas referencias en daño, resistencias, debilidades o disponibilidad de encuentros; esos campos siguen parciales/desconocidos.

Se consolidaron comandos permanentes basados en los normalizadores v1 ya existentes:

```text
python3 tool/game-reader-poc/data_engine.py extract-domain grounded2 buggies [--output summary|changes|full]
python3 tool/game-reader-poc/data_engine.py extract-domain grounded2 loot [--output summary|changes|full]
python3 tool/game-reader-poc/data_engine.py extract-domain grounded2 weapons [--output summary|changes|full]
python3 tool/game-reader-poc/data_engine.py extract-domain grounded2 all [--output summary|changes|full]
python3 tool/game-reader-poc/data_engine.py extract-all grounded1 [--output summary|changes|full]
python3 tool/game-reader-poc/data_engine.py extract-all grounded2 [--output summary|changes|full]
```

`summary` es la salida predeterminada; `changes` limita valores largos a tipo, conteo y digest semántico, manteniendo los cambios de escalares; `full` guarda el detalle en el scratch local privado. Los baselines de dominio se guardan en `data_engine_baselines`. La entrada de loot se cachea con huella de snapshot, contenedores y fuentes del normalizador; no vuelve a ejecutar el normalizador completo mientras coincidan.

Corridas reales en Augusta `public_test_build`, Steam Build ID `26399478`:

| Dominio | Resultado | Tiempo/caché | Límite conservado |
|---|---|---|---|
| Loot | 152 criaturas, 246 perfiles base/variantes, 241 resueltos; 3 sin propiedad de loot y 2 Blueprints no resueltos. 150 comparaciones, 258 grupos de tiradas duplicadas. | En `extract-all`: full del normalizador v1 85.1 s; 363 paquetes/77,534,758 bytes reutilizados, 0 nuevos. La extracción loot reutilizó ese full en 19.0 s, 0 paquetes nuevos. El full local ocupa 18,005,514 bytes. | Nueve paquetes BP de criaturas/variantes no están en el Asset Index activo; algunos corresponden a SubjectV/TazT/StinkBug/waspDrone, así que pueden dejar perfiles incompletos. QA también compara contra un total histórico fijo de 145; no se trata como pérdida del build actual. La clasificación de alcance usa un mapa histórico. |
| Armas y escudos | 58 armas, 9 escudos, 67 filas, 403 referencias de ataque, 53 mejorables y 158 rutas de mejora. | En ejecución agregada: 25.6 s, 0 paquetes nuevos y 209 reutilizados/43,594,139 bytes. | Parcial por iconos ausentes y dos referencias de ataque de proyectil (BowTarantula y Harpoon) no resueltas; el roster está completo y no faltan filas actuales. Tres dependencias de audio de PaintGun quedaron sin resolver y no afectan esas estadísticas. |
| Buggies | 6 definiciones y actores base, 4 variantes de carrera, 10 etapas gated. | Ejecución agregada: 11.4 s; 155 paquetes/46,333,010 bytes reutilizados, 0 nuevos. | Hatchery e incubación no están resueltos. |

`extract-domain grounded2 all` completó las tres categorías conectadas y persistió baselines de 6 Buggies, 152 criaturas con loot y 67 armas/escudos. El modo `changes` confirmó buggies 6/6 y loot 152/152 sin cambios. La salida `changes` se compactó después de observar un diff de arma que habría incluido arrays completos; los valores largos ahora se representan con sus digests. `extract-all` ejecutó el normalizador completo de criaturas y los tres dominios conectados en aproximadamente 141 s combinados; el loot reutilizó el archivo full producido por esa misma corrida. Las extracciones Maine y Augusta permanecen separadas.

La última comprobación integrada `extract-all grounded2 --output summary` terminó en 58.6 s, con estado `partial` por las dependencias semánticas anotadas, código de salida 0 y **7,560 bytes de stdout**. El detalle completo se conservó en scratch/baselines locales; no se volcó al resumen. `phase2 status` verificó los dos índices sin fallos: Maine 52,625 assets (78 nodos/163 aristas, 0 unresolved) y Augusta 74,888 assets (42 nodos/156 aristas, 0 unresolved); en ambos casos 9 paquetes grafo consultados. La métrica de ejecución y reutilización por dominio permanece registrada en cada resultado/baseline y la salida summary reporta los grupos de errores sin convertir un estado parcial en éxito completo.

Armaduras, amuletos, materiales, consumibles, recetas, MIX.R, Ice Sickles, defensas/oleadas, recompensas, spawns y coordenadas todavía no tienen un adaptador permanente validado en este Data Engine. Los resolvers de adquisición y efectos existentes consumen configuraciones/entradas específicas que no se han conectado a semillas equivalentes del snapshot; por eso no se declaran ejecutables. Las 31 dependencias ausentes de la corrida G2 se clasifican por path: 18 de comportamiento/combate (BP de StinkBug, SubjectV, TazT, Ominent, ArcR/ArcR MKII y Wasp, más una animación de ataque), 5 de presentación/FX/materiales, 6 audio y 2 rutas truncadas (`/Game/Blueprints`, `/Game/R`). Las 18 pueden alterar los detalles de las familias de criaturas/loot que las referencian; no se cuentan como fallos de exportación ni bloquean los demás dominios estáticos. El lector registró 0 errores de exportación y 0 paquetes diferidos. La diferencia histórica de 812 spawns permanece no concluyente y no bloquea esta fase.
