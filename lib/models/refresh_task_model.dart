enum RefreshRepeatType {
  none,
  daily,
  weekly,
  monthly,
}

extension RefreshRepeatTypeExt on RefreshRepeatType {
  String get label {
    switch (this) {
      case RefreshRepeatType.none:
        return '반복 안 함';
      case RefreshRepeatType.daily:
        return '매일 / n일마다';
      case RefreshRepeatType.weekly:
        return '매주 / n주마다';
      case RefreshRepeatType.monthly:
        return '매달 / n개월마다';
    }
  }

  String get unitLabel {
    switch (this) {
      case RefreshRepeatType.none:
        return '반복 안 함';
      case RefreshRepeatType.daily:
        return '일마다';
      case RefreshRepeatType.weekly:
        return '주마다';
      case RefreshRepeatType.monthly:
        return '개월마다';
    }
  }
}

class RefreshTask {
  String id;
  String title;
  int? durationMinutes;
  String? memo;
  String? tag;
  RefreshRepeatType repeatType;
  int repeatInterval;
  bool isCompleted;
  DateTime? completedAt;
  DateTime? nextActivationDate;
  int? anchorDay;
  DateTime createdAt;
  DateTime lastEditedTime;

  RefreshTask({
    required this.id,
    required this.title,
    int? durationMinutes,
    String? memo,
    String? tag,
    this.repeatType = RefreshRepeatType.none,
    int repeatInterval = 1,
    this.isCompleted = false,
    this.completedAt,
    this.nextActivationDate,
    this.anchorDay,
    DateTime? createdAt,
    DateTime? lastEditedTime,
  })  : durationMinutes =
            (durationMinutes != null && durationMinutes > 0)
                ? durationMinutes
                : null,
        memo = _normalizeOptionalText(memo),
        tag = _normalizeOptionalText(tag),
        repeatInterval = repeatInterval < 1 ? 1 : repeatInterval,
        createdAt = createdAt ?? DateTime.now(),
        lastEditedTime = lastEditedTime ?? createdAt ?? DateTime.now();

  static String? _normalizeOptionalText(String? value) {
    if (value == null) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  bool get isRepeating => repeatType != RefreshRepeatType.none;

  bool get hasDuration => durationMinutes != null && durationMinutes! > 0;

  String? get durationLabel {
    if (!hasDuration) return null;
    final mins = durationMinutes!;
    if (mins < 60) {
      return '$mins분';
    }
    if (mins % 60 == 0) {
      return '${mins ~/ 60}시간';
    }
    return '${mins ~/ 60}시간 ${mins % 60}분';
  }

  String get repeatSummaryText {
    if (!isRepeating) return '';
    final n = repeatInterval < 1 ? 1 : repeatInterval;
    switch (repeatType) {
      case RefreshRepeatType.none:
        return '';
      case RefreshRepeatType.daily:
        return n == 1 ? '매일' : '$n일마다';
      case RefreshRepeatType.weekly:
        return n == 1 ? '매주' : '$n주마다';
      case RefreshRepeatType.monthly:
        return n == 1 ? '매달' : '$n개월마다';
    }
  }

  void markUpdated() {
    lastEditedTime = DateTime.now();
  }

  static int daysInMonth(int year, int month) {
    return DateTime(year, month + 1, 0).day;
  }

  static (int hour, int minute) _parseDailyResetTime(String dailyResetTime) {
    final parts = dailyResetTime.split(':');
    final hour = parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 0) : 0;
    final minute = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
    return (hour.clamp(0, 23), minute.clamp(0, 59));
  }

  /// 하루 시작 시각(dailyResetTime) 기준의 논리적 날짜(시/분/초 제거)를 반환합니다.
  static DateTime logicalDayFor(
    DateTime dt, {
    String dailyResetTime = '00:00',
  }) {
    final (resetHour, resetMinute) = _parseDailyResetTime(dailyResetTime);
    final todayThreshold =
        DateTime(dt.year, dt.month, dt.day, resetHour, resetMinute);
    final base =
        dt.isBefore(todayThreshold) ? dt.subtract(const Duration(days: 1)) : dt;
    return DateTime(base.year, base.month, base.day);
  }

  DateTime? calculateNextCycleDate(DateTime baseDate) {
    if (!isRepeating) return null;
    final normalizedBase = DateTime(baseDate.year, baseDate.month, baseDate.day);
    final n = repeatInterval < 1 ? 1 : repeatInterval;

    switch (repeatType) {
      case RefreshRepeatType.none:
        return null;
      case RefreshRepeatType.daily:
        return DateTime(
          normalizedBase.year,
          normalizedBase.month,
          normalizedBase.day + n,
        );
      case RefreshRepeatType.weekly:
        return DateTime(
          normalizedBase.year,
          normalizedBase.month,
          normalizedBase.day + (7 * n),
        );
      case RefreshRepeatType.monthly:
        final baseDay = anchorDay ?? normalizedBase.day;
        final totalMonths =
            normalizedBase.year * 12 + (normalizedBase.month - 1) + n;
        final targetYear = totalMonths ~/ 12;
        final targetMonth = (totalMonths % 12) + 1;
        final maxDay = daysInMonth(targetYear, targetMonth);
        final clampedDay = baseDay > maxDay ? maxDay : (baseDay < 1 ? 1 : baseDay);
        return DateTime(targetYear, targetMonth, clampedDay);
    }
  }

