import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/local_storage.dart';
import '../i18n/ui_text.dart';
import 'support_connection.dart';

/// Prompts shown during this process session take precedence over help.
class PromptSession {
  static bool blockingPromptShown = false;
  static bool supportVisible = false;

  static void markBlockingPrompt() => blockingPromptShown = true;
}

class SupportHelp {
  static const repository = 'https://github.com/ByteShark-dev/aphidex';
  static const support = 'https://aphidex.byteshark.app/soporte/';

  static Future<bool> open(
    BuildContext context, {
    Future<bool> Function()? isOnline,
    Future<bool> Function(Uri)? openUrl,
  }) async {
    final lang = Localizations.localeOf(context).languageCode;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final online = isOnline != null
          ? await isOnline()
          : await supportConnectionAvailable();
      if (!online) {
        throw StateError('Network unavailable');
      }
      Future<bool> launch(String address) => openUrl != null
          ? openUrl(Uri.parse(address))
          : launchUrl(Uri.parse(address), mode: LaunchMode.externalApplication);
      try {
        if (await launch(support)) return true;
      } catch (_) {
        // Keep the repository available when the support page cannot open.
      }
      if (await launch(repository)) return true;
    } catch (_) {
      // The current screen remains available when the browser or network fails.
    }
    if (context.mounted) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            uiText(
              lang,
              'Could not open help. Check your connection and try again.',
              'No se pudo abrir la ayuda. Revisa tu conexión e inténtalo de nuevo.',
              'Не удалось открыть помощь. Проверьте подключение и повторите попытку.',
              'Não foi possível abrir a ajuda. Verifique a conexão e tente novamente.',
            ),
          ),
        ),
      );
    }
    return false;
  }
}

class SupportPromptController {
  static const threshold = 11;
  static const cooldown = Duration(hours: 24);
  static const countKey = 'technical_help_closes_v1';
  static const lastKey = 'technical_help_last_prompt_v1';
  static const neverKey = 'technical_help_never_v1';

  static bool eligible({
    required int count,
    required bool never,
    required bool blocked,
    required DateTime now,
    required DateTime? last,
  }) =>
      count >= threshold &&
      !never &&
      !blocked &&
      (last == null || now.difference(last) >= cooldown);

  static Future<void> recordClose() async {
    if (LocalStorage.getBool(neverKey)) return;
    final count = LocalStorage.getInt(countKey);
    await LocalStorage.setInt(countKey, count < threshold ? count + 1 : count);
  }

  static Future<void> maybeShow(BuildContext context) async {
    if (!context.mounted || ModalRoute.of(context)?.isCurrent != true) return;
    final now = DateTime.now();
    final last = LocalStorage.getInt(lastKey);
    if (!eligible(
      count: LocalStorage.getInt(countKey),
      never: LocalStorage.getBool(neverKey),
      blocked:
          PromptSession.blockingPromptShown || PromptSession.supportVisible,
      now: now,
      last: last == 0 ? null : DateTime.fromMillisecondsSinceEpoch(last),
    )) {
      return;
    }

    PromptSession.supportVisible = true;
    try {
      await LocalStorage.setInt(lastKey, now.millisecondsSinceEpoch);
      await LocalStorage.setInt(countKey, 0);
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          final lang = Localizations.localeOf(dialogContext).languageCode;
          String t(String en, String es, String ru, String pt) =>
              uiText(lang, en, es, ru, pt);
          return AlertDialog(
            scrollable: true,
            icon: const Icon(Icons.volunteer_activism_outlined),
            title: Text(
              t(
                'Are you enjoying the app?',
                '¿Te está gustando la app?',
                'Вам нравится приложение?',
                'Você está gostando do aplicativo?',
              ),
            ),
            content: Text(
              t(
                'This independent project keeps growing thanks to its community. Your ideas, suggestions and collaborations help us improve every day.',
                'Este es un proyecto independiente que sigue creciendo gracias a su comunidad. Tus ideas, sugerencias y colaboraciones nos ayudan a mejorar cada día.',
                'Этот независимый проект продолжает развиваться благодаря сообществу. Ваши идеи, предложения и участие помогают нам каждый день.',
                'Este é um projeto independente que continua crescendo graças à sua comunidade. Suas ideias, sugestões e colaborações nos ajudam a melhorar todos os dias.',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () async {
                  await LocalStorage.setBool(neverKey, true);
                  if (dialogContext.mounted) Navigator.of(dialogContext).pop();
                },
                child: Text(
                  t(
                    'Don’t show again',
                    'No mostrar más',
                    'Больше не показывать',
                    'Não mostrar novamente',
                  ),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(
                  t(
                    'Remind me later',
                    'Recuérdamelo después',
                    'Напомнить позже',
                    'Lembrar depois',
                  ),
                ),
              ),
              FilledButton(
                onPressed: () async {
                  final opened = await SupportHelp.open(dialogContext);
                  if (opened && dialogContext.mounted) {
                    Navigator.of(dialogContext).pop();
                  }
                },
                child: Text(t('Go', 'Ir', 'Перейти', 'Ir')),
              ),
            ],
          );
        },
      );
    } finally {
      PromptSession.supportVisible = false;
    }
  }
}
