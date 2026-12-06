# ProjectBygo

외출·상황별 체크리스트와 캘린더 일정, 할 일(To-Do), 사전 준비 알림, Google 동기화를 하나로 통합한 Flutter 생산성 앱입니다.

---

## 주요 기능

### 1. 캘린더 (`CalendarScreen`)
- **3단계 높이 조절 달력**: 하단 드래그 핸들 바로 `2주 뷰` · `한달 뷰` · `확장 뷰` 전환 지원 (뷰포트 전체 채움)
- **일정 가독성 최적화**:
  - 날짜 숫자를 셀 최상단에 고정하고 남은 세로 공간에 맞춰 일정·할 일 배지를 동적으로 최대 개수만큼 배치
  - 오늘 날짜를 둥근 사각형 셀 테두리(`primary` 색상)로 하이라이트
- **다양한 일정 관리**:
  - 단일/종일(All-day) 일정, 반복 일정(매일/매주 요일 지정/매월/매년, 종료일·횟수 제한, 단일/이후/전체 수정·삭제)
  - 다중 태그 필터링 및 일정 이름·태그·상황·시간 실시간 검색
  - 외출 상황 체크리스트 연결 및 일정 카드에서 바로 체크리스트 바텀시트 열기
  - 사전 준비시간 알림 설정 (10분 전 ~ 2시간 전)

### 2. 할 일 (`TodoScreen`)
- 진행 중 / 완료 항목 접기·펼치기 및 마감일·시간 기준 자동 정렬
- 기한 초과 항목 강조 및 완료 시 취소선 표시
- 캘린더 화면과 실시간 연동 및 할 일 사전 알림 지원

### 3. 상황·체크리스트 (`SituationScreen`)
- 외출·활동 상황별(예: 출근 등) 커스텀 아이콘·색상·체크리스트 관리
- 항목 드래그 순서 변경, 다중 선택 편집, 진행률 바 및 전체 체크/해제
- 체크리스트 100% 완료 시 당일 캘린더에 완료 기록 자동 추가
- 일정 시간 도달 또는 일일 기준 시각(기본 `00:00`) 체크리스트 자동 초기화 지원

### 4. Google 연동 및 백업 (`GoogleSyncService`, `SettingsScreen`)
- **Google Calendar 양방향 동기화**: 일반/종일/반복 일정 업로드·다운로드 및 소프트 삭제 동기화
- **Google Tasks 양방향 동기화**: 할 일 목록 연동
- **Google Drive 자동 백업**: 앱 데이터(`drive.appdata`) 백업 및 복원
- 동기화 5초 쓰로틀링(쿨다운) 및 백그라운드 2초 디바운스 적용
- 로컬 JSON 파일 내보내기 / 가져오기 백업 지원

### 5. 알림 및 테마 (`NotificationService`, `SettingsScreen`)
- 로컬 타임존 기반 일정 사전 준비 알림 및 할 일 알림 (Android Heads-up 알림 채널 지원)
- 라이트 / 다크 / 시스템 테마 모드 및 시드 컬러(블랙 앤 화이트 테마 포함) 커스터마이징

---

## 기술 스택

- **Framework**: Flutter (Dart SDK `^3.13.5`)
- **UI**: Material 3, `table_calendar`
- **로컬 저장 및 파일**: `shared_preferences`, `path_provider`, `file_picker`
- **알림**: `flutter_local_notifications`, `timezone`, `flutter_timezone`
- **Google 연동**: `google_sign_in`, `googleapis` (Calendar v3, Tasks v1, Drive v3), `extension_google_sign_in_as_googleapis_auth`

---

## 프로젝트 구조

```text
lib/
├── main.dart                         # 앱 진입점, 탭 네비게이션, 생명주기 및 동기화 오케스트레이션
├── models/
│   ├── schedule_model.dart           # 일정 모델 (반복 규칙, 종일, 준비시간, Google 동기화 필드)
│   ├── situation_model.dart          # 외출 상황 및 체크리스트 항목 모델
│   └── todo_model.dart               # 할 일 모델 (마감일/시간, 알림, 완료 상태)
├── screens/
│   ├── calendar_screen.dart          # 캘린더 탭 (3단계 높이 조절, 동적 배지, 검색/필터)
│   ├── todo_screen.dart              # 할 일 탭
│   ├── situation_screen.dart         # 상황·체크리스트 탭
│   └── settings_screen.dart          # 설정 탭 (테마, 알림, 자동 초기화, Google 연동/백업)
└── services/
    ├── storage_service.dart          # SharedPreferences 저장 및 JSON 백업/복원
    ├── google_sync_service.dart      # Google Sign-In 및 Calendar/Tasks/Drive 동기화
    └── notification_service.dart     # 로컬 푸시 알림 스케줄링 및 권한 관리
test/
├── calendar_cell_widget_test.dart    # 캘린더 셀 레이아웃·오늘 테두리·뷰포트 채움 위젯 테스트
├── notification_unit_test.dart       # 일정 준비시간 및 할 일 알림 계산 단위 테스트
└── widget_test.dart                  # 기본 스모크 테스트
```

---

## 시작하기

### 사전 요구 사항
- Flutter SDK (Dart `^3.13.5` 호환 버전)
- Android Studio / Xcode 등 대상 플랫폼 빌드 환경

### 설치 및 실행

```bash
# 의존성 설치
flutter pub get

# 앱 실행
flutter run
```

### Google 동기화 설정 (선택)
Google Calendar / Tasks / Drive 동기화를 사용하려면 Google Cloud Console에서 아래 설정이 필요합니다.
1. 프로젝트 생성 후 **Google Calendar API**, **Google Tasks API**, **Google Drive API** 활성화
2. OAuth 동의 화면 구성 및 대상 플랫폼(Android SHA-1 / iOS Bundle ID 등) OAuth 클라이언트 ID 등록

---

## 정적 분석 및 테스트

```bash
# 코드 정적 분석
flutter analyze

# 전체 단위·위젯 테스트 실행
flutter test
```