  void toggleCompleted(
    bool complete,
    DateTime now, {
    String dailyResetTime = '00:00',
  }) {
    isCompleted = complete;
    if (complete) {
      completedAt = now;
      if (isRepeating) {
        final baseDate = logicalDayFor(now, dailyResetTime: dailyResetTime);
        if (repeatType == RefreshRepeatType.monthly) {
          anchorDay ??= baseDate.day;
        }
        nextActivationDate = calculateNextCycleDate(baseDate);
      } else {
        nextActivationDate = null;
      }
    } else {
      completedAt = null;
      nextActivationDate = null;
    }
    markUpdated();
  }

  bool shouldReactivateAt(
    DateTime now, {
    String dailyResetTime = '00:00',
  }) {
    if (!isCompleted || !isRepeating) return false;

    final targetDate = nextActivationDate ??
        (completedAt != null
            ? calculateNextCycleDate(
                logicalDayFor(completedAt!, dailyResetTime: dailyResetTime),
              )
            : null);
    if (targetDate == null) return false;

    final (resetHour, resetMinute) = _parseDailyResetTime(dailyResetTime);
    final threshold = DateTime(
      targetDate.year,
      targetDate.month,
      targetDate.day,
      resetHour,
      resetMinute,
    );
    return !now.isBefore(threshold);
  }

  void reactivateForNextCycle(DateTime now) {
    isCompleted = false;
    completedAt = null;
    nextActivationDate = null;
    lastEditedTime = now;
  }

  bool checkAndReactivateIfDue(
    DateTime now, {
    String dailyResetTime = '00:00',
  }) {
    if (shouldReactivateAt(now, dailyResetTime: dailyResetTime)) {
      reactivateForNextCycle(now);
      return true;
    }
    return false;
  }

  RefreshTask copyWith({
    String? id,
    String? title,
    int? durationMinutes,
    bool clearDuration = false,
    String? memo,
    bool clearMemo = false,
    String? tag,
    bool clearTag = false,
    RefreshRepeatType? repeatType,
    int? repeatInterval,
    bool? isCompleted,
    DateTime? completedAt,
    bool clearCompletedAt = false,
    DateTime? nextActivationDate,
    bool clearNextActivationDate = false,
    int? anchorDay,
    bool clearAnchorDay = false,
    DateTime? createdAt,
    DateTime? lastEditedTime,
  }) {
    return RefreshTask(
      id: id ?? this.id,
      title: title ?? this.title,
      durationMinutes:
          clearDuration ? null : (durationMinutes ?? this.durationMinutes),
      memo: clearMemo ? null : (memo ?? this.memo),
      tag: clearTag ? null : (tag ?? this.tag),
      repeatType: repeatType ?? this.repeatType,
      repeatInterval: repeatInterval ?? this.repeatInterval,
      isCompleted: isCompleted ?? this.isCompleted,
      completedAt: clearCompletedAt ? null : (completedAt ?? this.completedAt),
      nextActivationDate: clearNextActivationDate
          ? null
          : (nextActivationDate ?? this.nextActivationDate),
      anchorDay: clearAnchorDay ? null : (anchorDay ?? this.anchorDay),
      createdAt: createdAt ?? this.createdAt,
      lastEditedTime: lastEditedTime ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'durationMinutes': durationMinutes,
        'memo': memo,
        'tag': tag,
        'repeatType': repeatType.index,
        'repeatInterval': repeatInterval,
        'isCompleted': isCompleted,
        'completedAt': completedAt?.toIso8601String(),
        'nextActivationDate': nextActivationDate?.toIso8601String(),
        'anchorDay': anchorDay,
        'createdAt': createdAt.toIso8601String(),
        'lastEditedTime': lastEditedTime.toIso8601String(),
      };

  factory RefreshTask.fromJson(Map<String, dynamic> json) {
    RefreshRepeatType parsedType = RefreshRepeatType.none;
    final rawRepeat = json['repeatType'];
    if (rawRepeat is int) {
      final idx = rawRepeat.clamp(0, RefreshRepeatType.values.length - 1);
      parsedType = RefreshRepeatType.values[idx];
    } else if (rawRepeat is String) {
      parsedType = RefreshRepeatType.values.firstWhere(
        (e) => e.name == rawRepeat,
        orElse: () => RefreshRepeatType.none,
      );
    }

    final parsedCreatedAt = json['createdAt'] is String
        ? (DateTime.tryParse(json['createdAt'] as String) ?? DateTime.now())
        : DateTime.now();

    return RefreshTask(
      id: (json['id'] as String?) ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      title: (json['title'] as String?) ?? '',
      durationMinutes: (json['durationMinutes'] as num?)?.toInt(),
      memo: json['memo'] as String?,
      tag: json['tag'] as String?,
      repeatType: parsedType,
      repeatInterval: (json['repeatInterval'] as num?)?.toInt() ?? 1,
      isCompleted: (json['isCompleted'] as bool?) ?? false,
      completedAt: json['completedAt'] is String
          ? DateTime.tryParse(json['completedAt'] as String)
          : null,
      nextActivationDate: json['nextActivationDate'] is String
          ? DateTime.tryParse(json['nextActivationDate'] as String)
          : null,
      anchorDay: (json['anchorDay'] as num?)?.toInt(),
      createdAt: parsedCreatedAt,
      lastEditedTime: json['lastEditedTime'] is String
          ? (DateTime.tryParse(json['lastEditedTime'] as String) ??
              parsedCreatedAt)
          : parsedCreatedAt,
    );
  }
}
