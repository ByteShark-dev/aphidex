import 'package:flutter/material.dart';

import '../i18n/pt_br_overlay.dart';
import '../i18n/ui_text.dart';
import '../services/weapon_simulation_recommendations.dart';

String combatText(String language, String en, String es, String ru) =>
    PtBrOverlay.surfacePresentation(
      'lib/widgets/combat_information.dart',
      language,
      en,
      switch (language) {
        'es' => es,
        'ru' => ru,
        _ => en,
      },
    );

/// La vista usa los perfiles V2 existentes y no ejecuta el recomendador.
class CombatInformationSection extends StatefulWidget {
  const CombatInformationSection({
    super.key,
    this.game = 'g2',
    this.profileId,
    this.profileLabel,
    this.showHeading = true,
  });
  final bool showHeading;
  final String game;
  final String? profileId;
  final String? profileLabel;

  @override
  State<CombatInformationSection> createState() =>
      _CombatInformationSectionState();
}

class _CombatInformationSectionState extends State<CombatInformationSection> {
  late String game = widget.game;
  late String profile = widget.profileId ?? _examples[game]!.first;

  static const _examples = {
    'g1': ['g1_mosquito', 'g1_termite_soldier'],
    'g2': ['g2_tiger_mosquito', 'g2_termite_soldier'],
  };

  String get language => Localizations.localeOf(context).languageCode;
  String t(String en, String es, String ru) => combatText(language, en, es, ru);

  String exampleName(String id) => switch (id) {
    'g1_mosquito' => t('Mosquito', 'Mosquito', 'Комар'),
    'g2_tiger_mosquito' => t(
      'Tiger mosquito',
      'Mosquito tigre',
      'Тигровый комар',
    ),
    'g1_termite_soldier' || 'g2_termite_soldier' => t(
      'Termite soldier',
      'Termita soldado',
      'Термит-солдат',
    ),
    _ => id == widget.profileId ? widget.profileLabel ?? id : id,
  };

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (widget.showHeading)
        Text(
          t('Combat information', 'Información de combate', 'Информация о бое'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        children: [
          for (final option in ['g2', 'g1'])
            ChoiceChip(
              label: Text(option == 'g1' ? 'Grounded 1' : 'Grounded 2'),
              selected: game == option,
              onSelected: (_) => setState(() {
                game = option;
                profile = _examples[game]!.first;
              }),
            ),
        ],
      ),
      const SizedBox(height: 12),
      _topic(
        t(
          'Block and perfect block',
          'Bloqueo y bloqueo perfecto',
          'Блок и идеальный блок',
        ),
        t(
          'A normal block can reduce damage from a blockable attack. A timely perfect block can prevent that damage and add stun. Unblockable attacks remain a risk.',
          'Un bloqueo normal puede reducir el daño de un ataque bloqueable. Un bloqueo perfecto a tiempo puede evitar ese daño y aportar aturdimiento. Los ataques imbloqueables siguen siendo un riesgo.',
          'Обычный блок может уменьшить урон блокируемой атаки. Своевременный идеальный блок может предотвратить этот урон и добавить оглушение. Неблокируемые атаки остаются опасными.',
        ),
      ),
      _topic(
        t(
          'Stun and recovery',
          'Aturdimiento y recuperación',
          'Оглушение и восстановление',
        ),
        t(
          'Eligible hits and parries can accumulate stun. It can decay between hits. Reaching the threshold can stun the creature for a duration, followed by a cooldown before another stun. This is separate from damage and poise. The meter is a conceptual explanation, not a universal visible HUD bar.',
          'Los golpes y bloqueos perfectos aplicables pueden acumular aturdimiento. La acumulación puede decaer entre golpes. Alcanzar el umbral puede aturdir durante un tiempo, seguido de un enfriamiento. Es distinto del daño y del equilibrio (poise). El medidor es una explicación conceptual y no una barra HUD visible universal.',
          'Подходящие попадания и идеальные блоки могут накапливать оглушение. Между попаданиями оно может убывать. При достижении порога существо может быть оглушено на некоторое время, затем действует перезарядка. Это отдельно от урона и стойкости (poise). Схема накопления не означает наличия общей полосы в интерфейсе игры.',
        ),
      ),
      _topic(
        t('Airborne knockdown', 'Derribo aéreo', 'Сбивание в воздухе'),
        t(
          'A parry can contribute to an airborne knockdown when the creature and its current state allow it. A flying creature may resist or require more buildup. Landing, vulnerability and recovery are separate windows.',
          'Un bloqueo perfecto puede contribuir al derribo aéreo si la criatura y su estado lo permiten. Un volador puede resistir o necesitar más acumulación. Aterrizaje, vulnerabilidad y recuperación son ventanas distintas.',
          'Идеальный блок может способствовать сбиванию в воздухе, если это допускают существо и его состояние. Летающее существо может сопротивляться или требовать большего накопления. Посадка, уязвимость и восстановление различаются.',
        ),
      ),
      _topic(
        t('Enemy guard', 'Guardia enemiga', 'Защита противника'),
        t(
          'A charged attack may break a guard when that interaction is supported. The opportunity depends on the enemy guard window and its cooldown. Check the specific profile and attack; a charged attack is not a guaranteed guard break.',
          'Un ataque cargado puede romper la guardia cuando la interacción está respaldada. La oportunidad depende de la ventana de guardia y su enfriamiento. Consulta el perfil y el ataque concretos.',
          'Заряженная атака может пробить защиту, если это взаимодействие поддерживается. Возможность зависит от окна защиты и её перезарядки. Проверяйте конкретный профиль и атаку.',
        ),
      ),
      Text(
        game == 'g1'
            ? uiText(
                language,
                'Individual stun profiles are available. Guard timing is unconfirmed.',
                'Hay perfiles individuales de aturdimiento. Los tiempos de guardia no están confirmados.',
                'Доступны отдельные профили оглушения. Время защиты не подтверждено.',
                'Há perfis individuais de atordoamento. Os tempos de guarda não estão confirmados.',
              )
            : uiText(
                language,
                'Poise and guard are shown separately when available. Guard windows vary by creature.',
                'El equilibrio y la guardia se muestran por separado cuando hay datos. Las ventanas de guardia varían por criatura.',
                'Стойкость и защита показаны отдельно при наличии данных. Окна защиты зависят от существа.',
                'Equilíbrio e guarda são mostrados separadamente quando disponíveis. As janelas de guarda variam por criatura.',
              ),
      ),
      const SizedBox(height: 8),
      Text(
        t(
          'Static profile examples',
          'Ejemplos de perfiles estáticos',
          'Примеры статических профилей',
        ),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      Wrap(
        spacing: 8,
        children: [
          if (!_examples[game]!.contains(profile))
            ChoiceChip(label: Text(exampleName(profile)), selected: true),
          for (final id in _examples[game]!)
            ChoiceChip(
              label: Text(exampleName(id)),
              selected: profile == id,
              onSelected: (_) => setState(() => profile = id),
            ),
        ],
      ),
      CombatProfileExample(
        key: ValueKey('$game:$profile'),
        game: game,
        id: profile,
      ),
    ],
  );

