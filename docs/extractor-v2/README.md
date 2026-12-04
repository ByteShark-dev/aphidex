# Aphidex Extractor v2 — continuidad de Fase 0 a Fase 2

Reconocimiento técnico realizado el 2026-12-02 y actualizado con la POC acotada de Fase 1C. La POC vive en `tool/game-reader-poc/`; esta documentación no contiene paquetes del juego, mappings, claves, rutas del dispositivo ni dumps.

## Cómo retomar

1. Leer este índice y luego solo el documento relacionado con el cambio pendiente.
2. Consultar `device.local.json` en esta misma carpeta para rutas de esta estación. Está ignorado por Git; no copiar sus valores a mensajes, issues ni documentación versionada.
3. Reutilizar los exports existentes. No lanzar los importadores históricos sin una revisión puntual: algunos reescriben catálogos y `tool/import_grounded2_v4_4.py` elimina imágenes de tarjetas que no encuentra referenciadas.
4. Marcar cada evidencia con estado: `verified`, `probable`, `unknown` o `blocked`. `coverage.csv` es la matriz consultable.
5. `device.local.json` conserva solo configuración específica de estación y está ignorado por Git. No copiar sus rutas a documentación o mensajes.
6. La POC de lectura y la infraestructura de snapshots no sobrescriben exports ni archivos del juego.

## Documentos

- [environment.md](environment.md): host, DevKit, repositorio, herramientas y exportaciones.
- [fmodel-cue4parse.md](fmodel-cue4parse.md): perfiles, formatos, mappings y compatibilidad del lector.
- [extractor-v1-catalog.md](extractor-v1-catalog.md): pipeline v1, entradas/salidas, caché, consumidores y riesgos del catálogo.
- [localization-graphics.md](localization-graphics.md): idiomas, dumper, FText, recursos y capturas.
- [asset-graph.md](asset-graph.md): cobertura observable y modelo de relaciones propuesto.
- [onix-prs.md](onix-prs.md): estado observado de PR #3/#4/#7/#8/#9 e Issue #10.
- [architecture-roadmap.md](architecture-roadmap.md): contratos, comandos, snapshots de ramas y límites de Fase 2.

## Alcance y privacidad

Los nombres de proyectos Unreal y las referencias de código se documentan como metadatos técnicos. No guardar aquí valores de AES, contenido de mappings, rutas locales, JSON de paquetes ni traducciones sin validar. La publicación externa sigue sujeta a la licencia source-available de Aphidex y a los derechos de terceros; los datos y recursos de los juegos no se redistribuyen como parte de esta investigación.

## Estado al cierre

- Fase 0 consolidada en commit independiente; documentación revisada para evitar rutas del dispositivo, claves, mappings o dumps privados.
- Fase 1A: PR #8, #7, #3, #4, #9 y #12 integrados en `main`; QA focalizada y regresión completa aprobadas. Issues #1, #2, #5 y #6 cerrados; Issue #10 permanece bloqueado por evidencia del propietario.
- Entorno: JDK Temurin 21 recuperado desde la instalación existente en la configuración privada del DevKit; preflight Linux sin bloqueos. .NET SDK 10.0.404 aislado por usuario.
- CUE4Parse `1.2.2.202612` funciona en lectura directa con `net10.0`. El proyecto POC fija solo CUE4Parse core; la ruta de conversión gráfica está excluida hasta resolver advisories de su dependencia ImageSharp.
- Grounded 1 y Grounded 2 originales y exports están disponibles. Se verificó un mapping Maine y dos mappings Augusta en formato `.usmap`; `fmodel-cue4parse.md` detalla la asociación y el desajuste de build de Grounded 2.
- Lectura directa: verificada en muestras de Maine y Augusta instalados. La paridad G1 es exacta en tres paquetes de entidades y tres texturas; G2 solo en algunas muestras por diferencia entre el build instalado 0.5.0.1 y los exports FModel 0.6.0.0.
- FModel se conserva como respaldo y referencia. Su configuración UI/perfil activo sigue sin recuperarse, por lo que no se puede certificar que el mapping de `Ordenar` fuera el perfil activo de FModel.
- Fase 2: detector Steam de G2 y cache SQLite implementados. La instalación Steam activa detectada es `public_test_build`, build `26399478`; Stable no está instalada en Steam en este host. Snapshots quedan separados por rama/build.
- Mapping de la instalación `public_test_build`: comprobado con cuatro pruebas CUE4Parse (criatura, tabla, equipamiento y un paquete del marcador más nuevo); la criatura Termite King tuvo paridad exacta contra el export FModel correspondiente. La fuente del mapping y la cultura de las demás estructuras no se certifican por este resultado.
- Reutilización: primer índice 441.88 s; repetición con las cuatro sondas finales 60.35 s. Reutilizó cinco hashes de contenedores y el índice de 74,888 assets. Mediciones de esta estación/build, sin extrapolar ahorro.
- Comparación entre ramas aún no validada con dos snapshots Steam reales porque falta instalar Stable. La prueba sintética del comparador verifica altas/bajas y contenido idéntico; la comparación actual es por rutas de paquetes y SHA-256 de contenedores, no por propiedades semánticas.
- Gráficos: CUE4Parse identifica texturas y la serialización de metadatos coincide con FModel en tres muestras; no se decodificaron píxeles ni se verificaron dimensiones, transparencia o composición.
- Issue #10 y oficialidad de localizaciones pt-BR siguen bloqueados por procedencia y evidencia del build/cultura.
