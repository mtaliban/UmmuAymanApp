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
        // Picha ikikosa (mf. build isiyo na asset hii), jina la duka linaonekana
        // badala ya nafasi tupu — kichwa cha risiti kisibaki kitupu kabisa.
        errorBuilder: (_, __, ___) => Text(
          semanticLabel ?? 'UMMU AYMAN OUTFITS',
          style: TextStyle(
            fontSize: height * .4,
            fontWeight: FontWeight.w800,
            color: const Color(0xFF2F7FD8),
          ),
        ),
      );
}

/// Bango la duka (picha ile ya matangazo — bidhaa, bei na namba) likiwa
/// PEMBENI kwenye kichwa cha risiti. Kwa kawaida hutumia [BoxFit.cover]:
/// linajaza kisanduku chake (sehemu isiyoingia haionekani) badala ya kuwa
/// picha ndogo katikati ya nafasi nyeupe.
class BrandBanner extends StatelessWidget {
  final String? semanticLabel;
  final BoxFit fit;
  const BrandBanner({super.key, this.semanticLabel, this.fit = BoxFit.cover});

  @override
  Widget build(BuildContext context) => Image.asset(
        'assets/brand/bango.jpg',
        width: double.infinity,
        height: double.infinity,
        fit: fit,
        alignment: Alignment.topCenter,
        filterQuality: FilterQuality.high,
        semanticLabel: semanticLabel,
        // Picha ikikosekana, risiti inaendelea bila bango (haisimami).
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );
}
