import 'package:flutter/material.dart';

/// A-2 심볼(투명 `b` + 에메랄드 체크)을 활용한 앱 초기 대기/스플래시 화면.
class BygoSplashScreen extends StatefulWidget {
  const BygoSplashScreen({super.key});

  static const Color backgroundColor = Color(0xFF172029);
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
    return Scaffold(
      backgroundColor: BygoSplashScreen.backgroundColor,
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
                    'assets/icon/bygo_mark.png',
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
                  const Text(
                    'bygo',
                    style: TextStyle(
                      color: Colors.white,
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
                      color: Colors.white.withValues(alpha: 0.62),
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
                          color: Colors.white.withValues(alpha: 0.14),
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
