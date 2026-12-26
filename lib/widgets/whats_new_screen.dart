import 'package:flutter/material.dart';

import '../data/whats_new.dart';
import '../controllers/support_prompt_controller.dart';
import '../i18n/ui_text.dart';

class WhatsNewDialog extends StatelessWidget {
  const WhatsNewDialog({super.key, required this.editions});
  final List<WhatsNewEdition> editions;

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    final text = WhatsNewText(lang);
    return AlertDialog(
      icon: const Icon(Icons.auto_awesome),
      title: Text(
        uiText(
          lang,
          "What's new · ${currentWhatsNew.version}",
          'Novedades · ${currentWhatsNew.version}',
          'Что нового · ${currentWhatsNew.version}',
          'Novidades · ${currentWhatsNew.version}',
        ),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                text.greeting,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(text.welcome),
              const SizedBox(height: 16),
              if (editions.any(
                (e) => text.highlightsFor(e.version).isNotEmpty,
              )) ...[
                Text(
                  uiText(lang, "What's new", 'Novedades', 'Новое', 'Novidades'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                for (final edition in editions)
                  for (final highlight in text.highlightsFor(edition.version))
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('• $highlight'),
                    ),
                const SizedBox(height: 16),
              ],
              Text(
                uiText(
                  lang,
                  'Corrections',
                  'Correcciones',
                  'Исправления',
                  'Correções',
                ),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              for (final edition in editions) ...[
                if (editions.length > 1)
                  Text(
                    edition.version,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                if (text.fixesFor(edition.version).isNotEmpty)
                  Text(text.fixesFor(edition.version)),
              ],
              const SizedBox(height: 8),
              Text(text.closing),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => SupportHelp.open(context),
                child: Text(uiText(lang, 'Want to contribute to Aphidex? Visit technical help',
                  '¿Quieres contribuir a Aphidex? Visita la ayuda técnica',
                  'Хотите помочь Aphidex? Откройте техническую помощь',
                  'Quer contribuir com o Aphidex? Visite a ajuda técnica')),
              ),
            ],
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            uiText(lang, 'Continue', 'Continuar', 'Продолжить', 'Continuar'),
          ),
        ),
      ],
    );
  }
}
