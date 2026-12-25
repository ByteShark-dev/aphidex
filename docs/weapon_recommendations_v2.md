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
