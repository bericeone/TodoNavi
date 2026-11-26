import 'package:flutter/material.dart';

import '../../l10n/app_locale.dart';

class AboutViewButton extends StatelessWidget {
  const AboutViewButton({super.key, required this.description});

  final String description;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    style: MenuStyle(
      backgroundColor: WidgetStatePropertyAll(
        Theme.of(context).colorScheme.surfaceContainerHigh,
      ),
    ),
    menuChildren: [
      Padding(
        padding: const EdgeInsets.all(14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 280),
          child: Text(description),
        ),
      ),
    ],
    builder: (context, menu, child) => IconButton(
      key: const ValueKey('view-info-button'),
      tooltip: tr('About this view', '关于此视图'),
      style: IconButton.styleFrom(
        overlayColor: Theme.of(context).colorScheme.primary
            .withValues(alpha: 0.08),
      ),
      onPressed: () => menu.isOpen ? menu.close() : menu.open(),
      icon: const Icon(Icons.info_outline),
    ),
  );
}