  Widget _topic(String title, String description) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        Text(description),
      ],
    ),
  );
}

class CombatProfileExample extends StatelessWidget {
  const CombatProfileExample({
    super.key,
    required this.game,
    required this.id,
    this.includeStun = true,
    this.medium,
  });
  final String game;
  final String id;
  final bool includeStun;
  final String? medium;

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: _combatProfile(game, id, medium),
    builder: (context, snapshot) {
      if (snapshot.hasError) return const SizedBox.shrink();
      if (!snapshot.hasData) return const SizedBox.shrink();
      final profile = snapshot.data!;
      if (profile['contextRequired'] == true) {
        return Column(
          children: [
            for (final m in (profile['availableMedia'] as List).cast<String>())
              CombatProfileExample(
                game: game,
                id: id,
                medium: m,
                includeStun: includeStun,
                key: ValueKey(m),
              ),
          ],
        );
      }
      final rx = profile['reaction'] as Map? ?? const {};
      final stunAvailable = includeStun && profile['stunImmune'] != true;
      final hasPoise =
          game == 'g2' &&
          (rx['MaxPoise'] != null || rx['PoiseDecayRate'] != null);
      final hasGuard =
          (profile['guardDuration'] as num? ?? 0) > 0 ||
          (profile['guardCooldown'] as num? ?? 0) > 0;
      if (!hasPoise &&
          !hasGuard &&
          (!stunAvailable || rx['StunDecayRate'] == null)) {
        return const SizedBox.shrink();
      }
      final language = Localizations.localeOf(context).languageCode;
      String n(Object? value) => value is num && value == value.roundToDouble()
          ? value.toInt().toString()
          : value.toString();
      final guardDuration = profile['guardDuration'] as num?;
      final guardCooldown = profile['guardCooldown'] as num?;
      String full(String en, String es, String ru, String pt) =>
          uiText(language, en, es, ru, pt);
      return Card(
        child: ExpansionTile(
          title: Text(
            medium != null
                ? switch (medium) {
                    'surface' => full(
                      'Surface combat',
                      'Combate en superficie',
                      'Бой на поверхности',
                      'Combate na superfície',
                    ),
                    'underwater' => full(
                      'Underwater combat',
                      'Combate bajo el agua',
                      'Подводный бой',
                      'Combate debaixo d’água',
                    ),
                    _ => full(
                      'Combat environment',
                      'Entorno de combate',
                      'Среда боя',
                      'Ambiente de combate',
                    ),
                  }
                : full(
                    'Advanced combat details',
                    'Detalles avanzados de combate',
                    'Подробности боя',
                    'Detalhes avançados de combate',
                  ),
          ),
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    full(
                      'Static profile values. Actual combat may vary.',
                      'Valores del perfil estático. El combate real puede variar.',
                      'Статические значения профиля. Реальный бой может отличаться.',
                      'Valores do perfil estático. O combate real pode variar.',
                    ),
                  ),
                  if (stunAvailable && rx['MaxStunValue'] != null)
                    Text(
                      '${full('Stun threshold', 'Umbral de aturdimiento', 'Порог оглушения', 'Limiar de atordoamento')} · ${n(rx['MaxStunValue'])}',
                    ),
                  if (stunAvailable && rx['StunDecayRate'] != null)
                    Text(
                      '${full('Stun decay', 'Pérdida de aturdimiento', 'Спад оглушения', 'Decaimento de atordoamento')} · ${n(rx['StunDecayRate'])}',
                    ),
                  if (stunAvailable && rx['StunDuration'] != null)
                    Text(
                      '${full('Stun duration', 'Duración del aturdimiento', 'Длительность оглушения', 'Duração do atordoamento')} · ${n(rx['StunDuration'])} s',
                    ),
                  if (stunAvailable && rx['StunCooldown'] != null)
                    Text(
                      '${full('Stun cooldown', 'Enfriamiento de aturdimiento', 'Перезарядка оглушения', 'Recarga de atordoamento')} · ${n(rx['StunCooldown'])} s',
                    ),
                  if (game == 'g2' && rx['MaxPoise'] != null)
                    Text(
                      '${full('Poise threshold', 'Umbral de equilibrio', 'Порог стойкости', 'Limiar de equilíbrio')} · ${n(rx['MaxPoise'])}',
                    ),
                  if (game == 'g2' && rx['PoiseDecayRate'] != null)
                    Text(
                      '${full('Poise decay', 'Pérdida de equilibrio', 'Спад стойкости', 'Decaimento de equilíbrio')} · ${n(rx['PoiseDecayRate'])}',
                    ),
                  if (guardDuration != null && guardDuration > 0)
                    Text(
                      '${full('Guard duration', 'Duración de guardia', 'Длительность защиты', 'Duração da guarda')} · ${n(guardDuration)} s',
                    ),
                  if (guardCooldown != null && guardCooldown > 0)
                    Text(
                      '${full('Guard cooldown', 'Enfriamiento de guardia', 'Перезарядка защиты', 'Recarga da guarda')} · ${n(guardCooldown)} s',
                    ),
                  if (rx['bOnlyStunWhileFlying'] == true)
                    Text(
                      full(
                        'Stun requires flight',
                        'El aturdimiento requiere vuelo',
                        'Оглушение возможно только в полёте',
                        'O atordoamento exige voo',
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

class CombatInformationScreen extends StatelessWidget {
  const CombatInformationScreen({
    super.key,
    required this.game,
    required this.profileId,
    this.profileLabel,
  });
  final String game;
  final String profileId;
  final String? profileLabel;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        combatText(
          Localizations.localeOf(context).languageCode,
          'Combat information',
          'Información de combate',
          'Информация о бое',
        ),
      ),
    ),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: CombatInformationSection(
        game: game,
        profileId: profileId,
        profileLabel: profileLabel,
        showHeading: false,
      ),
    ),
  );
}

// La caché conserva solo los campos de presentación de cada perfil.
final _combatProfiles = <String, Future<Map<String, dynamic>>>{};
Future<Map<String, dynamic>> _combatProfile(
  String game,
  String id, [
  String? medium,
]) => _combatProfiles.putIfAbsent('$game:$id:${medium ?? ''}', () async {
  final data = await WeaponSimulationRepository.encounter(game, id, medium);
  return {
    for (final key in [
      'contextRequired',
      'availableMedia',
      'reaction',
      'constants',
      'guardDuration',
      'guardCooldown',
      'stunImmune',
      'fly',
      'immuneFlyingStun',
    ])
      key: data[key],
  };
});

class CombatProfileLink extends StatelessWidget {
  const CombatProfileLink({
    super.key,
    required this.game,
    required this.id,
    required this.label,
  });
  final String game;
  final String id;
  final String label;

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: WeaponSimulationRepository.coverage(),
    builder: (context, snapshot) {
      final coverage = snapshot.data?[game] as Map?;
      final models = coverage?['models'] as List?;
      final contexts = coverage?['contexts'] as Map?;
      if (models == null ||
          !models.contains(id) ||
          contexts?.containsKey(id) == true) {
        return const SizedBox.shrink();
      }
      return TextButton.icon(
        icon: const Icon(Icons.info_outline),
        label: Text(
          uiText(
            Localizations.localeOf(context).languageCode,
            'Combat profile',
            'Perfil de combate',
            'Боевой профиль',
            'Perfil de combate',
          ),
        ),
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => CombatInformationScreen(
              game: game,
              profileId: id,
              profileLabel: label,
            ),
          ),
        ),
      );
    },
  );
}
