import 'dart:math' as math;

typedef ModelMap = Map<String, dynamic>;

double _n(Object? value, [double fallback = 0]) =>
    value is num ? value.toDouble() : fallback;
double _approach(double x, double goal, double step) =>
    x + math.max(-step, math.min(step, goal - x));

/// The V0.5.1 mobile scenario. Inputs are normalized model parameters.
/// A null result means the scenario did not finish, not zero damage.
class G1WeaponSimulator {
  const G1WeaponSimulator(this.constants);
  final ModelMap constants;

  double? simulate(
    ModelMap target,
    ModelMap plan, {
    required int level,
    required int ng,
    required String healthPolicy,
    List<String> rolls = const [],
  }) {
    const dt = .1;
    const eps = 1e-8;
    final player = (constants['player'] as Map).cast<String, dynamic>();
    final reaction = (target['reaction'] as Map).cast<String, dynamic>();
    final ai = (target['ai'] as Map).cast<String, dynamic>();
    final attacks = (target['attacks'] as List).cast<Map>();
    final events = (plan['events'] as List).cast<List>();
    if (attacks.isEmpty || events.isEmpty) return null;
    final baseForge = _n(constants['baseForge']);
    final representative = _n(plan['factor'], 1);
    final highStep = representative == 1
        ? 0.0
        : representative - (1 + 5 * baseForge);
    final factor =
        1 +
        math.min(level, 5) * baseForge +
        math.max(0, math.min(level, 9) - 5) * highStep +
        math.max(0, level - 9) * _n(constants['legendaryForge']);
    final critMultiplier = _n(constants['critMultiplier'], 1);
    final baseCrit = _n(plan['crit']);
    var crit = baseCrit;
    var critExtra = _n(plan['critExtra']);
    final damageFactors = List<double>.filled(events.length, 1);
    final heals = <int, double>{
      for (final entry in (plan['heals'] as Map).entries)
        int.parse(entry.key.toString()): _n(entry.value),
    };
    final rollData = plan['rolls'] as Map? ?? const {};
    for (final roll in rolls) {
      final v = rollData[roll] as List?;
      if (v == null) return null;
      switch (v[0]) {
        case 'damage':
          for (var j = 0; j < events.length; j++) {
            damageFactors[j] *= _n((v[1] as List)[j], 1);
          }
        case 'crit':
          crit = math.min(1, crit + _n(v[1]));
        case 'critDamage':
          critExtra += _n(v[1]);
        case 'heal':
          for (final index in v[2] as List) {
            final j = index as int;
            heals[j] = (heals[j] ?? 0) + _n(v[1]);
          }
      }
    }
    final hpMultiplier = healthPolicy == 'compound'
        ? math.pow(_n(constants['healthMultiplier'], 1), ng).toDouble()
        : 1 + (_n(constants['healthMultiplier'], 1) - 1) * ng;
    final enemyDamage =
        1 +
        ng * (_n(constants['damageMultiplier'], 1) - 1) +
        _n(constants['damageIncrement']) * ng * (ng - 1) / 2;
    var hp = _n(target['hp']) * hpMultiplier;
    var php = 100.0;
    var distance = 400.0;
    final fly = target['fly'] == true;
    final water = target['medium'] == 'underwater';
    final speed = _n(target['speed']);
    final playerSpeed = _n(player[water ? 'MaxSwimSpeed' : 'MaxWalkSpeed']);
    var height = fly ? _n(ai['PreferredMinimumHeight'], 100) : 0.0;
    if (fly && height == 0) height = 100;
    final attackSpeed = _n(plan['speed'], 1);
    final cycle = _n(plan['cycle']) / attackSpeed;
    var nextPlayer = _n(events.first[0]) / attackSpeed;
    var index = 0;
    var enemyNext = 0.0,
        enemyEnd = 0.0,
        stun = 0.0,
        stunEnd = 0.0,
        stunReady = 0.0;
    var roughUntil = 0.0, critAcc = 0.0, enemyIndex = 0, attempts = 0;
    Map? activeEnemy;
    final enemyHits = <double>[];
    final cooldowns = <String, double>{};
    final activeDots = <String, List<double>>{};
    final debuffs = <String, List<double>>{};
    final validStun =
        [
          'MaxStunValue',
          'StunDuration',
          'StunDecayRate',
          'StunCooldown',
        ].every(reaction.containsKey) &&
        _n(reaction['MaxStunValue']) > 0;
    void addStun(double amount, double t) {
      if (!validStun ||
          t < stunReady ||
          (reaction['bOnlyStunWhileFlying'] == true && height <= 0)) {
        return;
      }
      stun += amount;
      if (stun >= _n(reaction['MaxStunValue'])) {
        stun = 0;
        stunEnd = t + _n(reaction['StunDuration']);
        stunReady = stunEnd + _n(reaction['StunCooldown']);
        activeEnemy = null;
        enemyHits.clear();
        enemyEnd = stunEnd;
        enemyNext = math.max(enemyNext, stunEnd);
      }
    }

    var lastTime = 0.0;
    for (var tick = 0; tick <= 1200; tick++) {
      final t = tick * dt;
      lastTime = t;
      if (hp <= eps || php <= eps) break;
      if (validStun) {
        stun = math.max(0, stun - _n(reaction['StunDecayRate']) * dt);
      }
      for (final key in activeDots.keys.toList()) {
        final dot = activeDots[key]!;
        if (t > dot[1] + eps) {
          activeDots.remove(key);
          continue;
        }
        if (t + eps >= dot[2]) {
          hp -= math.min(hp, math.max(0, dot[0]));
          dot[2] += dot[3];
        }
      }
      if (hp <= eps) break;
      debuffs.removeWhere((_, v) => v[0] <= t);
      double mod(String name) => debuffs[name]?[1] ?? 1;
      final speedMod = mod('AttackSpeed'),
          damageMod = mod('AttackDamage'),
          moveMod = mod('MoveSpeed');
      final stunned = t < stunEnd;
      if (stunned && fly) height = 0;
      if (!stunned && t >= enemyNext && t >= enemyEnd) {
        var ready = attacks.where((a) {
          final ai = a['ai'] as Map;
          return (cooldowns[a['id']] ?? 0) <= t &&
              _n(ai['MinDist']) <= distance &&
              distance <= _n(ai['MaxDist']);
        }).toList();
        if (ready.isNotEmpty) {
          final priority = ready.map((a) => _n(a['priority'])).reduce(math.max);
          ready = ready.where((a) => _n(a['priority']) == priority).toList();
          final a = ready[enemyIndex++ % ready.length];
          activeEnemy = a;
          enemyHits
            ..clear()
            ..addAll((a['hit'] as List).map((v) => t + _n(v) / speedMod));
          enemyEnd = t + _n(a['seconds']) / speedMod;
          enemyNext =
              math.max(enemyEnd, t + _n(a['cooldown'])) +
              math.max(0, _n(ai['TokenCooldown']));
          cooldowns[a['id'] as String] = t + _n(a['cooldown']);
        } else {
          enemyNext = t + dt;
        }
      }
      final j = index % events.length;
      final event = events[j];
      final reach = _n(event[2]);
      final ranged = plan['ranged'] == true;
      final goal = ranged ? 450.0 : math.max(50.0, reach * .65);
      if (!stunned) {
        if (activeEnemy != null && t < enemyEnd) {
          final eai = activeEnemy!['ai'] as Map;
          final preferred = _n(eai['PreferredDistPostLunge']);
          distance = _approach(
            distance,
            math.max(30, preferred != 0 ? preferred : _n(eai['MinDist'])),
            speed * moveMod * dt,
          );
          if (fly) {
            height = _approach(height, _n(eai['PreferredHeight']), speed * dt);
          }
        } else {
          if (fly) {
            height = _approach(
              height,
              _n(ai['PreferredMinimumHeight'], 100) * 1.36,
              speed * dt,
            );
          }
          final ready = attacks
              .where((a) => (cooldowns[a['id']] ?? 0) <= t)
              .toList();
          bool inRange(Map a) =>
              _n((a['ai'] as Map)['MinDist']) <= distance &&
              distance <= _n((a['ai'] as Map)['MaxDist']);
          if (ready.isNotEmpty && !ready.any(inRange)) {
            double gap(Map a) {
              final v = a['ai'] as Map;
              return (distance -
                      math.max(
                        _n(v['MinDist']),
                        math.min(distance, _n(v['MaxDist'])),
                      ))
                  .abs();
            }

            final best =
                ready.reduce((a, b) => gap(a) <= gap(b) ? a : b)['ai'] as Map;
            final lo = _n(best['MinDist']), hi = _n(best['MaxDist']);
            final preferred = math.max(
              lo,
              math.min(hi, _n(best['PreferredMaxDist'], hi)),
            );
            final destination = distance > hi
                ? preferred
                : math.max(lo, math.min(hi, lo + 10));
            distance = _approach(distance, destination, speed * moveMod * dt);
          } else if (ai['bNeverFlee'] != true &&
              (fly || ai['bAllowStrafe'] == true)) {
            distance = math.min(1100, distance + speed * .18 * moveMod * dt);
          }
        }
      }
      distance = _approach(distance, goal, playerSpeed * dt);
      if (activeEnemy != null && !stunned) {
        while (enemyHits.isNotEmpty && enemyHits.first <= t + eps) {
          enemyHits.removeAt(0);
          final a = activeEnemy!;
          if (!((a['projectile'] == true && distance <= 1200) ||
              math.sqrt(distance * distance + height * height) <=
                  _n(a['range']))) {
            continue;
          }
          attempts++;
          final canBlock =
              plan['block'] == true &&
              a['blockable'] == true &&
              !(plan['cannotBlockAttacking'] == true &&
                  (t - nextPlayer).abs() < .25);
          if (canBlock && attempts % 3 == 0) {
            if (distance <= _n(constants['parryRange'])) {
              addStun(
                _n(constants['parryStun']) +
                    (fly && target['immuneFlyingStun'] != true
                        ? _n(constants['flyingStun'])
                        : 0),
                t,
              );
              if (activeEnemy == null) break;
            }
          } else {
            var val = _n(a['damage']) * enemyDamage * damageMod;
            if (canBlock) val *= _n(plan['blockMultiplier'], 1);
            php -= math.min(php, math.max(0, val));
            if (php <= eps) break;
          }
        }
        if (t >= enemyEnd) activeEnemy = null;
      }
      if (php <= eps) break;
      if (t + eps >= nextPlayer) {
        final jump = fly
            ? math.pow(_n(player['JumpZVelocity']), 2) / (2 * 980)
            : 0;
        final dist = math.sqrt(
          distance * distance + math.pow(math.max(0, height - jump), 2),
        );
        final legal = ranged ? distance <= 1100 : dist <= reach && reach > 0;
        if (legal) {
          final val =
              _n(event[1]) *
              factor *
              damageFactors[j] /
              (1 + baseCrit * (critMultiplier - 1)) *
              (1 + (crit + .01) * (critMultiplier * (1 + critExtra) - 1));
          final crossbow = (plan['weapon'] as String).startsWith('CrossBow');
          final dealt = math.min(
            hp,
            math.max(
              0,
              val *
                  (crossbow && t < roughUntil
                      ? _n(constants['crossbowMultiplier'])
                      : 1),
            ),
          );
          hp -= dealt;
          final heal = math.min(100 - php, (heals[j] ?? 0) * dealt);
          php += heal;
          if (hp > eps) {
            for (final extra in (plan['extra'] as List)[j] as List) {
              final x = extra as List;
              if (dist <= _n(x[3])) {
                final chance = math.min(1, _n(x[4]));
                hp -= math.min(hp, math.max(0, _n(x[1]) * chance));
                addStun(_n(x[2]) * chance, t);
              }
            }
          }
          addStun(_n(event[3]), t);
          critAcc += crit + .01;
          if (critAcc >= 1) {
            critAcc -= 1;
            for (final raw in plan['critDaze'] as List) {
              final x = raw as List;
              if (x[0] == j && _n(x[4]) == 1) {
                debuffs[x[1] as String] = [t + _n(x[3]), _n(x[2])];
              }
            }
          }
          for (final raw in event[5] as List) {
            final dot = raw as List;
            final key = dot[0] as String, old = activeDots[key];
            if (old != null && old[1] >= t && old[0] >= _n(dot[1])) {
              old[1] = t + math.max(old[4], _n(dot[2]));
            } else {
              activeDots[key] = [
                _n(dot[1]),
                t + _n(dot[2]),
                t + _n(dot[3]),
                _n(dot[3]),
                _n(dot[2]),
              ];
            }
          }
          for (final raw in event[6] as List) {
            final d = raw as List;
            if (d[0] == 'Stun') {
              addStun(_n(d[1]), t);
            } else {
              debuffs[d[0] as String] = [t + _n(d[2]), _n(d[1])];
            }
          }
        }
        if ((plan['weapon'] as String).startsWith('CrossBow')) {
          roughUntil = t + _n(constants['crossbowDuration']);
        }
        index++;
        nextPlayer =
            (index ~/ events.length) * cycle +
            _n(events[index % events.length][0]) / attackSpeed;
      }
    }
    return hp <= eps && php > 0 ? lastTime : null;
  }
}
