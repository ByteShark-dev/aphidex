import 'package:flutter/material.dart';

import '../i18n/app_localizations.dart';

class CatalogSearchField extends StatefulWidget {
  const CatalogSearchField({super.key, required this.onChanged});
  final ValueChanged<String> onChanged;

  @override
  State<CatalogSearchField> createState() => _CatalogSearchFieldState();
}

class _CatalogSearchFieldState extends State<CatalogSearchField> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final hint = switch (l10n.languageCode) {
      'es' => 'Buscar equipo',
      'ru' => 'Поиск снаряжения',
      'pt' || 'pt-BR' => 'Buscar equipamento',
      _ => 'Search equipment',
    };
    return TextField(
      controller: _controller,
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: const Icon(Icons.search),
        suffixIcon: _controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: l10n.clearSearchAction,
                onPressed: () {
                  _controller.clear();
                  widget.onChanged('');
                  setState(() {});
                },
                icon: const Icon(Icons.clear),
              ),
        border: const OutlineInputBorder(),
      ),
      onChanged: (value) {
        widget.onChanged(value);
        setState(() {});
      },
    );
  }
}
