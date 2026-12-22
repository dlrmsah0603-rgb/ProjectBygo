# Project Bygo 개발 TODO 리스트

> 출처: [Gemini Notebook: Project Bygo](https://gemini.google.com/notebook/251da4cf-9909-4026-a2d5-ba81124b46e7)  
> 최종 갱신: 2026-12-22 (실제 코드 전수 점검 후 미구현 항목 기준 재정렬)

---

## 🔥 Priority 1: High (데이터 정합성)

- [ ] **일정별 체크리스트 독립 진행도 분리 (상황 원본 연동 버그 수정)**
  - 현재 `calendar_screen.dart` 바텀시트가 공유 `Situation.items`의 `isChecked`를 직접 수정함
  - 특정 일정 체크 시 외출 상황(`Situation`) 원본이 변하지 않고 일정별로 독립된 체크 상태/진행도를 유지하도록 구조 분리

---

## 🚀 Priority 2: Medium (핵심 기능 확장)

- [ ] **가벼운 할 일 (리프레시 태스크) 기능 추가**
  - 집중력이 떨어지거나 쉬고 싶을 때 쇼츠·릴스·게임 대신 부담 없이 하나씩 지우며 환기하는 5~15분 마이크로 태스크 리스트
  - 마감일/반복 압박 없는 초경량 등록, 할 일 탭 내 분리 배치(또는 섹션 전환), 랜덤 뽑기 추천 카드 및 소요 시간 구분 등 세부 스펙 구체화 예정
- [ ] **버그 리포트 메일용 자동 파일 첨부 / 포맷 작성 기능 추가**
  - 기기 정보 템플릿 작성 및 진단 백업 데이터/로그 파일 첨부
- [ ] **홈 화면 네이티브 위젯(Widget) 구현** *(부분 구현: Flutter 측 `MethodChannel('com.bygo.app/widget')` 및 인앱 프리뷰 패널 존재, Android 네이티브 `AppWidgetProvider` 미구현)*
  - Android/iOS 네이티브 홈 위젯을 구현해 앱을 열지 않고도 당일 일정 및 체크리스트 달성률 확인/체크 지원
- [ ] **습관(Habit) 관련 기능 추가** (루틴 반복, 스트릭 트래킹 등)
- [ ] **다중 계정 필터링 지원**
  - 여러 구글/외부 계정 연동 시 계정별 일정/할 일 모아보기 필터링

---

## 🎨 Priority 3: Low (AI · 시스템 고도화)

- [ ] **AI 관련 기능 추가 (Gemini Flash API 연동)**
  - 자연어 일정 등록 및 맞춤 소지품 추천 체크리스트 자동 생성 (추후 Workspace 데이터 접근 시 MCP 연동 검토)
- [ ] **다국어(i18n / l10n) 지원 검토**

---

## ✅ 코드 확인으로 완료 판정된 항목

- [x] **캘린더 최상단 날짜 셀이 상단 요일 헤더(월·화·수...)를 가리는 문제 해결** (`fcadba1`, `daysOfWeekHeight: 26.0`, `calendar_cell_widget_test.dart`)
- [x] **캘린더 날짜 셀 내 일정 최대 표시 개수 동적 확장** (`fcadba1`, `_buildCellEvents` 셀 높이 비례 동적 배지)
- [x] **캘린더 셀 가시화 (경계선 및 셀 구분 명확화)** (`fcadba1`, `calendar_screen.dart` 전 셀 `Border.all` + 라운드 코너 + 선택/오늘 배경 음영 적용)
- [x] **오늘 날짜 표시 원(Circle)이 일정 이름을 가리는 현상 수정** (`fcadba1`, 오늘 셀 테두리 하이라이트 전환)
- [x] **캘린더 확장 뷰에서 더 많은 일정을 한 번에 볼 수 있도록 UI 개편** (`fcadba1`, `shouldFillViewport: true` + 동적 배지 확장)
- [x] **캘린더 일정바 드래그 애니메이션 업그레이드** (`05f3853` / `fcadba1`, `AnimatedContainer` `220ms` + `Curves.easeOutCubic` 적용 완료)
- [x] **구글 동기화 버튼 쿨타임(5~10초) 적용** (`118f2d1`, 5초 쓰로틀링 및 백그라운드 2초 디바운스)
- [x] **일정 종료 시간(`endTime`) 추가** (`Schedule.endTime` 모델·다이얼로그 UI·`GoogleSyncService` 양방향 매핑 및 자정 넘김 보정)
- [x] **캘린더 필터링 기본 상태 개편 (미선택 시 전체 표시)** (태그 미선택 시 태그 없는 일정 포함 전체 표시, `전체`/`할 일`/`#태그` 필터 단순화)
- [x] **캘린더 탭 필터링 및 확장 상태 유지 기능 구현** (`AutomaticKeepAliveClientMixin` + `SharedPreferences` 높이/필터 영구 저장 및 복원)
- [x] **앱 종료 전 확인 1회 기능 추가** (`main.dart` `PopScope` 2초 내 두 번 뒤로가기 시 종료)
