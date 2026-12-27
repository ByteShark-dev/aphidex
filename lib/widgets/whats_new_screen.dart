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
          "What's new · ${currentWhatsNew.displayVersion}",
          'Novedades · ${currentWhatsNew.displayVersion}',
          'Что нового · ${currentWhatsNew.displayVersion}',
          'Novidades · ${currentWhatsNew.displayVersion}',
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
              for (final edition in editions) ...[
                Text(
                  edition.displayVersion,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                for (final highlight in text.highlightsFor(edition.version))
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('• $highlight'),
                  ),
                if (text.fixesFor(edition.version).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      uiText(
                        lang,
                        'Corrections',
                        'Correcciones',
                        'Исправления',
                        'Correções',
                      ),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                if (text.fixesFor(edition.version).isNotEmpty)
                  Text('• ${text.fixesFor(edition.version)}'),
                const SizedBox(height: 16),
              ],
              const SizedBox(height: 8),
              Text(text.closing),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => SupportHelp.open(context),
                child: Text(
                  uiText(
                    lang,
                    'Want to contribute to Aphidex? Visit technical help',
                    '¿Quieres contribuir a Aphidex? Visita la ayuda técnica',
                    'Хотите помочь Aphidex? Откройте техническую помощь',
                    'Quer contribuir com o Aphidex? Visite a ajuda técnica',
                  ),
                ),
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
