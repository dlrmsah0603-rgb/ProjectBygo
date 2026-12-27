import 'package:flutter/material.dart';

/// A-2 심볼(투명 `b` + 에메랄드 체크)을 활용한 앱 초기 대기/스플래시 화면.
///
/// 현재 앱 테마(`Theme.of(context).brightness`)에 따라 라이트/다크 스플래시로 전환됩니다.
class BygoSplashScreen extends StatefulWidget {
  const BygoSplashScreen({super.key});

  static const Color backgroundColor = Color(0xFF172029);
  static const Color darkBackgroundColor = Color(0xFF172029);
  static const Color lightBackgroundColor = Color(0xFFFFFFFF);
  static const Color accentColor = Color(0xFF34D399);

  @override
  State<BygoSplashScreen> createState() => _BygoSplashScreenState();
}

class _BygoSplashScreenState extends State<BygoSplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _introController;
  late final Animation<double> _fadeAnimation;
  late final Animation<double> _scaleAnimation;
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _introController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _introController,
      curve: Curves.easeOut,
    );
    _scaleAnimation = Tween<double>(begin: 0.90, end: 1.0).animate(
      CurvedAnimation(
        parent: _introController,
        curve: Curves.easeOutCubic,
      ),
    );
    _introController.forward();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _introController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark
        ? BygoSplashScreen.darkBackgroundColor
        : BygoSplashScreen.lightBackgroundColor;
    final markAsset = isDark
        ? 'assets/icon/bygo_mark.png'
        : 'assets/icon/bygo_mark_light.png';
    final titleColor = isDark ? Colors.white : const Color(0xFF191F28);
    final subtitleColor = isDark
        ? Colors.white.withValues(alpha: 0.62)
        : const Color(0xFF4E5968);
    final trackColor = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : const Color(0xFFE6EAEF);

    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        child: Center(
          child: FadeTransition(
            opacity: _fadeAnimation,
            child: ScaleTransition(
              scale: _scaleAnimation,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset(
                    markAsset,
                    width: 108,
                    height: 108,
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) {
                      return const Icon(
                        Icons.check_circle_outline,
                        size: 72,
                        color: BygoSplashScreen.accentColor,
                      );
                    },
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'bygo',
                    style: TextStyle(
                      color: titleColor,
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.6,
                      height: 1.05,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '일정과 출발 준비를 한 번에',
                    style: TextStyle(
                      color: subtitleColor,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w400,
                      letterSpacing: -0.1,
                    ),
                  ),
                  const SizedBox(height: 36),
                  SizedBox(
                    width: 56,
                    height: 3,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: trackColor,
                        ),
                        child: AnimatedBuilder(
                          animation: _pulseController,
                          builder: (context, _) {
                            return FractionallySizedBox(
                              alignment: Alignment(
                                (_pulseController.value * 2) - 1,
                                0,
                              ),
                              widthFactor: 0.45,
                              child: const DecoratedBox(
                                decoration: BoxDecoration(
                                  color: BygoSplashScreen.accentColor,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
