import 'package:flutter/material.dart';

/// Nembo ya duka kwa ajili ya risiti: picha HALISI ya nembo (ile ya bango la
/// duka — `assets/brand/logo_duka.jpg`), si kisanduku cha mchoro. Urefu
/// unadhibitiwa na [height]; upana huja wenyewe kwa uwiano wa picha.
class BrandMark extends StatelessWidget {
  final double height;

  /// Jina la duka kwa wasomaji wa skrini.
  final String? semanticLabel;

  const BrandMark({super.key, this.height = 62, this.semanticLabel});

  @override
  Widget build(BuildContext context) => Image.asset(
        'assets/brand/logo_duka.jpg',
        height: height,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        semanticLabel: semanticLabel,
      );
}
