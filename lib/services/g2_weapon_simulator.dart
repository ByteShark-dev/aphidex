import 'dart:math' as math;

typedef G2Map = Map<String, dynamic>;
double _n(Object? x, [double fallback = 0]) =>
    x is num ? x.toDouble() : fallback;
double _clamp(double x, double lo, double hi) => math.max(lo, math.min(hi, x));
double _approach(double x, double goal, double a) =>
    x + _clamp(goal - x, -a * .05, a * .05);
double _interp(List keys, double x) {
  if (keys.isEmpty) return 0;
  var prev = keys.first as List;
  if (x <= _n(prev[0])) return _n(prev[1]);
  for (final raw in keys.skip(1)) {
    final next = raw as List;
    if (x <= _n(next[0])) {
      final span = _n(next[0]) - _n(prev[0]);
      return span == 0
          ? _n(next[1])
          : _n(prev[1]) +
                (_n(next[1]) - _n(prev[1])) * (x - _n(prev[0])) / span;
    }
    prev = next;
  }
  return _n(prev[1]);
}

/// Source-constrained V10.4 scenario. The scenario is hypothetical and does
/// not reproduce native AI, hurtboxes, animation notifies or RNG.
class G2WeaponSimulator {
  const G2WeaponSimulator(this.constants);
  final G2Map constants;

