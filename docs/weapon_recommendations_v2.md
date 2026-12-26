# Recomendaciones de armas V2

Base inicia en nivel 0 y tier de origen. Mi equipo conserva copias independientes con su nivel, tier, munición, ataque y efectos elegidos. Máxima compara configuraciones hipotéticas dentro de las rutas de progreso disponibles. Los cambios se guardan localmente por juego.

## Modelo

Los simuladores locales de G1 V0.5.1 y G2 V10.4 ejecutan escenarios temporizados con parámetros normalizados. Los contenedores AXM1 guardan entradas del modelo, no tiempos de victoria precalculados. El decodificador no requiere dependencias adicionales. La interfaz ejecuta las comparaciones en un isolate.

G1 distingue progresión NG+, rutas de forja y dos efectos de un ejemplar infusionado. La categoría relativa ignora los efectos aleatorios. Las propuestas de pares de familias distintas son hipótesis sin coexistencia ni probabilidad de caída verificadas. G2 conserva tier de arma y munición, ataque, medio y forja independientes. El orden, la acumulación y el alcance de los bonus de tier siguen siendo sensibilidades. La carga perfecta es opcional y condicional.

Los tiempos son estimaciones del escenario. El comportamiento, la cadencia, la geometría y ciertas reglas de mejora contienen supuestos. Los recuentos de escenarios ganados no representan probabilidades. No se incluyen bonificaciones de armaduras, amuletos ni mutaciones.

## Cobertura y evidencia pendiente

La cobertura de `assets/data/weapon_models_v2/coverage.json` conserva los IDs sin perfil y los motivos. G1 dispone de 52 perfiles temporizados de 74 identidades individuales. Cinco identidades de reinas y cuervo son dummies sin perfil de combate y otras 17 requieren ataques temporizados, en algunos casos también salud o velocidad. Seis fichas editoriales no representan una criatura individual. Los efectos de roll sin modelo se conservan en Mi equipo sin puntuación.

Hay rutas para 69 de las 74 opciones G1. `BossIBMBombGlove`, `InfusedBombGlove` y `StaffSpicy` requieren geometría y tiempos del impacto condicional. `StaffAntQueen` y `StaffMint` requieren una secuencia ofensiva con tiempos resueltos. La regresión numérica cubre 288 casos.

G2 dispone de 109 perfiles incluyendo contextos de superficie y agua. Tres fichas requieren seleccionar el medio. La variante submarina de Toe Biter Nymph carece de velocidad serializada. Otros perfiles carecen de salud, reacción, movimiento o ataques ofensivos resueltos. Los IDs y motivos concretos están en el manifiesto. Los contextos de infusión o encuentro sin modelo correspondiente permanecen sin estimación.

Hay rutas para 53 de las 58 opciones G2. `BombGas`, `BombSour`, `BombSourUnique` y `PaintGun` carecen de una ruta de combate respaldada. `RomanCandle` requiere una secuencia ofensiva con tiempos resueltos. La regresión numérica cubre 498 casos, incluidos escenarios alternativos de guardia.

El propietario puede aportar mediciones de cadencia, guardia, reglas de tier, alcance de proyectiles y efectos en el mismo build. La evidencia estática no confirma comportamiento runtime. Los parámetros de estados que usan valores de respaldo se identifican en cada perfil.

## Verificación

`python3 -B tool/validate_weapon_simulation.py` comprueba los contenedores, las rutas, los tiers y los IDs. `flutter test --no-pub test/weapon_simulation_test.dart` compara fixtures numéricos con ambos prototipos y verifica configuraciones propias. Ejecutar también `flutter test --no-pub` y `flutter analyze --no-pub` para la regresión de la aplicación.

El empaquetador `tool/pack_recommendation_models.py` transforma entradas normalizadas en AXM1. Los adaptadores de exportación requieren los prototipos privados autorizados y se ejecutan con `python3 -B`. No deben incorporarse archivos fuente del juego al repositorio.

## Incremento UI y variantes #24 / #26

Checkpoint local de integración. El selector compartido se utiliza en criaturas y equipo. El mapa conserva un mundo activo dentro del ámbito Ambos. Las fichas separan resumen, combate, botín y ubicación cuando hay contenido, con la infusión junto a la foto. La búsqueda de equipo incluye objetos de distintas categorías y munición; la de criaturas y G1 ignora acentos y separadores.

