import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';

class _OnboardingStep {
  final IconData icon;
  final String badge;
  final String title;
  final String description;
  final List<String> highlights;

  const _OnboardingStep({
    required this.icon,
    required this.badge,
    required this.title,
    required this.description,
    required this.highlights,
  });
}

class BygoOnboardingScreen extends StatefulWidget {
  final VoidCallback onFinish;
  final bool isReplay;

  const BygoOnboardingScreen({
    super.key,
    required this.onFinish,
    this.isReplay = false,
  });

  @override
  State<BygoOnboardingScreen> createState() => _BygoOnboardingScreenState();
}

class _BygoOnboardingScreenState extends State<BygoOnboardingScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  static const List<_OnboardingStep> _steps = [
    _OnboardingStep(
      icon: Icons.calendar_month_rounded,
      badge: '1 · 캘린더',
      title: '일정과 할 일을\n한눈에 정리하세요',
      description: '날짜 헤더를 위아래로 가볍게 밀어 2주 · 한달 · 확장 뷰를 자유롭게 전환할 수 있습니다.',
      highlights: [
        '여러 날 이어지는 일정은 연속 가로 바로 표시',
        '대한민국 공휴일·대체공휴일 오프라인 자동 반영',
        '하단 목록에서 일정과 할 일 모두 왼쪽으로 밀어 삭제',
      ],
    ),
    _OnboardingStep(
      icon: Icons.spa_outlined,
      badge: '2 · 할 일 & 리프레시',
      title: '마감 할 일과 틈새 할 일을\n따로 관리하세요',
      description:
          '상단 토글로 마감 있는 [할 일]과 5~30분 안에 가볍게 끝내는 틈새 할 일 [리프레시]를 전환합니다.',
      highlights: [
        '할 일: 마감일별 접기 카드, 지연·오늘·내일 배지, 반복 지원',
        '리프레시: 캘린더·알림에 부담 주지 않는 가벼운 소소한 할 일',
        '예) 물 한 잔 마시기, 책상 정리 5분, 스트레칭 10분',
      ],
    ),
    _OnboardingStep(
      icon: Icons.checklist_rtl_rounded,
      badge: '3 · 상황 체크리스트',
      title: '외출 전 챙길 것,\n더 이상 놓치지 마세요',
      description: '출근·운동·여행 등 상황별 소지품 템플릿을 만들어 두고 일정에 연결해 보세요.',
      highlights: [
        '같은 상황이라도 일정·날짜별로 독립적인 체크 진행도 저장',
        '준비시간 알림 및 하루 시작 시간 기준 자동 초기화',
        '체크 완료 시 캘린더에 준비 완료 상태 즉시 반영',
      ],
    ),
    _OnboardingStep(
      icon: Icons.cloud_done_outlined,
      badge: '4 · 오프라인 우선',
      title: '로그인 없이 바로 시작,\n필요할 때만 Google 연동',
      description: '모든 데이터는 기기에 안전하게 저장되며 인터넷 없이도 모든 기능을 쓸 수 있습니다.',
      highlights: [
        '원할 때만 설정에서 Google 캘린더·태스크 양방향 동기화',
        'Google 드라이브 앱 전용 백업 및 로컬 JSON 파일 백업 지원',
        '언제든 설정 → 사용 가이드에서 이 안내를 다시 볼 수 있습니다',
      ],
    ),
  ];

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _handleNext() {
    HapticFeedback.selectionClick();
    if (_currentPage < _steps.length - 1) {
      _pageController.animateToPage(
        _currentPage + 1,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    } else {
      widget.onFinish();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.bygoPalette;
    final scheme = Theme.of(context).colorScheme;
    final isLastPage = _currentPage == _steps.length - 1;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
              child: Row(
                children: [
                  Text(
                    'bygo',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                      color: palette.inkPrimary,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    key: const ValueKey('onboarding_skip_button'),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      widget.onFinish();
                    },
                    child: Text(
                      widget.isReplay ? '닫기' : '건너뛰기',
                      style: TextStyle(
                        color: palette.inkSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView.builder(
                key: const ValueKey('onboarding_page_view'),
                controller: _pageController,
                itemCount: _steps.length,
                onPageChanged: (index) {
                  setState(() => _currentPage = index);
                },
                itemBuilder: (context, index) {
                  final step = _steps[index];
                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 60,
                          height: 60,
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Icon(
                            step.icon,
                            size: 30,
                            color: scheme.primary,
                          ),
                        ),
                        const SizedBox(height: 18),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: palette.subtleSurface,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: palette.hairline),
                          ),
                          child: Text(
                            step.badge,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: scheme.primary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          step.title,
                          style: TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w800,
                            height: 1.28,
                            letterSpacing: -0.5,
                            color: palette.inkPrimary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          step.description,
                          style: TextStyle(
                            fontSize: 14.5,
                            height: 1.55,
                            color: palette.inkSecondary,
                          ),
                        ),
                        const SizedBox(height: 22),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: palette.cardSurface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: palette.hairline),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (var i = 0; i < step.highlights.length; i++) ...[
                                if (i > 0) const SizedBox(height: 12),
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.only(top: 3),
                                      child: Icon(
                                        Icons.check_circle_outline,
                                        size: 16,
                                        color: scheme.primary,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        step.highlights[i],
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          height: 1.45,
                                          color: palette.inkPrimary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(_steps.length, (index) {
                      final active = index == _currentPage;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        width: active ? 22 : 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: active ? scheme.primary : palette.hairline,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      );
                    }),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: FilledButton(
                      key: const ValueKey('onboarding_next_button'),
                      onPressed: _handleNext,
                      style: FilledButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(
                        isLastPage
                            ? (widget.isReplay ? '확인 완료' : 'bygo 시작하기')
                            : '다음',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
