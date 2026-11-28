import 'package:flutter/material.dart';

import '../../l10n/app_locale.dart';
import '../../theme/onetake_theme.dart';
import 'liquid_glass.dart';
import 'liquid_glass_menu.dart';

class AboutViewButton extends StatelessWidget {
  const AboutViewButton({super.key, required this.description});

  final String description;

  @override
  Widget build(BuildContext context) {
    final ot = OnetakeTheme.of(context);
    return LiquidGlassPopoverButton(
      minWidth: 220,
      maxWidth: 300,
      preferRightAlign: true,
      popoverBuilder: (context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 268),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1.5),
                child: Icon(Icons.info_outline, size: 17, color: ot.accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  description,
                  style: TextStyle(fontSize: 13, height: 1.45, color: ot.ink),
                ),
              ),
            ],
          ),
        ),
      ),
      triggerBuilder: (context, isOpen, toggle) => LiquidGlassIconButton(
        key: const ValueKey('view-info-button'),
        tooltip: tr('About this view', '关于此视图'),
        active: isOpen,
        size: 36,
        onPressed: toggle,
        icon: const Icon(Icons.info_outline),
      ),
    );
  }
}