La resolución compartida conserva el comportamiento de reemplazo y combinación existente. El cálculo compatible y sus motivos reciben el mismo contexto. El simulador V2 sigue sin ejecutar variantes sin un perfil numérico validado. La identidad invalida resultados anteriores al cambiar la selección. Los perfiles de base no acreditan perfiles de variante.

Pendientes de #24: filtros avanzados y enlaces bidireccionales de equipo, revisión de tarjetas de ataques y botín, índice de efectos, defensas y grupos, presentación de Mi equipo y alternativas del recomendador, revisión visual y accesibilidad en tablet/web. Los modos de equipo existentes se conservan. #26 permanece abierto hasta validar los modelos específicos y la actualización de resultados en esas variantes.

### Cobertura del incremento de interfaz

| Criterio | Estado y límite |
|---|---|
| #24.1 Navegación | Se conserva GameBrandMark y el selector compartido. Ambos mantiene un mundo de mapa independiente. La revisión visual de resultados y orden en tablet queda pendiente. |
| #24.2 Criaturas | Secciones existentes y búsqueda normalizada. Botín agrupado por nombre y cantidad, con tiradas originales desplegables y sin sumar probabilidades. Revisión visual de ataques y modo compacto pendiente. |
| #24.3 Equipo | Búsqueda y categorías en ambos juegos. G2 incorpora filtros de categoría, tier, daño, manos, compatibilidad y adquisición según los datos disponibles. G1 añade filtro de tier. Enlaces G2 entre armas, munición y escudos. Quedan pendientes relaciones completas de recetas/materiales/criaturas desde todas las fichas y filtros equivalentes donde G1 carece de campos. |
| #24.4 Mi equipo | Copias independientes de armas y piezas de armadura por juego, acceso desde perfil y fichas, duplicación, eliminación y estado equipado. Las armas reutilizan el editor de configuraciones validado. Las piezas aún no tienen mejoras validadas por nivel ni comparación de estadísticas. |
| #24.5 Recomendador | Se conservan motor y modos. Resultados agrupados por arma con alternativas expandibles y límite configurable de armas. Las copias se presentan agrupadas. Los perfiles de variante sin evidencia siguen sin estimación. |
| #24.6 Efectos | Índice buscable y filtrable, ficha individual, relaciones de equipo agrupadas por origen y estados de carga/error/sin relaciones. Se usan relaciones explícitas del catálogo, incluidas armaduras, amuletos y mejoras. Las relaciones de criaturas y otros sistemas siguen pendientes de un índice validado. |
| #24.7 Defensas | Resumen, enemigos, grupos y equipo, navegación de grupos vertical y rápida compartida con MIX.R. Se distingue composición parcial y se conservan ubicaciones de la fuente. |
| #24.8 Mapa | Mundo independiente existente y restauración de posición por capa G2 durante la sesión del mapa. QA de marcadores, zoom y retorno en tablet/web pendiente. |
| #24.9 Perfil y ajustes | Acceso a Mi equipo desde el perfil. Nuevas etiquetas en ES/EN/RU/pt-BR. Pendiente aceptación visual con texto escalado y temas en tablet/web. |
| #26 Variantes | Se conserva el contexto compartido de la ficha y el cálculo compatible. Onix investiga 63 encuentros y 54 infusiones. No se modificaron perfiles ni fórmulas. |

Los issues permanecen abiertos. La aceptación visual corresponde a Onix y al propietario. La localización y las pruebas de interfaz se verifican con el gate del checkpoint. No se incluye distribución ni publicación.

### Datos requeridos para los perfiles de variante

Los siguientes identificadores proceden de `coverageResolution.g2Variants`. Para cada par de identidad base y variante se necesita confirmar el actor y build, salud, medio y movimiento, reacción/guardia, ataques con tiempos y patrones, mitigación por tipo y configuración de estados. Solo corresponden los campos aplicables al actor. Se requiere evidencia del vínculo entre infusión/encuentro y perfil, incluidas las reglas de reemplazo y las inmunidades cuando estén disponibles. No se deriva mitigación numérica del porcentaje editorial de debilidad.

