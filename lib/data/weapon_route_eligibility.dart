import '../i18n/ui_text.dart';
import '../services/weapon_recommendations_v2.dart';

/// Compatibility is separate from practical acquisition and naming evidence.
/// The original options and simulation models remain available unchanged.
enum G2AmmoEvidenceGap {
  noKnownAcquisitionOrLabel,
  nativeRecipeWithoutCatalogLabel,
}

const g2AmmoEvidenceGaps = <String, G2AmmoEvidenceGap>{
  'ArrowBomb': G2AmmoEvidenceGap.noKnownAcquisitionOrLabel,
  'ArrowSalt': G2AmmoEvidenceGap.noKnownAcquisitionOrLabel,
  'ArrowSplinterPoison': G2AmmoEvidenceGap.noKnownAcquisitionOrLabel,
  'ArrowLips': G2AmmoEvidenceGap.nativeRecipeWithoutCatalogLabel,
  'GreatArrowLips': G2AmmoEvidenceGap.nativeRecipeWithoutCatalogLabel,
};

bool isPracticalWeaponRoute(String game, String ammo) =>
    game != 'g2' || !g2AmmoEvidenceGaps.containsKey(ammo);

final _practicalOptions = Expando<WeaponOptions>('practical weapon routes');

/// A selection-only projection. IDs, ordering and all source data are retained
/// in the original options for source inspection and saved configurations.
WeaponOptions practicalWeaponOptions(WeaponOptions source) {
  if (source.game != 'g2') return source;
  return _practicalOptions[source] ??= WeaponOptions(
    source.game,
    {
      for (final w in source.weaponList)
        w.id: WeaponOption({
          ...w.data,
          'routes_by_medium': {
            for (final entry in (w.data['routes_by_medium'] as Map).entries)
              entry.key: [
                for (final route in entry.value as List)
                  if (isPracticalWeaponRoute(
                    source.game,
                    (route as Map)['ammo'] as String,
                  ))
                    route,
              ],
          },
        }),
    },
    source.rolls,
    source.modeledRolls,
    source.ammoTiers,
    source.encounterIds,
  );
}

String g2PracticalAmmoNotice(String language) => uiText(
  language,
  'Some G2 ammunition routes lack a corroborated catalog label or acquisition evidence and are excluded from practical recommendations. In-game availability remains unknown.',
  'Algunas rutas de munición G2 carecen de nombre de catálogo corroborado o evidencia de obtención y se excluyen de las recomendaciones prácticas. Su disponibilidad en el juego sigue sin conocerse.',
  'У некоторых маршрутов боеприпасов G2 нет подтверждённого названия в каталоге или данных о получении, поэтому они исключены из практических рекомендаций. Доступность в игре неизвестна.',
  'Algumas rotas de munição G2 não têm nome de catálogo corroborado ou evidência de obtenção e ficam fora das recomendações práticas. A disponibilidade no jogo continua desconhecida.',
);
