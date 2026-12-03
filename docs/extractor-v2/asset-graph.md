# Asset Graph — propuesta

## Relaciones obtenibles

CUE4Parse puede exponer imports/exports, clase y superclase, referencias de propiedad directas y referencias de paquete; el provider indexa rutas a través de archivos/containers. Los Blueprints cooked pueden aportar clase padre, componentes por defecto, propiedades y referencias a otros assets; parte del comportamiento Kismet puede inspeccionarse, pero reconstruir semántica de ejecución no es equivalente a ejecutar el juego.

DataTables son nodos de paquete más filas con RowName y referencias hacia objetos; `FText`/StringTables relacionan paquete, namespace/key, cultura y valor. Textures, materiales y assets de icono/cards son nodos y referencias de propiedades. Soft paths pueden apuntar a packages ausentes o cargar solo al activarse; dependencias dinámicas y contenido creado en runtime no siempre aparece en el grafo estático.

## Esquema SQLite mínimo

Separar hechos extraídos de interpretación Aphidex:

```text
asset_node(game, build, package_path, export_name, object_index, class_path,
           package_digest, observed_at)
asset_edge(game, build, source_node, target_node, edge_kind, property_path,
           resolution_status, evidence)
data_row(game, build, table_node, row_name, row_digest, schema_digest)
semantic_binding(game, build, catalog_id, asset_node, relation_kind,
                 resolver_version, confidence, evidence)
```

PK técnica: `(game, build, package_path, object_index)`; `export_name` queda como ayuda legible, no identidad única. `asset_edge` contiene únicamente imports, class parent, hard/soft object refs y DataTable/row refs observados. `semantic_binding` contiene decisiones como `catalogId → bestiary creature`, `item → recipe` o `name → official label`; cada una debe guardar origen, método y confianza. No colapsar ambas tablas.

## Cambios e impacto

Registrar digest por package/archivo fuente, digest del esquema/row e ID de build/container. Al cambiar un package, invalidar su nodo y aristas entrantes/salientes; calcular cierre inverso de dependencias estáticas y devolver bindings Aphidex afectados. Procesar diff de filas por `RowName` y no invalidar todas las filas si el hash de una fila no cambia. Mantener usos editoriales y técnicos por separado.

Las referencias faltantes generan nodos `unresolved` y tipos de edge conocidos. Delta entre builds clasifica edge nuevo, eliminado, cambiado o no resuelto. Referencias runtime se añaden como observaciones aparte con `source=UE4SS`, sesión/build/acción y nunca se presentan como relación estática.

## Límites

No hay todavía inventario CUE4Parse de ambos juegos ni validación de referencias inversas real. Las referencias inversas se derivan del conjunto de edges observados y pueden estar incompletas si faltan paquetes, mappings o claves. No construir visualizador ni sustituir SQLite en Fase 0.
