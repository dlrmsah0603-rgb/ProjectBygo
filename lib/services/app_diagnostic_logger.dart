/// 메모리 내 최근 오류 로그를 수집하고 민감 정보(이메일, 토큰 등)를 마스킹하는 진단 로거.
class AppDiagnosticLogger {
  AppDiagnosticLogger._();

  static final AppDiagnosticLogger instance = AppDiagnosticLogger._();

  static const int maxEntries = 50;

  static final RegExp _emailRegex = RegExp(
    r'[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}',
  );
  static final RegExp _bearerRegex = RegExp(
    r'Bearer\s+[A-Za-z0-9\-._~+/]+=*',
    caseSensitive: false,
  );
  static final RegExp _googleTokenRegex = RegExp(
    r'ya29\.[A-Za-z0-9\-._]+',
  );
  static final RegExp _kvTokenRegex = RegExp(
    r'(access_token|refresh_token|id_token|api_key|authorization)\s*[:=]\s*\S+',
    caseSensitive: false,
  );

  final List<Map<String, dynamic>> _entries = [];

  /// 이메일 주소와 OAuth/Bearer/API 토큰을 마스킹합니다.
  static String sanitize(String input) {
    var output = input;
    output = output.replaceAll(_bearerRegex, 'Bearer [REDACTED_TOKEN]');
    output = output.replaceAll(_googleTokenRegex, '[REDACTED_TOKEN]');
    output = output.replaceAllMapped(
      _kvTokenRegex,
      (m) => '${m.group(1)}: [REDACTED_TOKEN]',
    );
    output = output.replaceAll(_emailRegex, '[REDACTED_EMAIL]');
    return output;
  }

  /// 오류를 최근 50건 링 버퍼에 기록합니다.
  void record(String source, Object error, {StackTrace? stackTrace}) {
    String? stackPreview;
    if (stackTrace != null) {
      final lines = stackTrace
          .toString()
          .split('\n')
          .map((l) => l.trimRight())
          .where((l) => l.isNotEmpty)
          .take(4)
          .map(sanitize)
          .toList();
      if (lines.isNotEmpty) {
        stackPreview = lines.join('\n');
      }
    }

    _entries.add({
      'timestamp': DateTime.now().toIso8601String(),
      'source': source,
      'message': sanitize(error.toString()),
      'stackPreview': ?stackPreview,
    });

    if (_entries.length > maxEntries) {
      _entries.removeRange(0, _entries.length - maxEntries);
    }
  }

  /// 현재 기록된 진단 로그 스냅샷(불변 복사본)을 반환합니다.
  List<Map<String, dynamic>> snapshot() {
    return List.unmodifiable(
      _entries.map((e) => Map<String, dynamic>.from(e)),
    );
  }

  /// 기록된 로그를 모두 비웁니다.
  void clear() {
    _entries.clear();
  }
}
