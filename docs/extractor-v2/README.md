# Aphidex Extractor v2 — Fase 0

Reconocimiento técnico de solo lectura realizado el 2026-12-02. Esta carpeta registra evidencia para diseñar una prueba de concepto pequeña; no contiene código del extractor v2, paquetes del juego, mappings, claves, rutas del dispositivo ni dumps.

## Cómo retomar

1. Leer este índice y luego solo el documento relacionado con el cambio pendiente.
2. Consultar `device.local.json` en esta misma carpeta para rutas de esta estación. Está ignorado por Git; no copiar sus valores a mensajes, issues ni documentación versionada.
3. Reutilizar los exports existentes. No lanzar los importadores históricos sin una revisión puntual: algunos reescriben catálogos y `tool/import_grounded2_v4_4.py` elimina imágenes de tarjetas que no encuentra referenciadas.
4. Marcar cada evidencia con estado: `verified`, `probable`, `unknown` o `blocked`. `coverage.csv` es la matriz consultable.
5. Esta fase no ejecutó el extractor v1, no instaló dependencias, no modificó instalaciones de juegos ni modificó ramas remotas.

## Documentos

- [environment.md](environment.md): host, DevKit, repositorio, herramientas y exportaciones.
- [fmodel-cue4parse.md](fmodel-cue4parse.md): perfiles, formatos, mappings y compatibilidad del lector.
- [extractor-v1-catalog.md](extractor-v1-catalog.md): pipeline v1, entradas/salidas, caché, consumidores y riesgos del catálogo.
- [localization-graphics.md](localization-graphics.md): idiomas, dumper, FText, recursos y capturas.
- [asset-graph.md](asset-graph.md): cobertura observable y modelo de relaciones propuesto.
- [onix-prs.md](onix-prs.md): estado observado de PR #3/#4/#7/#8/#9 e Issue #10.
- [architecture-roadmap.md](architecture-roadmap.md): contratos, secuencia y prueba de concepto para Fase 1.

## Alcance y privacidad

Los nombres de proyectos Unreal y las referencias de código se documentan como metadatos técnicos. No guardar aquí valores de AES, contenido de mappings, rutas locales, JSON de paquetes ni traducciones sin validar. La publicación externa sigue sujeta a la licencia source-available de Aphidex y a los derechos de terceros; los datos y recursos de los juegos no se redistribuyen como parte de esta investigación.

## Estado al cierre

- Fase 0 consolidada en commit independiente; documentación revisada para evitar rutas del dispositivo, claves, mappings o dumps privados.
- Fase 1A: PR #8, #7, #3, #4, #9 y #12 integrados en `main`; QA focalizada y regresión completa aprobadas. Issues #1, #2, #5 y #6 cerrados; Issue #10 permanece bloqueado por evidencia del propietario.
- Entorno: JDK Temurin 21 existente recuperado en configuración privada del DevKit; preflight Linux sin bloqueos. .NET SDK 10.0.404 instalado de forma aislada por usuario y verificado contra SHA-512 oficial.
- CUE4Parse y CUE4Parse-Conversion `1.2.2.202612` requieren `net10.0`; el SDK permite preparar la toolchain, pero no acredita compatibilidad con los paquetes sin probar.
- Grounded 1 y Grounded 2, paquetes originales y exports existentes están disponibles localmente. La configuración activa de FModel y el mapping compatible con cada build no se verificaron en este host.
- Lectura directa: parcialmente preparada; POC bloqueada hasta recuperar/verificar perfiles y mappings de Maine y Augusta. No se usan candidatos por inferencia.
- Issue #10 y localización oficial pt-BR siguen bloqueados por procedencia y controles de cultura/build.
