/// Clasificación editorial. Los límites expresan una relación de velocidades
/// comparables. No representan categorías oficiales del juego.
enum MobilityLevel { verySlow, slow, medium, fast, veryFast, extremelyFast }

enum MobilityMode { ground, water, flight }

class CreatureMobility {
  const CreatureMobility(this.mode, this.level);
  final MobilityMode mode;
  final MobilityLevel level;

  // Mediana de 16 perfiles G2 con fly=true y MaxFlySpeed positivo.
  static const flightReference = 2750.0;

  // Límites conservadores sobre la relación criatura/referencia:
  // 0,35 / 0,65 / 1,10 / 1,40 / 1,80. No se muestran cifras en la UI.
  static MobilityLevel? classify(num? speed, num? reference) {
    if (speed == null ||
        reference == null ||
        !speed.isFinite ||
        !reference.isFinite ||
        speed <= 0 ||
        reference <= 0) {
      return null;
    }
    final ratio = speed / reference;
    if (ratio <= .35) return MobilityLevel.verySlow;
    if (ratio <= .65) return MobilityLevel.slow;
    if (ratio <= 1.10) return MobilityLevel.medium;
    if (ratio <= 1.40) return MobilityLevel.fast;
    if (ratio <= 1.80) return MobilityLevel.veryFast;
    return MobilityLevel.extremelyFast;
  }

  static List<CreatureMobility> g2(Map movement, Map navigation, Map player) {
    final result = <CreatureMobility>[];
    void add(MobilityMode mode, Object? raw, Object? reference) {
      final level = classify(
        raw is num ? raw : null,
        reference is num ? reference : null,
      );
      if (level != null) result.add(CreatureMobility(mode, level));
    }

    if (navigation['bCanWalk'] == true || navigation['ground'] == true) {
      add(
        MobilityMode.ground,
        movement['MaxSprintSpeed'],
        player['MaxSprintSpeed'],
      );
    }
    if (navigation['bCanSwim'] == true) {
      add(MobilityMode.water, movement['MaxSwimSpeed'], player['MaxSwimSpeed']);
    }
    if (navigation['bCanFly'] == true) {
      add(MobilityMode.flight, movement['MaxFlySpeed'], flightReference);
    }
    return result;
  }
}
