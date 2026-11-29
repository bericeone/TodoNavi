import 'package:flutter/widgets.dart';

import '../../l10n/app_locale.dart';

/// The in-app TodoNavi brand mark.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 28});

  static const asset = 'assets/todonavi_brand_mark.png';

  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    asset,
    width: size,
    height: size,
    filterQuality: FilterQuality.high,
    semanticLabel: tr('TodoNavi logo', 'TodoNavi 标志'),
  );
}
