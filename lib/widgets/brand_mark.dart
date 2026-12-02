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

/// Bango kamili la duka (picha ile ya matangazo — bidhaa, bei na namba) KAMA
/// ILIVYO: haikatwi, haivutwi, sehemu yake yoyote haipotei. Hutumika juu ya
/// risiti, limefinywa ili risiti ibaki ukurasa mmoja.
class BrandBanner extends StatelessWidget {
  final String? semanticLabel;
  const BrandBanner({super.key, this.semanticLabel});

  @override
  Widget build(BuildContext context) => Image.asset(
        'assets/brand/bango.jpg',
        width: double.infinity,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        semanticLabel: semanticLabel,
        // Picha ikikosekana, risiti inaendelea bila bango (haisimami).
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );
}
