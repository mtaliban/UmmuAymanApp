import 'package:flutter/material.dart';

/// Nembo ya duka kwa ajili ya risiti: kisanduku cha zambarau chenye mpaka wa
/// dhahabu, "Ummu Ayman" kwa mwandiko na "OUTFITS" chini yake — rangi zile zile
/// za bango la duka. Ni msimbo (si picha), kwa hiyo inaonekana safi kwenye
/// skrini na kwenye PDF.
class BrandMark extends StatelessWidget {
  final double height;
  const BrandMark({super.key, this.height = 62});

  static const purple = Color(0xFF6A1B9A);
  static const purpleDeep = Color(0xFF4A148C);
  static const gold = Color(0xFFF9C846);

  @override
  Widget build(BuildContext context) {
    final w = height * 1.26;
    return Container(
      width: w,
      height: height,
      padding: EdgeInsets.symmetric(horizontal: height * .07, vertical: height * .12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [purple, purpleDeep],
        ),
        borderRadius: BorderRadius.circular(height * .18),
        border: Border.all(color: gold, width: 1.2),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Ummu Ayman',
              maxLines: 1,
              style: TextStyle(
                  fontFamily: 'GreatVibes',
                  fontSize: height * .30,
                  height: 1,
                  color: gold)),
          SizedBox(height: height * .04),
          Text('OUTFITS',
              maxLines: 1,
              style: TextStyle(
                  fontSize: height * .105,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.4,
                  height: 1,
                  color: Colors.white)),
        ]),
      ),
    );
  }
}