| Criatura | Encuentros | Infusiones |
|---|---|---|
| `g2_northern_scorpion` | `g2_wave_scorpion_northern_wave` | — |
| `g2_northern_scorpion_jr` | `g2_wave_scorpion_jr_northern_wave` | — |
| `g2_northern_scorpling` | `g2_wave_scorpling_northern_wave` | — |
| `g2_ogre_diving_bell_spider` | — | `fresh`, `sour`, `spicy` |
| `g2_ogre_termite_king` | — | `fresh`, `sour`, `spicy` |
| `g2_ogrr_blue_butterfly` | — | `fresh`, `sour`, `spicy` |
| `g2_ogrr_cricket` | — | `fresh`, `sour`, `spicy` |
| `g2_ogrr_green_shield_bug` | — | `fresh`, `sour`, `spicy` |
| `g2_ogrr_ladybug` | — | `fresh`, `sour`, `spicy` |
| `g2_ogrr_northern_scorpion` | — | `fresh`, `sour`, `spicy` |
| `g2_ogrr_pincher_earwig` | — | `fresh`, `sour`, `spicy` |
| `g2_ogrr_praying_mantis_nymph` | — | `fresh`, `sour`, `spicy` |
| `g2_ogrr_rust_beetle` | — | `fresh`, `sour`, `spicy` |
| `g2_ogrr_striped_bark_scorpion` | — | `fresh`, `sour`, `spicy` |
| `g2_ogrr_tiger_mosquito` | — | `fresh`, `sour`, `spicy` |
| `g2_ogrr_toe_biter` | — | `fresh`, `sour`, `spicy` |
| `g2_ogrr_toe_biter_leviathan` | — | `fresh`, `sour`, `spicy` |
| `g2_ogrr_wasp` | — | `fresh`, `sour`, `spicy` |
| `g2_ogrr_wasp_drone` | — | `fresh`, `sour`, `spicy` |
| `g2_ogrr_whipper_earwig` | — | `fresh`, `sour`, `spicy` |
| `g2_ogrr_wolf_spider` | — | `fresh`, `sour`, `spicy` |
| `g2_orc_bee` | `g2_wave_bee_orc_wave` | — |
| `g2_orc_black_soldier_ant` | `Ant_Soldier_Black_Augusta_ORC_A_Named`, `Ant_Soldier_Black_Augusta_ORC_B_Named`, `g2_wave_ant_soldier_black_augusta_orc_wave` | — |
| `g2_orc_blue_butterfly` | `BlueButterfly_ORC_A_Named`, `g2_wave_blue_butterfly_orc_wave` | — |
| `g2_orc_cockroach` | `g2_wave_cockroach_orc_wave` | — |
| `g2_orc_cockroach_nymph` | `g2_wave_cockroach_nymph_orc_wave` | — |
| `g2_orc_cockroach_queen` | `Cockroach_Queen_ORC_Named`, `g2_wave_cockroach_queen_orc_wave` | — |
| `g2_orc_cricket` | `Cricket_ORC_A_Named`, `g2_wave_cricket_orc_wave` | — |
| `g2_orc_firefly` | `g2_wave_firefly_augusta_orc_wave`, `g2_wave_firefly_orc` | — |
| `g2_orc_green_shield_bug` | `GreenShieldBug_Augusta_ORC_Named_A`, `g2_wave_green_shield_bug_augusta_orc_wave` | — |
| `g2_orc_ladybug` | `g2_wave_ladybug_augusta_orc_wave` | — |
| `g2_orc_larva` | `g2_wave_larva_orc_wave` | — |
| `g2_orc_mosquito` | `g2_wave_mosquito_augusta_orc_wave` | — |
| `g2_orc_northern_scorpion` | `Scorpion_Adult_Northern_ORC_A_Named`, `Scorpion_Adult_Northern_ORC_B_Named`, `g2_wave_scorpion_adult_northern_orc_wave` | — |
| `g2_orc_northern_scorpion_jr` | `g2_wave_scorpion_jr_northern_orc_wave` | — |
| `g2_orc_northern_scorpling` | `g2_wave_scorpling_orc_wave` | — |
| `g2_orc_pincher_earwig` | `Earwig_Augusta_ORC_A_Named`, `g2_wave_earwig_augusta_orc_wave` | — |
| `g2_orc_potato_beetle` | `PotatoBug_Augusta_ORC_A_Named`, `PotatoBug_Augusta_ORC_B_Named`, `g2_wave_potato_bug_augusta_orc_wave` | — |
| `g2_orc_praying_mantis_nymph` | `GreenMantis_ORC_Named`, `g2_wave_green_mantis_orc_wave` | — |
| `g2_orc_red_soldier_ant` | `g2_wave_ant_soldier_brown_augusta_orc_wave` | — |
| `g2_orc_rust_beetle` | `RustBeetle_Augusta_ORC_A_Named`, `g2_wave_rust_beetle_augusta_orc_wave` | — |
| `g2_orc_spiderling` | `g2_wave_spiderling_augusta_orc_wave` | — |
| `g2_orc_stinkbug` | `StinkBug_ORC_Named`, `g2_wave_stink_bug_orc_wave` | — |
| `g2_orc_striped_bark_scorpion` | `g2_wave_scorpion_adult_striped_bark_orc_wave` | — |
| `g2_orc_striped_bark_scorpion_jr` | `g2_wave_scorpion_jr_striped_bark_orc_wave` | — |
| `g2_orc_striped_bark_scorpling` | `g2_wave_scorpling_striped_bark_orc_wave` | — |
| `g2_orc_tiger_mosquito` | `Mosquito_Tiger_Augusta_ORC_Named_A`, `g2_wave_mosquito_tiger_augusta_orc_wave` | — |
| `g2_orc_toe_biter` | `ToeBiter_Land_Adult_ORC_Named_A`, `g2_wave_toe_biter_land_adult_orc_wave` | — |
| `g2_orc_toe_biter_leviathan` | `ToeBiter_Leviathan_ORC_Named_A`, `g2_wave_toe_biter_leviathan_orc_wave` | — |
| `g2_orc_toe_biter_nymph` | `g2_wave_toe_biter_land_nymph_orc_wave` | — |
| `g2_orc_wasp` | `Wasp_Augusta_ORC_A_Named`, `g2_wave_wasp_augusta_orc_wave` | — |
| `g2_orc_wasp_drone` | `g2_wave_wasp_drone_augusta_orc_wave` | — |
| `g2_orc_weaver` | `g2_wave_spider_orb_weaver_augusta_orc_wave` | — |
| `g2_orc_weaver_jr` | `g2_wave_spider_orb_weaver_jr_augusta_orc_wave` | — |
| `g2_orc_weevil` | `g2_wave_weevil_orc_wave` | — |
| `g2_orc_whipper_earwig` | `Earwig_Range_Augusta_ORC_A_Named`, `g2_wave_earwig_range_augusta_orc_wave` | — |
| `g2_orc_wolf_spider` | `Spider_Wolf_ORC_Named`, `g2_wave_spider_wolf_orc_wave` | — |
| `g2_termite_nymph` | `release_0_6_centipede_termitenymph` | — |
| `g2_termite_soldier` | `release_0_6_centipede_termitesoldier` | — |
| `g2_termite_worker` | `release_0_6_centipede_termiteworker` | — |