  double? simulate(
    G2Map p,
    G2Map plan, {
    required int level,
    required int tier,
    required double baseRate,
    required String tierRule,
    required String order,
    required String projectileScope,
    String scenario = 'balanced',
    G2Map? chargePlan,
  }) {
    const dt = .05, gravity = 980.0;
    final rules = switch (scenario) {
      'balanced' => (
        speed: .65,
        jump: true,
        parry: [1, 0, 1, 0],
        accuracy: [1, 1, 1, 0],
        guard: true,
        block: 0.0,
        breakPolicy: 'consumed',
        pressure: .15,
        global: 'product',
        stunBonus: 1.0,
      ),
      'novice' => (
        speed: .65,
        jump: false,
        parry: [0, 0, 1, 0],
        accuracy: [1, 0],
        guard: true,
        block: 0.0,
        breakPolicy: 'consumed',
        pressure: .15,
        global: 'product',
        stunBonus: 1.0,
      ),
      'global_strongest' => (
        speed: .65,
        jump: true,
        parry: [1, 0],
        accuracy: [1, 1, 1, 0],
        guard: true,
        block: 0.0,
        breakPolicy: 'consumed',
        pressure: .15,
        global: 'strongest',
        stunBonus: 1.0,
      ),
      'guard_pass' => (
        speed: .65,
        jump: true,
        parry: [1, 0],
        accuracy: [1, 1, 1, 0],
        guard: true,
        block: 0.0,
        breakPolicy: 'pass',
        pressure: .15,
        global: 'product',
        stunBonus: 1.0,
      ),
      'fast_target' => (
        speed: 1.0,
        jump: true,
        parry: [1, 0],
        accuracy: [1, 0],
        guard: true,
        block: .5,
        breakPolicy: 'none',
        pressure: .25,
        global: 'product',
        stunBonus: 1.0,
      ),
      _ => throw ArgumentError.value(scenario),
    };
    final tiers = plan['tiers'] as Map;
    if (level < 0 || level > 5 || !tiers.containsKey('$tier')) return null;
    var current = plan;
    final player = constants['player'] as Map, movement = p['movement'] as Map;
    final rx = p['reaction'] as Map,
        abilities = (p['abilities'] as List).cast<Map>();
    final config = p['statusConfig'] as Map,
        mitigation = p['mitigation'] as Map;
    final water = p['medium'] == 'underwater', fly = p['fly'] == true;
    final speed =
        _n(
          movement[fly
              ? 'MaxFlySpeed'
              : water
              ? 'MaxSwimSpeed'
              : 'MaxSprintSpeed'],
          _n(movement['MaxWalkSpeed']),
        ) *
        rules.speed;
    final acc = _n(movement['MaxAcceleration'], 3000);
    var ez = fly ? 100.0 : 0.0, pz = 0.0, evz = 0.0, pvz = 0.0;
    var ex = 150.0, px = 0.0, ey = 0.0, py = 0.0, ev = 0.0, pv = 0.0;
    var phase = 'retreat', phaseTime = 0.0, attackIndex = 0;
    var a = abilities.isEmpty ? null : abilities.first;
    final ready = <Object?, double>{};
    final wait = _clamp(_n(p['token'], 4), .5, 5);
    var takeoff = 0.0, wasStun = false, pathing = false;
    final initial = _n(p['hp']);
    var hp = initial,
        php = 100.0,
        stunMeter = 0.0,
        stunUntil = -1.0,
        stunReady = 0.0;
    var guardEnd = -1.0, guardReady = 0.0, pauseEnd = -1.0, shredEnd = -1.0;
    var infectEnd = -1.0,
        freezeLeft = 0.0,
        freezeDamage = 0.0,
        clock = 0,
        reload = 0;
    var blocks = 0, parries = 0, accuracy = 0;
    final kinds = ['venom', 'sizzle', 'woozy', 'tang', 'chill'];
    final meter = {for (final k in kinds) k: 0.0};
    final last = {for (final k in kinds) k: -9999.0};
    final statusPhase = {
      for (final k in ['venom', 'sizzle', 'woozy']) k: 0.0,
    };
    double resist(String k) => _n(mitigation[k], 1);
    void apply(String k, double amount, double now) {
      if (!meter.containsKey(k)) return;
      var v = amount * _n((config[k] as Map)['rate'], 1);
      final other = k == 'sizzle'
          ? 'chill'
          : k == 'chill'
          ? 'sizzle'
          : null;
      if (other != null) {
        final n = math.min(v, meter[other]!);
        meter[other] = meter[other]! - n;
        v -= n;
      }
      if (v > 0) {
        meter[k] = math.min(100, meter[k]! + v);
        last[k] = now;
      }
    }

    bool stagger(double amount, double now, bool airborne) {
      if (p['stunImmune'] == true ||
          now < stunUntil ||
          now < stunReady ||
          (rx['bOnlyStunWhileFlying'] == true && !airborne)) {
        return false;
      }
      stunMeter += math.max(0, amount);
      if (_n(rx['MaxStunValue']) <= 0 || stunMeter < _n(rx['MaxStunValue'])) {
        return false;
      }
      stunUntil = now + _n(rx['StunDuration']);
      stunReady = stunUntil + _n(rx['StunCooldown']);
      stunMeter = 0;
      return true;
    }

    Map? activeHazard;
    var hazardEnd = -1, hazardNext = -1;
    final gcd = _n(p['guardCooldown']), gdur = _n(p['guardDuration']);
    for (var frame = 0; frame < 1800; frame++) {
      final now = frame * dt;
      var stunned = now < stunUntil;
      if (guardEnd >= 0 && now >= guardEnd) {
        guardReady = guardEnd + gcd;
        guardEnd = -1;
      }
      final guarding = now < guardEnd;
      if (clock == 0) {
        current = chargePlan != null && guarding && rules.breakPolicy != 'none'
            ? chargePlan
            : plan;
      }
      final ranged = current['ranged'] == true;
      final events = current['events'] as Map,
          hitData = current['hits'] as List;
      final cycle = current['cycle'] as int;
      final hazard = current['hazard'] as Map?;
      final currentTiers = current['tiers'] as Map;
      final bonus = ranged && projectileScope == 'none'
          ? 0.0
          : _n((currentTiers['$tier'] as List)[tierRule == 'absolute' ? 0 : 1]);
      final factor =
          1 +
          math.min(level, 3) * baseRate +
          math.max(0, level - 3) * _n(current['bonusStep']);
      final pathActive = p['boss'] == true && now % 40 >= 15;
      final reach = _n(current['reach']);
      Map? contact;
      if (pathActive) {
        final path = p['path'] as List;
        final idx = math.min(path.length - 1, ((now % 40 - 15) / dt).round());
        final xyz = path[idx] as List;
        ex = _n(xyz[0]);
        ey = _n(xyz[1]);
        ez = _n(xyz[2]);
        pathing = true;
      } else if (pathing) {
        ex = px + 200;
        ey = py;
        ez = 0;
        pathing = false;
        phase = 'retreat';
        phaseTime = 0;
        ev = 0;
      } else if (stunned) {
        ev = 0;
        if (fly && ez > 0) {
          evz -= gravity * _n(movement['GravityScale'], 1) * dt;
          ez = math.max(0, ez + evz * dt);
          if (ez == 0) evz = 0;
        }
      } else if (wasStun && fly) {
        takeoff = now + .73333335;
        ez = 0;
        ev = 0;
        evz = 0;
      } else if (fly && now < takeoff) {
        ez = 0;
      } else if (guarding) {
        ev = 0;
      } else if (a != null) {
        final x = ex - px, ai = a['ai'] as Map;
        phaseTime += dt;
        final preferredFar = _n(ai['PreferredMaxDist']);
        final preferredNear = _n(ai['PreferredDistPostLunge']);
        final minDist = _n(ai['MinDist']);
        final far = math.max(
          100,
          preferredFar != 0
              ? preferredFar
              : (_n(ai['MaxDist']) != 0 ? _n(ai['MaxDist']) : 300),
        );
        final near = math.max(
          50,
          preferredNear != 0 ? preferredNear : (minDist != 0 ? minDist : 100),
        );
        if (phase == 'retreat' && (x.abs() >= far || phaseTime >= 10)) {
          phase = 'idle';
          phaseTime = 0;
        }
        if (phase == 'idle' && phaseTime >= wait) {
          phase = 'approach';
          phaseTime = 0;
          for (var j = 0; j < abilities.length; j++) {
            final idx = (attackIndex + j) % abilities.length,
                candidate = abilities[idx];
            if (now >= (ready[candidate['id']] ?? -1)) {
              a = candidate;
              attackIndex = (idx + 1) % abilities.length;
              break;
            }
          }
        }
        final current = a!;
        if (phase == 'approach' && (x.abs() <= near || phaseTime >= 10)) {
          phase = 'windup';
          phaseTime = 0;
        }
        if (phase == 'windup' && phaseTime >= .75) {
          if (math.sqrt(
                x * x + (ey - py) * (ey - py) + (ez - pz) * (ez - pz),
              ) <=
              math.max(
                near,
                _n(current['range'], _n(ai['MaxDist'], near.toDouble())),
              )) {
            contact = current;
          }
          ready[current['id']] = now + _n(current['cooldown']);
          phase = 'recover';
          phaseTime = 0;
        }
        if (phase == 'recover' &&
            phaseTime >=
                _clamp(
                  _n(current['duration'], 1.25) == 0
                      ? 1.25
                      : _n(current['duration'], 1.25),
                  .25,
                  5,
                )) {
          phase = 'retreat';
          phaseTime = 0;
        }
        final sign = x >= 0 ? 1 : -1;
        ev = _approach(
          ev,
          phase == 'retreat'
              ? speed * sign
              : phase == 'approach'
              ? -speed * sign
              : 0,
          acc == 0 ? 3000 : acc,
        );
        ex += ev * dt;
        if (fly) {
          final desired = phase == 'retreat' || phase == 'idle'
              ? 400.0
              : phase == 'windup' || phase == 'recover'
              ? 100.0
              : math.max(100, _n(ai['PreferredHeight']));
          ez += _clamp(desired - ez, -speed * dt, speed * dt);
        } else if (water) {
          ez += _clamp(
            (phase == 'retreat' || phase == 'idle' ? 100 : 0) - ez,
            -speed * dt,
            speed * dt,
          );
        }
      }
      wasStun = stunned;
      final gap = ex - px,
          dy = ey - py,
          horizontal = math.sqrt(gap * gap + dy * dy);
      final cap = _n(
        player[water
            ? 'MaxSwimSpeed'
            : current['mode'] == 'normal'
            ? 'MaxSprintSpeed'
            : 'MaxWalkSpeed'],
      );
      pv = _approach(
        pv,
        horizontal > _clamp(reach * .7, 50, 250) ? cap : 0,
        _n(player['MaxAcceleration']),
      );
      final step = math.min(horizontal, pv * dt);
      if (horizontal > 0) {
        px += step * gap / horizontal;
        py += step * dy / horizontal;
      }
      if (water) {
        pz += _clamp(ez - pz, -cap * dt, cap * dt);
      } else if (rules.jump) {
        if (pz <= 1e-9 &&
            ez > 0 &&
            math.sqrt(horizontal * horizontal + ez * ez) > reach &&
            horizontal < reach * 1.5) {
          pvz = _n(player['JumpZVelocity']);
        }
        if (pvz != 0 || pz != 0) {
          pz = math.max(0, pz + pvz * dt);
          pvz -= gravity * dt;
          if (pz <= 1e-9) pvz = 0;
        }
      }
      final dist = math.sqrt(
        (ex - px) * (ex - px) + (ey - py) * (ey - py) + (ez - pz) * (ez - pz),
      );
      final airborne = fly && !stunned && now >= takeoff && ez > 1e-9;
      if (pathActive) stunned = false;
      if (contact != null && !pathActive) {
        final type = (contact['damageType'] as String? ?? '').toLowerCase();
        final blockable =
            contact['ranged'] != true &&
            !['unblockable', 'true damage', 'truedamage'].any(type.contains);
        if (rules.parry.isNotEmpty &&
            plan['canBlock'] == true &&
            blockable &&
            !water) {
          final idx = blocks + parries;
          pauseEnd = now + .25;
          if (reload == 0 || !ranged) clock = 0;
          if (rules.parry[idx % rules.parry.length] == 1) {
            parries++;
            stunned =
                stagger(
                  _n(constants['parryStun']) +
                      (airborne ? _n(constants['flyingStun']) : 0),
                  now,
                  airborne,
                ) ||
                stunned;
            if (plan['weapon'] == 'SplinterCannon') {
              hp -= math.min(
                math.max(0, hp - (pathActive ? initial * .01 : 0)),
                30 * resist('stabbing'),
              );
            }
          } else {
            blocks++;
            php -= math.min(
              php,
              _n(contact['damage']) *
                  rules.pressure *
                  _n(plan['blockMultiplier'], 1) *
                  (now < infectEnd
                      ? _n(constants['infectionMultiplier'], 1)
                      : 1),
            );
          }
        } else {
          php -= math.min(
            php,
            _n(contact['damage']) *
                rules.pressure *
                (now < infectEnd ? _n(constants['infectionMultiplier'], 1) : 1),
          );
        }
        if (hp <= 1e-9) return now;
        if (php <= 1e-9) break;
      }
      void deal(double amount) {
        hp -= math.min(
          math.max(0, hp - (pathActive ? initial * .01 : 0)),
          math.max(0, amount),
        );
      }

      if (activeHazard != null && frame == hazardNext && frame < hazardEnd) {
        hazardNext += (activeHazard['interval'] as num).toInt();
        apply(activeHazard['kind'] as String, _n(activeHazard['amount']), now);
        if (_n(activeHazard['direct']) != 0) {
          deal(_n(activeHazard['direct']) * resist('venom'));
        }
      }
      if (hp <= 1e-9) return now;
      if (reload > 0) reload--;
      if (dist <= reach && now >= pauseEnd && reload == 0) {
        final scheduled = events['$clock'] as List? ?? const [];
        var selected = scheduled;
        if (scheduled.isNotEmpty && ranged) {
          if (events.length == 1) reload = math.max(1, cycle - clock);
          if (current['pellets'] is List) {
            final radius = _n(current['radius']) + 10;
            final count = (current['pellets'] as List).where((v) {
              final xy = v as List;
              return math.sqrt(
                    math.pow(dist * _n(xy[0]), 2) +
                        math.pow(dist * _n(xy[1]), 2),
                  ) <=
                  radius;
            }).length;
            selected = List.filled(count, 0);
          }
          if (airborne ||
              (!stunned && (phase == 'retreat' || phase == 'approach'))) {
            final ok = rules.accuracy[accuracy++ % rules.accuracy.length];
            if (ok == 0) selected = const [];
          }
        }
        for (final raw in selected) {
          final i = raw as int;
          if (dist > (ranged ? 1000 : _n((current['ranges'] as List)[i]))) {
            continue;
          }
          final h = hitData[i] as Map;
          final mask =
              (meter['sizzle']! >= 99.999 ? 1 : 0) |
              (freezeLeft > 0 ? 2 : 0) |
              (meter['tang']! >= 99.999 ? 4 : 0);
          final v =
              (h['variants'] as List)[mask * 2 + (hp >= initial - 1e-9 ? 1 : 0)]
                  as List;
          final base = _n(h['base']);
          var value =
              (order == 'tier_then_forge'
                  ? (base + bonus) * factor
                  : base * factor + bonus) *
              _n(v[0], 1);
          if (now < shredEnd && h['stabbing'] == true) value *= 1.1;
          value *= stunned ? rules.stunBonus : 1;
          final tang = _interp(
            (config['tang'] as Map)['keys'] as List,
            meter['tang']!,
          );
          if (now < guardEnd && !pathActive) {
            if (current['mode'] != 'normal' &&
                !ranged &&
                rules.breakPolicy != 'none') {
              guardEnd = -1;
              guardReady = now + gcd;
              value *= rules.breakPolicy == 'pass' ? 1 : 0;
            } else {
              value *= rules.block;
            }
          }
          final before = hp;
          deal(value * tang);
          final dealt = before - hp;
          if (hp <= 1e-9) break;
          if (dealt > 0) {
            php = math.min(100, php + dealt * _n(v[1]));
            if (freezeLeft > 0) {
              freezeDamage += dealt;
              final chill = config['chill'] as Map;
              if (freezeDamage >= _n(chill['threshold'])) {
                deal(_n(chill['shatter']) * resist('fresh'));
                freezeLeft = 0;
                freezeDamage = 0;
                meter['chill'] = 100 * _n(chill['exit_ratio']);
              }
            }
            for (final b in h['builds'] as List) {
              final x = b as List;
              apply(x[0] as String, _n(x[1]), now);
            }
            if (h['infection'] == true) {
              infectEnd = now + _n(constants['infectionDuration']);
            }
            if (_n(v[2]) > 0) shredEnd = now + _n(v[2]);
            for (final rawLink in v[3] as List) {
              final link = rawLink as List;
              deal(_n(link[0]) * tang);
              for (final rawB in link[1] as List) {
                final b = rawB as List;
                apply(b[0] as String, _n(b[1]), now);
              }
            }
            if (hazard != null && !(water && hazard['destroy_water'] == true)) {
              if (frame >= hazardEnd || activeHazard != hazard) {
                hazardNext = frame + (hazard['interval'] as num).toInt();
              }
              activeHazard = hazard;
              hazardEnd = math.max(
                hazardEnd,
                frame + (_clamp(_n(hazard['life']), 0, 2) * 20).round(),
              );
            }
            if (rules.guard &&
                gdur > 0 &&
                guardEnd < 0 &&
                now >= guardReady &&
                !stunned &&
                !pathActive) {
              guardEnd = now + gdur;
            }
            stunned =
                stagger(
                  _n(h['stun']) + (airborne ? _n(h['flyStun']) : 0),
                  now,
                  airborne,
                ) ||
                stunned;
          }
          if (hp <= 1e-9) break;
        }
        if (hp <= 1e-9) return now;
        clock = (clock + 1) % cycle;
      } else if (reload > 0 && ranged) {
        clock = (clock + 1) % cycle;
      }
      if (stunned && hp <= 1e-9) return now;
      if (now >= stunReady && now >= stunUntil) {
        stunMeter = math.max(0, stunMeter - _n(rx['StunDecayRate']) * dt);
      }
      final chill = config['chill'] as Map;
      if (meter['chill']! >= 99.999 && freezeLeft == 0) {
        freezeLeft = _n(chill['frozen_duration']);
        freezeDamage = 0;
      }
      if (freezeLeft > 0) {
        freezeLeft = math.max(0, freezeLeft - dt);
        if (freezeLeft == 0) {
          meter['chill'] = 100 * _n(chill['exit_ratio']);
          freezeDamage = 0;
        }
      }
      for (final k in kinds) {
        if (meter[k]! <= 0) {
          if (statusPhase.containsKey(k)) statusPhase[k] = 0;
          continue;
        }
        final c = config[k] as Map;
        if ((k != 'chill' || freezeLeft == 0) &&
            now - last[k]! >= _n(c['delay'])) {
          meter[k] = math.max(0, meter[k]! - _n(c['decay']) * dt);
        }
        if (statusPhase.containsKey(k)) {
          if (meter[k]! <= 0) {
            statusPhase[k] = 0;
            continue;
          }
          final period = _n(c[meter[k]! >= 99.999 ? 'fast' : 'tick']);
          if (period <= 0) continue;
          statusPhase[k] = statusPhase[k]! + dt / period;
          if (statusPhase[k]! >= 1) {
            statusPhase[k] = statusPhase[k]! - 1;
            deal(
              _interp(c['keys'] as List, meter[k]!) *
                  resist(
                    k == 'sizzle'
                        ? 'burning'
                        : k == 'woozy'
                        ? 'gas'
                        : 'venom',
                  ),
            );
            if (hp <= 1e-9) return now;
          }
        }
      }
    }
    return null;
  }
}
