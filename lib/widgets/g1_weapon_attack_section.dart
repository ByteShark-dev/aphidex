import 'package:flutter/material.dart';

import '../data/equipment_presentation.dart';
import '../data/g1_weapon_details.dart';
import '../i18n/ui_text.dart';
import '../screens/effect_codex_screen.dart';
import 'native_item_label.dart';

class G1WeaponAttackSection extends StatelessWidget {
  const G1WeaponAttackSection({
    super.key,
    required this.id,
    required this.language,
  });
  final String id;
  final String language;

  String t(String en, String es, String ru, String pt) =>
      uiText(language, en, es, ru, pt);

  @override
  Widget build(BuildContext context) {
    final cached = G1WeaponDetails.cached;
    if (cached != null) return _build(cached);
    return FutureBuilder<G1WeaponDetails>(
      future: G1WeaponDetails.load(),
      builder: (context, snapshot) => _build(snapshot.data),
    );
  }

  Widget _build(G1WeaponDetails? details) {
    final profiles = details?.weapon(id)?['profiles'] as List?;
    if (profiles == null || profiles.isEmpty) return const SizedBox.shrink();
    return ExpansionTile(
      title: Text(
        t(
          'Attack profiles',
          'Perfiles de ataque',
          'Профили атаки',
          'Perfis de ataque',
        ),
      ),
      children: [
        for (final (index, raw) in profiles.indexed)
          _Profile(
            profile: (raw as Map).cast<String, dynamic>(),
            ordinal: index + 1,
            language: language,
          ),
      ],
    );
  }
}

class _Profile extends StatelessWidget {
  const _Profile({
    required this.profile,
    required this.ordinal,
    required this.language,
  });
  final Map<String, dynamic> profile;
  final int ordinal;
  final String language;

  String t(String en, String es, String ru, String pt) =>
      uiText(language, en, es, ru, pt);
  String number(num n) =>
      n == n.roundToDouble() ? '${n.round()}' : n.toString();

  String damageType(String type) => type
      .split('_')
      .map(
        (part) => part == 'mining'
            ? t('Mining', 'Excavación', 'Добыча', 'Mineração')
            : EquipmentPresentation.effectLabel(part, language),
      )
      .join(' / ');

  @override
  Widget build(BuildContext context) {
    final ammo = profile['ammoId'] as String?;
    final normal = (profile['normal'] as Map).cast<String, dynamic>();
    final charged = (profile['charged'] as Map).cast<String, dynamic>();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (ammo != null)
              NativeItemLabel(
                game: 'g1',
                language: language,
                itemId: ammo,
                fallback: t(
                  'Ammunition name unavailable',
                  'Nombre de munición no disponible',
                  'Название боеприпаса недоступно',
                  'Nome da munição indisponível',
                ),
              )
            else
              Text(
                '${t('Combo step', 'Golpe del combo', 'Удар серии', 'Golpe da sequência')} $ordinal',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            for (final (label, state) in [
              (t('Normal', 'Normal', 'Обычный', 'Normal'), normal),
              if (charged.isNotEmpty && charged['damage'] != null)
                (t('Charged', 'Cargado', 'Заряженный', 'Carregado'), charged),
            ]) ...[
              const SizedBox(height: 6),
              Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  if (state['damage'] is num)
                    Text(
                      '${t('Damage', 'Daño', 'Урон', 'Dano')} · ${number(state['damage'] as num)}',
                    ),
                  if (state['stun'] is num)
                    Text(
                      '${t('Stun', 'Aturdimiento', 'Оглушение', 'Atordoamento')} · ${number(state['stun'] as num)}',
                    ),
                  if (state['type'] is String)
                    Text(damageType(state['type'] as String)),
                ],
              ),
            ],
            if (profile['stamina'] is num)
              Text(
                '${t('Stamina', 'Aguante', 'Выносливость', 'Vigor')} · ${number(profile['stamina'] as num)}',
              ),
            if (profile['chargeTime'] is num)
              Text(
                '${t('Charge time', 'Tiempo de carga', 'Время заряда', 'Tempo de carga')} · ${number(profile['chargeTime'] as num)} s',
              ),
            for (final effect
                in (profile['effects'] as List? ?? const []).cast<String>())
              ActionChip(
                label: Text(
                  EquipmentPresentation.effectLabel(effect, language),
                ),
                onPressed: () => showEffectInfoSheet(
                  context,
                  effectId: effect,
                  initialGame: 'g1',
                ),
              ),
          ],
        ),
      ),
    );
  }
}