La lista delimita las identidades pendientes conocidas, sin afirmar que cada campo exista en el juego. G1 no tiene variantes declaradas en esta sección del manifiesto.

### Selección práctica de munición G2

La proyección de rutas prácticas excluye los siguientes IDs del ranking Base,
Máxima, Mi equipo y la cobertura de defensas. Los datos originales, los modelos
y las fórmulas se conservan para inspección técnica. La compatibilidad nativa
no demuestra disponibilidad durante el juego. La evidencia corresponde al
build estable G2 26399478 y no se extrapola desde G1.

| ID | Motivo |
|---|---|
| `ArrowBomb` | Sin nombre de catálogo corroborado ni receta o fuente de adquisición identificada. |
| `ArrowSalt` | Sin nombre de catálogo corroborado ni receta o fuente de adquisición identificada. |
| `ArrowSplinterPoison` | Sin nombre de catálogo corroborado ni receta o fuente de adquisición identificada. |
| `ArrowLips` | Receta nativa identificada, sin nombre de catálogo corroborado. |
| `GreatArrowLips` | Receta nativa identificada, sin nombre de catálogo corroborado. |

La disponibilidad en ejecución sigue sin verificarse para los cinco IDs.
La exclusión no demuestra que los objetos estén descartados o ausentes del
juego. Las configuraciones propias guardadas se conservan y pueden editarse.
Para volver a incluir una ruta se requiere evidencia suficiente de identidad
pública y obtención aplicable.
