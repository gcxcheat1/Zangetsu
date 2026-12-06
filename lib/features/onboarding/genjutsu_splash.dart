import 'package:flutter/material.dart';

/// The supplied animated brand mark, used by the launch splash and the
/// Appearance preview so both show the same artwork at the same size.
///
/// The GIF has a square black frame; [ClipOval] drops the corners so it sits
/// on the app background as a clean disc. [FilterQuality.medium] keeps the
/// downscaled edges smooth without the cost of a high-quality filter every
/// frame.
class GenjutsuSplash extends StatelessWidget {
  const GenjutsuSplash({super.key, this.size = 260});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          // Soft red bloom behind the mark — the GIF's own background is
          // black, so this is what stops it reading as a pasted-on square.
          Container(
            width: size * 1.35,
            height: size * 1.35,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  const Color(0xFFFF2A36).withValues(alpha: 0.22),
                  const Color(0xFFFF2A36).withValues(alpha: 0.06),
                  Colors.transparent,
                ],
                stops: const [0.0, 0.45, 1.0],
              ),
            ),
          ),
          ClipOval(
            child: Image.asset(
              'assets/brand/genjutsu_splash.gif',
              width: size,
              height: size,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.medium,
              gaplessPlayback: false,
              errorBuilder: (_, _, _) => Image.asset(
                'assets/icon/logo_mark.png',
                width: size * 0.8,
                height: size * 0.8,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
