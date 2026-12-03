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

- Entorno: verificado; preflight Linux sin bloqueo.
- Lectura directa CUE4Parse: probable y técnicamente adecuada; falta validación de ambos juegos en un entorno con .NET.
- Selección de versión Unreal, perfil exacto de FModel y mapping activo: desconocidos desde el host actual.
- Localización pt-BR oficial: G2 tiene TSV locales que coinciden por clave con las 433 requests, pero no registran build ni demuestran cambio efectivo de cultura; G1 y el criterio de control siguen bloqueados (Issue #10).
- Fase 1: no iniciada.
