# Project Bygo 개발 TODO 리스트

> 출처: [Gemini Notebook: Project Bygo](https://gemini.google.com/notebook/251da4cf-9909-4026-a2d5-ba81124b46e7)  
> 최종 갱신: 2027-01-01 (조건 조합형 체크리스트 구상 정리 추가 / v1.0.0 출시 준비 1단계 반영: `com.nemo.bygo` 패키지 전환·릴리즈 서명/R8·개인정보처리방침·캘린더 할 일 스와이프 삭제)

---

## 🔥 Priority 1: High (핵심 버그 · 데이터 정합성)

- [ ] **가끔 시작화면(Android 네이티브 스플래시)에서 넘어가지 않는 버그 실기기 모니터링** *(1차 수정: `MainActivity.kt` `setApplicationNightMode()` 중복 호출 가드 및 `runApp()` 즉시 실행 / 2차 수정: `RenderMode.texture`는 Adreno Vulkan `SurfaceTexture` 흰 화면 이슈로 롤백 후 `RenderMode.surface` 유지 + `1500ms` `OnPreDrawListener` 워치독 해제, `<activity-alias>` `NormalTheme` `<meta-data>` 추가 및 `getMetaData()` 폴백, 기본값 `"system"` 가드, 부팅 시 `requestExactAlarmsPermission()` 자동 호출 분리 — 재현 시 `activity-alias` 제거 검토)*
- [ ] **앱만의 시그니처 디자인 개성 강화 (PC 복귀 후 시안 비교·결정)** *(전용 한글 폰트 `Pretendard` + 숫자 정렬, 슬림 커스텀 하단바, 체크/드래그 마이크로 애니메이션 / 미니멀 에디토리얼 vs 소프트 다이어리 톤)*

---

## 🚀 Priority 2: Medium (핵심 기능 확장)

- [ ] **조건 조합형 체크리스트 고도화 (상황 + 조건 모아보기)** *(추후 구체화 후 구현)*
  - 기존 단일 상황 템플릿(`Situation`)을 유지하면서 날씨·요일·시간·목적지 등 **조건별 체크리스트**를 별도로 정의하고, 이번 외출에 해당하는 조건들을 조합해 **합집합으로 모아 체크**하는 구조 설계
  - 항목 중복 관리 해소(`우산` 등을 `비` 조건에 1회만 등록) 및 조건 미선택 시 완료 판정(`isAllChecked` / `isChecklistCompleteForDate`)에서 자연스럽게 제외
  - 1단계: 기본 상황 1개 + 추가 조건 N개 수동 조합 및 동일 항목명 중복 제거 (기존 일정↔상황 1:1 매핑·백업·동기화 호환)
  - 2단계: 요일·시간 조건 자동 활성화 및 날씨 기반 조건 추천 검토
  - 구체화 시 함께 검토할 사항: `필수/선택` 구분 필요 여부, `전체 체크` 범위, 일정 연동 시 조건 저장 방식(`checkedItemIdsByDate` 확장 여부)
- [ ] **홈 화면 네이티브 위젯(Widget) 구현** *(부분 구현: Flutter 측 `MethodChannel('com.bygo.app/widget')` 및 인앱 프리뷰 패널 존재, Android 네이티브 `AppWidgetProvider` 미구현)*
  - Android/iOS 네이티브 홈 위젯을 구현해 앱을 열지 않고도 당일 일정 및 체크리스트 달성률 확인/체크 지원
- [ ] **습관(Habit) 관련 기능 추가** *(보류)* (루틴 반복, 스트릭 트래킹 등)
- [ ] **다중 계정 필터링 지원** *(보류)*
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
- [x] **일정별 체크리스트 독립 진행도 분리 (상황 원본 연동 버그 수정)** (`Schedule.checkedItemIdsByDate`로 일정+날짜별 독립 체크 상태 저장, 상황 원본 실시간 템플릿 참조 및 바텀시트 체크/해제 전용 격리)
- [x] **공휴일 표시 기능 추가** (`KoreanHolidayService` 오프라인 2020~2035 설/추석/부처님오신날·제헌절 2026+ 재지정·선거일/임시공휴일·대체공휴일 계산, `CalendarScreen` 빨간 날짜/셀 내 공휴일명/선택일 배너, `SettingsScreen` ON/OFF 토글 및 `StorageService` 영구 저장/백업 연동)
- [x] **버그 리포트 메일용 자동 파일 첨부 / 포맷 작성 기능 추가** (`AppDiagnosticLogger` 민감 정보 마스킹 최근 50건 오류 수집, `BugReportService` 기기·앱·데이터 건수 진단 JSON 생성 및 선택적 백업 파일 첨부, `flutter_email_sender` → `share_plus` → 클립보드 복사 폴백, `SettingsScreen` 버그 리포트 다이얼로그 및 수신 이메일 `dlrmsah0603@gmail.com` 기본 지정)
- [x] **`bygo` 리브랜딩·스플래시 화면, 테마 포인트 색상 강화 및 UX/성능 개선** (`e1b7d5a`: `A-2` Android Adaptive/iOS 런처 아이콘 및 앱명 `bygo`·캘린더 헤더 `일정`, Android 12+ 네이티브 스플래시 마크·하단 `bygo` 브랜딩 및 `runApp()` 전 테마 사전 로드로 초기 다크모드 깜빡임 제거, `AppTheme.build` 메모이제이션·전 탭 `AutomaticKeepAliveClientMixin`·`_syncHomeWidget` 중복 차단으로 탭 전환 지연 해결, 캘린더 미선택 셀 동일 RGB 투명 전환으로 날짜 선택 깜빡임 제거, 포인트 색상 8종 전면 반영(B&W 무채색 유지), `+` 다이얼로그 `autofocus` 제거 및 `resizeToAvoidBottomInset: false`)
- [x] **가끔 시작 화면에서 넘어가지 않는 버그 수정** (`main()`에서 `NotificationService.init()` 블로킹 호출 제거 및 `loadBootstrapThemePrefs()` 500ms 타임아웃/폴백 적용, `StorageService.loadStartupData()` 단일 `prefs` 기반 재시도/타임아웃 도입 및 `_backupCorruptedRaw` 2초 쓰기 타임아웃, `NotificationService` 타임아웃·예외 격리·동시 호출 병합 및 pending 기반 취소 최적화, `SettingsScreen.ensureSyncPrefsLoaded()` 불필요한 디스크 쓰기 제거·호출 병합·재시도 가능화, `BygoApp` `_loadInitialData()` `try/catch/finally`·저장소 실패 시 덮어쓰기 차단 및 재시도 배너(`다시 불러오기`)·`_handleNotificationPayload()` 가드, `BygoSplashScreen` 이미지 로드 폴백 및 `test/startup_resilience_test.dart` 회귀 테스트 추가)
- [x] **가벼운 할 일 (리프레시 태스크) 기능 추가** (`RefreshTask` 전용 모델로 Google Tasks·캘린더·알림과 완전 격리, `TodoScreen` 상단 세그먼트 토글(`할 일` | `리프레시`, 항상 `할 일` 시작)·빈 상태 시작·정렬 칩(`최신순`/`짧은 순`/`긴 순`)·`진행 중`/`완료됨` 접기 섹션·원형 `+` FAB 모드별 분기, 소요 시간 프리셋(5·10·15·30분)+직접 분 입력·태그·메모·반복(`n일`/`n주`/`n개월`, `dailyResetTime` 기준 자동 복귀/말일 보정), 스와이프 삭제+실행 취소, `StorageService` 저장/백업/복원(`version: 3` 하위 호환 유지) 및 `test/refresh_task_test.dart` 추가)
- [x] **다중 일(종료 날짜) 일정 생성·연속 가로 바 표시·Google 동기화 및 캘린더 `'오늘'` 버튼 위치 이동** (`Schedule.endDate` 추가 및 종일/시간 지정·반복 지원, `CalendarWeekLayout` 주 단위 혼합 레인 패킹 엔진 및 `TableCalendar` 위 연속 가로 바 렌더링, 회차 시작일 기준 체크리스트 공유·알림/정각 초기화 1회 실행, `GoogleSyncService` 양방향 매핑, 상단 바 `'오늘'` 버튼 `검색 → 동기화 → 오늘` 순으로 우측 끝 이동, `test/multi_day_schedule_test.dart` 및 `test/google_sync_service_test.dart` 테스트 추가)
- [x] **할 일 탭 날짜별 접기·전체 접기/펼치기·시맨틱 배지·카드형 그룹 UI** (`진행 중`·`완료됨` 섹션별 독립 인메모리 접기 상태, 섹션 헤더 `전체 접기`/`전체 펼치기` 버튼, `cardSurface` 날짜 카드 + `subtleSurface` 세부 사항 박스 톤 분리, `진행 중` 전용 `지연 D+N`/`오늘`/`내일` 배지, 새 할 일 추가·진행 중 마감일 변경 시 해당 날짜 자동 펼침, `test/todo_date_collapse_test.dart` 추가)
- [x] **전체 UI/UX 개편 (3탭 구조·통합 AppBar 검색·설정 푸시·카드/체크박스 통일·상세 옵션 접기)** (하단 `NavigationBar` 3탭(`캘린더`/`할 일`/`상황`) 축소 및 `설정` `Navigator.push` 별도 화면 전환(`_settingsVersion` 실시간 동기화), 전 탭 우측 상단 `[동기화] → [검색] → [설정]` 순서 고정 및 본문 중복 동기화 버튼 제거, 3탭 통합 인라인 검색(캘린더 날짜 이동·할 일/리프레시/상황 실시간 필터·탭 전환/뒤로가기 자동 종료), 공통 `BygoTipBanner` `×` 닫기 통일, 할 일 빠른 필터 칩(`전체`/`오늘`/`지연`/`기한 없음`) 및 빈 상태 아이콘 개선 *(상단 미니 요약·진행률 카드는 사용자 결정으로 제외)*, 리프레시·상황 목록 `cardSurface` 카드 통일 및 상황/연결 체크리스트 원형 체크박스 통일, 일정·할 일 다이얼로그 `상세 옵션` 접기 영역 도입, `test/ui_ux_overhaul_test.dart` 추가)
- [x] **기기 화면 모드(라이트/다크) 연동 앱 아이콘 및 앱 테마 연동 스플래시 화면 지원** (Android `activity-alias` `.MainActivityDark`/`.MainActivityLight` `onStop()` 단일 전환·`DONT_KILL_APP` 및 Android 13+ `<monochrome>` 테마 아이콘, iOS 18+ 단일 크기 `AppIcon.appiconset` `any`/`dark`/`tinted`, 앱 설정 테마 연동 `NativeThemeService` ↔ `UiModeManager.setApplicationNightMode` 및 Android 12+ `values-v31`/`values-night-v31`·`BygoSplashScreen` 라이트/다크 대응, `test/editorial_theme_ui_test.dart` 테스트 추가)
- [x] **일정 탭 하단 할 일 밀어서 삭제 및 실행 취소 지원** (`CalendarScreen` 하단 할 일 행 `Dismissible` 적용, Google 연동 할 일 soft-delete 및 `SnackBar` 실행 취소 복원, `test/calendar_todo_swipe_delete_test.dart` 추가)
- [x] **v1.0.0 Android 출시 준비 1단계 (패키지·권한·서명·R8·앱 정보 정비)** (`applicationId`/`namespace`/Kotlin 패키지 `com.nemo.bygo` 전환, `AndroidManifest.xml` `USE_EXACT_ALARM` 제거, `key.properties` 릴리즈 서명 연동 및 R8 코드 축소/난독화·`proguard-rules.pro` 구성, `SettingsScreen` 개인정보처리방침·오픈소스 라이선스·앱 버전 표시 추가)
- [x] **캘린더 상세 일정 드래그 판정 완화 및 첫 실행 스와이프 온보딩 튜토리얼 추가** (`CalendarScreen` 핸들 바+선택 날짜 헤더 통합 드래그 영역·플링 속도/36px 거리 완화·취소 가드, 4단계 스와이프 `BygoOnboardingScreen` 및 `StorageService` 완료 저장·`SettingsScreen` 다시 보기, `리프레시` 빈 상태 안내 문구 보강, `test/calendar_drag_and_onboarding_test.dart` 추가)

---

## 💻 노트북 복귀 후 v1.0.0 출시 마무리 할 일

- [ ] **1. 기존 `com.example` 폴더 삭제 · 정적 분석 · 테스트 검증 · 커밋**
  ```powershell
  Remove-Item -Recurse -Force android\app\src\main\kotlin\com\example
  flutter analyze
  flutter test
  ```
- [ ] **2. 릴리즈 업로드 키스토어 생성 · `android/key.properties` 작성 · AAB 빌드 및 실기기 테스트**
  - 생성된 `upload-keystore.jks`와 비밀번호는 반드시 안전한 곳에 별도 백업
  ```powershell
  keytool -genkey -v -keystore android/app/upload-keystore.jks -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias upload
  keytool -list -v -keystore android/app/upload-keystore.jks -alias upload
  flutter build appbundle --release
  ```
- [ ] **3. Google Cloud Console OAuth 설정 (`com.nemo.bygo`)**
  - Android OAuth 클라이언트에 `upload-keystore.jks` SHA-1 및 Play App Signing SHA-1(첫 AAB 업로드 후 확인) 등록
  - OAuth 동의 화면에 Notion 개인정보처리방침 공개 URL 등록 및 테스트 사용자 추가 (프로덕션 전 앱 인증 제출)
- [ ] **4. Play Console 첫 AAB 업로드 · 그래픽 에셋 등록 · 비공개 테스트 시작**
  - Notion `Bygo v1.0.0 Play Console 출시 패키지` 초안 복붙 (등록정보·데이터 보안 설문)
  - 아이콘(`512×512`), 그래픽 이미지(`1024×500`), 스크린샷(최소 2장·권장 5장) 업로드 후 비공개 테스트(12명 · 14일) 시작
