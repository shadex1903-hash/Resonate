import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Shared ALPHA identity used by sign-in, registration and recovery screens.
class AlphaAuthBrand extends StatelessWidget {
  const AlphaAuthBrand({super.key, this.compact = false});

  final bool compact;

  static const Color navy = Color(0xFF071326);
  static const Color cyan = Color(0xFF6CEBFF);

  @override
  Widget build(BuildContext context) {
    final markSize = compact ? 54.0 : 68.0;
    return Padding(
      padding: EdgeInsets.only(bottom: compact ? 18 : 26),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: markSize + 18,
            height: markSize + 18,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .045),
              shape: BoxShape.circle,
              border: Border.all(color: cyan.withValues(alpha: .28)),
              boxShadow: [
                BoxShadow(
                  color: cyan.withValues(alpha: .12),
                  blurRadius: 28,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: SvgPicture.asset(
              'assets/svg/alpha_mark.svg',
              width: markSize,
              height: markSize,
              fit: BoxFit.contain,
              semanticsLabel: 'ALPHA',
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'ALPHA',
            style: TextStyle(
              color: Colors.white,
              fontSize: 25,
              fontWeight: FontWeight.w800,
              letterSpacing: 5.5,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'SESİNİN YERİ BURASI',
            style: TextStyle(
              color: cyan.withValues(alpha: .88),
              fontSize: 9,
              fontWeight: FontWeight.w700,
              letterSpacing: 2.1,
            ),
          ),
        ],
      ),
    );
  }
}

/// Consistent high-contrast input treatment for ALPHA authentication flows.
InputDecoration alphaAuthInputDecoration({
  required String hintText,
  Widget? suffixIcon,
  int? errorMaxLines,
}) {
  const outline = OutlineInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(16)),
    borderSide: BorderSide(color: Color(0x3D9BB9D8)),
  );
  return InputDecoration(
    hintText: hintText,
    hintStyle: const TextStyle(color: Color(0xFF9EACC0)),
    errorMaxLines: errorMaxLines,
    suffixIcon: suffixIcon,
    filled: true,
    fillColor: const Color(0xFF10233D),
    contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
    border: outline,
    enabledBorder: outline,
    focusedBorder: outline.copyWith(
      borderSide: const BorderSide(color: Color(0xFF6CEBFF), width: 1.5),
    ),
    errorBorder: outline.copyWith(
      borderSide: const BorderSide(color: Color(0xFFFF7B86)),
    ),
    focusedErrorBorder: outline.copyWith(
      borderSide: const BorderSide(color: Color(0xFFFF7B86), width: 1.5),
    ),
  );
}
