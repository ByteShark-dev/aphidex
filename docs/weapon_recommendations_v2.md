# Recomendaciones de armas V2

El incremento 2 permanece abierto. La selección de configuraciones y la presentación de muestras están integradas. Falta ejecutar el modelo completo en la aplicación para todas las configuraciones y encuentros compatibles.

## Contrato

- Base es el modo inicial y usa nivel 0 y tier de origen.
- Mi equipo guarda copias independientes por juego, con nivel, ruta, tier, munición y ataque. Una configuración legal sin resultado se conserva y se identifica como no evaluada.
- Máxima compara mejoras hipotéticas dentro de las opciones verificadas. G1 conserva su progresión REMIX.D y exige los dos efectos reales de un ejemplar infusionado en Mi equipo. G2 usa sus propias reglas de tier y forja.
- La munición conserva su tier independiente cuando está disponible. Los ataques de carga perfecta son condicionales. Las estimaciones no son probabilidades ni resultados de ejecución del juego.
- Armaduras, amuletos y mutaciones quedan fuera de la fórmula.

## Procedencia y límites

Los selectores proceden de los contratos estructurales de G1 V0.5.1 y G2 V10.4. Los recursos de encuentros contienen únicamente identificadores, opciones y métricas derivadas de escenarios hipotéticos. No contienen archivos fuente del juego.

La referencia G1 tiene 74 identidades estructurales y resultados para 52 de las 74 identidades de carta enlazadas. Hay resultados de modos para NG 0, 1 y 4. Las muestras de ejemplares y efectos solo cubren combinaciones temporizadas previamente evaluadas. El catálogo conserva los 93 efectos y señala 31 identificadores de efecto parcialmente modelados en el prototipo.

La referencia G2 contiene 58 opciones estructurales. Las muestras temporizadas V10.4 cubren diez contextos y quince armas en conjunto. Toe Biter requiere resolver el medio antes de mostrar su muestra. No constituyen un ranking completo de las 58 opciones. Los valores de forja, el orden y alcance de los bonus de tier y la cadencia siguen sujetos a las sensibilidades documentadas por el modelo.

No se debe aprobar el gate mientras falten el cálculo de configuraciones arbitrarias y la cobertura de encuentros y armas compatibles. Los contextos de infusión o variantes sin una referencia correspondiente se muestran sin estimación. Tampoco se extrapolan tiempos entre niveles o progresiones.

## Verificación

Ejecutar `python3 -B tool/validate_weapon_recommendations_v2.py`, `flutter test --no-pub test/weapon_recommendations_v2_test.dart` y `flutter analyze --no-pub`. Las pruebas verifican los contratos, la separación de medios, las copias independientes y el rechazo de resultados sin cobertura. La aceptación del modelo completo requiere además regresiones numéricas contra los prototipos para ambos juegos.
