import 'dart:math' as math;

enum StunAvailability {
  available,
  immune,
  unavailable,
  noContribution,
  airborneOnly,
}

/// Teórico desde cero, sin pérdida de acumulación entre bloqueos.
class StunPresentation {
  const StunPresentation(
    this.availability, {
    this.threshold,
    this.contribution,
    this.blocks,
    this.duration,
    this.cooldown,
  });
  final StunAvailability availability;
  final double? threshold, contribution, duration, cooldown;
  final int? blocks;

  factory StunPresentation.resolve({
    required Map? reaction,
    required Map? constants,
    bool immune = false,
    bool airborne = false,
    bool canFly = false,
    bool immuneFlying = false,
  }) {
    double? number(Object? value) =>
        value is num && value.isFinite && value >= 0 ? value.toDouble() : null;
    final duration = number(reaction?['StunDuration']);
    final cooldown = number(reaction?['StunCooldown']);
    StunPresentation result(StunAvailability state) =>
        StunPresentation(state, duration: duration, cooldown: cooldown);
    if (immune) return result(StunAvailability.immune);
    if (reaction == null || constants == null) {
      return result(StunAvailability.unavailable);
    }
    if (reaction['bOnlyStunWhileFlying'] == true && (!canFly || !airborne)) {
      return result(
        canFly ? StunAvailability.airborneOnly : StunAvailability.unavailable,
      );
    }
    final threshold = number(reaction['MaxStunValue']);
    final base = number(constants['parryStun']);
    final bonus = airborne && canFly && !immuneFlying
        ? number(constants['flyingStun'])
        : 0.0;
    if (threshold == null || threshold <= 0 || base == null || bonus == null) {
      return result(StunAvailability.unavailable);
    }
    final contribution = base + bonus;
    if (contribution <= 0) return result(StunAvailability.noContribution);
    final ratio = threshold / contribution;
    if (!ratio.isFinite || ratio > 1000000) {
      return result(StunAvailability.unavailable);
    }
    return StunPresentation(
      StunAvailability.available,
      threshold: threshold,
      contribution: contribution,
      blocks: math.max(1, ratio.ceil()),
      duration: duration,
      cooldown: cooldown,
    );
  }
}
