import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:table_calendar/table_calendar.dart';
import '../models/schedule_model.dart';
import '../models/situation_model.dart';
import '../models/todo_model.dart';
import '../services/korean_holiday_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../utils/calendar_week_layout.dart';
import '../widgets/bygo_tip_banner.dart';

enum _CalendarHeightStage { twoWeeks, month, expanded }

class CalendarScreen extends StatefulWidget {
  final List<Schedule> schedules;
  final List<Situation> situations;
  final List<TodoItem> todos;
  final List<String> tagOrder;
  final bool showTips;
  final bool showHolidays;
  final DateTime? initialFocusedDay;
  final String searchQuery;
  final VoidCallback? onCloseSearch;
  final VoidCallback? onDismissTips;
  final String? initialHeightStage;
  final List<String>? initialSelectedTags;
  final bool? initialShowTodos;
  final bool hasInitialViewState;
  final bool? isGoogleCalendarSynced;
  final bool isSyncingCalendar;
  final VoidCallback? onSyncGoogleCalendar;
  final ValueChanged<Schedule>? onScheduleSavedOrUpdated;
  final ValueChanged<List<Schedule>> onSchedulesChanged;
  final ValueChanged<List<Situation>> onSituationsChanged;
  final ValueChanged<List<TodoItem>>? onTodosChanged;
  final ValueChanged<List<String>>? onTagOrderChanged;

  const CalendarScreen({
    super.key,
    required this.schedules,
    required this.situations,
    this.todos = const [],
    this.tagOrder = const [],
    this.showTips = true,
    this.showHolidays = true,
    this.initialFocusedDay,
    this.searchQuery = '',
    this.onCloseSearch,
    this.onDismissTips,
    this.initialHeightStage,
    this.initialSelectedTags,
    this.initialShowTodos,
    this.hasInitialViewState = false,
    this.isGoogleCalendarSynced,
    this.isSyncingCalendar = false,
    this.onSyncGoogleCalendar,
    this.onScheduleSavedOrUpdated,
    required this.onSchedulesChanged,
    required this.onSituationsChanged,
    this.onTodosChanged,
    this.onTagOrderChanged,
  });

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen>
    with AutomaticKeepAliveClientMixin<CalendarScreen> {
  static const int _minCalendarYear = 1950;
  static const int _maxCalendarYear = 2077;
  static const int _yearsPerGridPage = 16;
  static const List<String> _weekdayLabels = [
    '월',
    '화',
    '수',
    '목',
    '금',
    '토',
    '일',
  ];

  final StorageService _storage = StorageService();
  DateTime _focusedDay = DateTime.now();
  DateTime _selectedDay = DateTime.now();
  _CalendarHeightStage _heightStage = _CalendarHeightStage.month;
  final ValueNotifier<double?> _dragHeightNotifier = ValueNotifier<double?>(null);
  double? _dragStartHeight;

  final Set<String> _selectedTags = <String>{};
  bool _showTodosInCalendar = true;

  // Derived data & weekly layout memoization caches (invalidated only on data/filter change)
  int _dataVersion = 0;
  int _cachedDataVersion = -1;
  List<Schedule> _cachedActiveSchedules = const [];
  List<TodoItem> _cachedActiveTodos = const [];
  List<String> _cachedAllTags = const [];
  Set<String> _cachedActiveTagFilters = const {};
  Map<String, Situation> _cachedSituationByName = const {};
  Map<String, Situation> _cachedSituationByTag = const {};
  List<Schedule> _cachedFilteredSchedules = const [];
  List<TodoItem> _cachedVisibleTodos = const [];
  final Map<String, CalendarWeekLayout> _weekLayoutCache = {};
  final Map<String, bool> _weekHolidayCache = {};

  void _invalidateDerivedData() {
    _dataVersion++;
  }

  void _ensureDerivedData() {
    if (_cachedDataVersion == _dataVersion) return;
    _cachedDataVersion = _dataVersion;
    _cachedActiveSchedules =
        widget.schedules.where((s) => !s.isDeleted).toList();
    _cachedActiveTodos = widget.todos.where((t) => !t.isDeleted).toList();
    _cachedAllTags = _allTagsFrom(_cachedActiveSchedules);
    _cachedActiveTagFilters =
        _selectedTags.where((t) => _cachedAllTags.contains(t)).toSet();

    final sitByName = <String, Situation>{};
    final sitByTag = <String, Situation>{};
    for (final s in widget.situations) {
      sitByName.putIfAbsent(s.name.trim(), () => s);
      sitByTag.putIfAbsent(s.tag.trim(), () => s);
    }
    _cachedSituationByName = sitByName;
    _cachedSituationByTag = sitByTag;

    _cachedFilteredSchedules = _cachedActiveTagFilters.isEmpty
        ? _cachedActiveSchedules
        : _cachedActiveSchedules.where((sc) {
            final scTags = sc.tags.isNotEmpty
                ? sc.tags
                : (sc.tag.trim().isNotEmpty
                    ? <String>[sc.tag.trim()]
                    : <String>[]);
            return scTags.any((t) => _cachedActiveTagFilters.contains(t.trim()));
          }).toList();
    _cachedVisibleTodos =
        _showTodosInCalendar ? _cachedActiveTodos : const <TodoItem>[];

    _weekLayoutCache.clear();
    _weekHolidayCache.clear();
  }

  @override
  bool get wantKeepAlive => true;

  List<Schedule> get _activeSchedules =>
      widget.schedules.where((s) => !s.isDeleted).toList();

  void _deleteTodo(TodoItem todo) {
    final snapshot = widget.todos
        .map((t) => t.copyWith(lastEditedTime: t.lastEditedTime))
        .toList();

    HapticFeedback.mediumImpact();
    setState(() {
      if (todo.googleTaskId != null && todo.googleTaskId!.isNotEmpty) {
        final idx = widget.todos.indexWhere((t) => t.id == todo.id);
        if (idx != -1) {
          widget.todos[idx] = todo.copyWith(
            isDeleted: true,
            lastEditedTime: DateTime.now(),
          );
        }
      } else {
        widget.todos.removeWhere((t) => t.id == todo.id);
      }
      _invalidateDerivedData();
    });
    widget.onTodosChanged?.call(widget.todos);

    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text("'${todo.title}' 할 일이 삭제되었습니다."),
        behavior: SnackBarBehavior.floating,
        action: SnackBarAction(
          label: '실행 취소',
          onPressed: () {
            HapticFeedback.lightImpact();
            setState(() {
              widget.todos
                ..clear()
                ..addAll(snapshot);
              _invalidateDerivedData();
            });
            widget.onTodosChanged?.call(widget.todos);
          },
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    final initialDay = widget.initialFocusedDay;
    if (initialDay != null) {
      final normalized =
          DateTime(initialDay.year, initialDay.month, initialDay.day);
      _focusedDay = normalized;
      _selectedDay = normalized;
    }
    if (widget.hasInitialViewState) {
      final savedStage = widget.initialHeightStage;
      if (savedStage != null) {
        for (final stage in _CalendarHeightStage.values) {
          if (stage.name == savedStage) {
            _heightStage = stage;
            break;
          }
        }
      }
      if (widget.initialSelectedTags != null) {
        _selectedTags
          ..clear()
          ..addAll(widget.initialSelectedTags!);
      }
      if (widget.initialShowTodos != null) {
        _showTodosInCalendar = widget.initialShowTodos!;
      }
    } else {
      _restoreCalendarViewState();
    }
  }

  @override
  void didUpdateWidget(covariant CalendarScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.schedules, oldWidget.schedules) ||
        !identical(widget.todos, oldWidget.todos) ||
        !identical(widget.situations, oldWidget.situations) ||
        widget.showHolidays != oldWidget.showHolidays ||
        !identical(widget.tagOrder, oldWidget.tagOrder)) {
      _invalidateDerivedData();
    }
  }

  @override
  void dispose() {
    _dragHeightNotifier.dispose();
    super.dispose();
  }

  Future<void> _restoreCalendarViewState() async {
    final savedStage = await _storage.loadCalendarHeightStage();
    final savedTags = await _storage.loadCalendarSelectedTags();
    final savedShowTodos = await _storage.loadCalendarShowTodos();
    if (!mounted) return;
    setState(() {
      if (savedStage != null) {
        for (final stage in _CalendarHeightStage.values) {
          if (stage.name == savedStage) {
            _heightStage = stage;
            break;
          }
        }
      }
      _selectedTags
        ..clear()
        ..addAll(savedTags);
      _showTodosInCalendar = savedShowTodos;
      _invalidateDerivedData();
    });
  }

  List<String> _allTagsFrom(List<Schedule> activeSchedules) {
    final tagSet = <String>{};
    for (final sc in activeSchedules) {
      for (final t in sc.tags) {
        final clean = t.trim();
        if (clean.isNotEmpty) tagSet.add(clean);
      }
      if (sc.tag.trim().isNotEmpty) {
        tagSet.add(sc.tag.trim());
      }
    }
    final ordered = <String>[];
    for (final t in widget.tagOrder) {
      if (tagSet.contains(t)) {
        ordered.add(t);
        tagSet.remove(t);
      }
    }
    ordered.addAll(tagSet);
    return ordered;
  }

  Situation? _findSituationForSchedule(Schedule sc) {
    final sitName = (sc.situationName ?? '').trim();
    if (sitName.isNotEmpty) {
      for (final s in widget.situations) {
        if (s.name.trim() == sitName) return s;
      }
    }
    final cleanTag = sc.tag.trim();
    if (cleanTag.isNotEmpty) {
      for (final s in widget.situations) {
        if (s.name.trim() == cleanTag || s.tag.trim() == cleanTag) return s;
      }
    }
    return null;
  }

  Situation? _findSituationForScheduleIndexed(
    Schedule sc,
    Map<String, Situation> situationByName,
    Map<String, Situation> situationByTag,
  ) {
    final sitName = (sc.situationName ?? '').trim();
    if (sitName.isNotEmpty) {
      final matched = situationByName[sitName];
      if (matched != null) return matched;
    }
    final cleanTag = sc.tag.trim();
    if (cleanTag.isNotEmpty) {
      return situationByName[cleanTag] ?? situationByTag[cleanTag];
    }
    return null;
  }

  List<Schedule> _getSchedulesForDayFrom(
    DateTime day,
    List<Schedule> activeSchedules,
    Set<String> activeTagFilters,
  ) {
    return activeSchedules.where((sc) {
      if (!sc.occursOn(day)) return false;

      // 태그 미선택 시 모든 일정(태그 없는 일정 포함) 표시
      if (activeTagFilters.isEmpty) return true;

      final scTags = sc.tags.isNotEmpty
          ? sc.tags
          : (sc.tag.trim().isNotEmpty ? <String>[sc.tag.trim()] : <String>[]);
      return scTags.any((t) => activeTagFilters.contains(t.trim()));
    }).toList()
      ..sort((a, b) {
        if (a.isMultiDay != b.isMultiDay) {
          return a.isMultiDay ? -1 : 1;
        }
        if (a.isAllDay != b.isAllDay) {
          return a.isAllDay ? -1 : 1;
        }
        return a.time.compareTo(b.time);
      });
  }

  List<TodoItem> _getTodosForDayFrom(
    DateTime day,
    List<TodoItem> activeTodos,
  ) {
    if (!_showTodosInCalendar) return const [];
    return activeTodos.where((todo) {
      if (todo.dueDate == null) return false;
      return todo.dueDate!.year == day.year &&
          todo.dueDate!.month == day.month &&
          todo.dueDate!.day == day.day;
    }).toList();
  }

  List<Schedule> get _searchedSchedules {
    final q = widget.searchQuery.trim().toLowerCase();
    if (q.isEmpty) return [];
    return _activeSchedules.where((sc) {
      final matchTitle = sc.title.toLowerCase().contains(q);
      final matchSit = (sc.situationName ?? '').toLowerCase().contains(q);
      final matchTag = sc.tags.any((t) => t.toLowerCase().contains(q)) ||
          sc.tag.toLowerCase().contains(q);
      final matchTime = sc.time.toLowerCase().contains(q);
      return matchTitle || matchSit || matchTag || matchTime;
    }).toList();
  }

  void _notifySchedules() {
    setState(_invalidateDerivedData);
    widget.onSchedulesChanged(widget.schedules);
  }

  List<Schedule> _cloneSchedulesSnapshot() {
    return widget.schedules
        .map((s) => s.copyWith(lastEditedTime: s.lastEditedTime))
        .toList();
  }

  void _removeOrSoftDeleteSchedule(Schedule schedule) {
    if (schedule.googleEventId != null && schedule.googleEventId!.isNotEmpty) {
      final idx = widget.schedules.indexWhere((s) => s.id == schedule.id);
      if (idx != -1) {
        widget.schedules[idx] = schedule.copyWith(
          isDeleted: true,
          lastEditedTime: DateTime.now(),
        );
      }
    } else {
      widget.schedules.removeWhere((s) => s.id == schedule.id);
    }
  }

  void _showUndoSnackBar(String message, List<Schedule> snapshot) {
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        action: SnackBarAction(
          label: '실행 취소',
          onPressed: () {
            HapticFeedback.lightImpact();
            setState(() {
              widget.schedules
                ..clear()
                ..addAll(snapshot);
              _invalidateDerivedData();
            });
            widget.onSchedulesChanged(widget.schedules);
          },
        ),
      ),
    );
  }

  Future<void> _deleteScheduleWithOptions(
    Schedule schedule,
    DateTime targetDay,
  ) async {
    final snapshot = _cloneSchedulesSnapshot();

    if (!schedule.isRepeating) {
      HapticFeedback.mediumImpact();
      setState(() => _removeOrSoftDeleteSchedule(schedule));
      _notifySchedules();
      _showUndoSnackBar("'${schedule.title}' 일정이 삭제되었습니다.", snapshot);
      return;
    }

    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('반복 일정 삭제'),
        content: Text(
          "'${schedule.title}' 일정은 반복 일정입니다.\n삭제 범위를 선택해 주세요.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'only_this'),
            child: const Text('이 일정만 삭제'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'this_and_following'),
            child: const Text('이 일정 및 이후 일정 삭제'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'all'),
            child: const Text(
              '전체 반복 일정 삭제',
              style: TextStyle(
                color: Colors.redAccent,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );

    if (choice == null || !mounted) return;
    HapticFeedback.mediumImpact();

    final normTargetDay = DateTime(targetDay.year, targetDay.month, targetDay.day);
    final occStart = schedule.occurrenceStartOn(normTargetDay) ?? normTargetDay;

    setState(() {
      if (choice == 'only_this') {
        final key = Schedule.dateKey(occStart);
        if (!schedule.excludedDates.contains(key)) {
          schedule.excludedDates.add(key);
          schedule.markUpdated();
        }
      } else if (choice == 'this_and_following') {
        final dayBefore = Schedule.addCalendarDays(occStart, -1);
        final startNorm = schedule.normalizedStartDate;
        if (dayBefore.isBefore(startNorm)) {
          _removeOrSoftDeleteSchedule(schedule);
        } else {
          schedule.repeatEndDate = dayBefore;
          schedule.repeatCount = null;
          schedule.markUpdated();
        }
      } else if (choice == 'all') {
        _removeOrSoftDeleteSchedule(schedule);
      }
    });

    _notifySchedules();
    _showUndoSnackBar('반복 일정 삭제가 반영되었습니다.', snapshot);
  }

  void _showScheduleDialog({DateTime? targetDate, Schedule? existing}) {
    final initialDay = targetDate ?? existing?.date ?? _selectedDay;
    DateTime startDate = DateTime(
      initialDay.year,
      initialDay.month,
      initialDay.day,
    );
    DateTime? endDate = existing?.normalizedEndDate;

    final titleController =
        TextEditingController(text: existing?.title ?? '');
    final tagInputController = TextEditingController();
    final intervalController = TextEditingController(
      text: (existing?.repeatInterval ?? 1).toString(),
    );
    final countController = TextEditingController(
      text: (existing?.repeatCount ?? 10).toString(),
    );

    String? selectedTime = existing != null && existing.isAllDay
        ? null
        : (existing?.time ?? '09:00');
    String? selectedEndTime =
        existing != null && existing.isAllDay ? null : existing?.endTime;
    String? selectedSituationName = existing?.situationName;
    final List<String> selectedTags = List<String>.from(existing?.tags ?? []);
    if (selectedTags.isEmpty &&
        existing != null &&
        existing.tag.trim().isNotEmpty) {
      selectedTags.add(existing.tag.trim());
    }

    int? prepMinutesBefore = existing?.prepMinutesBefore;
    ScheduleRepeatType repeatType =
        existing?.repeatType ?? ScheduleRepeatType.none;
    final List<int> repeatWeekdays = List<int>.from(
      existing?.repeatWeekdays.isNotEmpty == true
          ? existing!.repeatWeekdays
          : <int>[startDate.weekday],
    );

    // 'infinite' | 'endDate' | 'count'
    String repeatEndMode = 'infinite';
    if (existing?.repeatCount != null && existing!.repeatCount! > 0) {
      repeatEndMode = 'count';
    } else if (existing?.repeatEndDate != null) {
      repeatEndMode = 'endDate';
    }
    DateTime repeatEndDate =
        existing?.repeatEndDate ?? startDate.add(const Duration(days: 30));

    final tagPool = <String>{..._allTagsFrom(_activeSchedules), ...selectedTags};
    bool showAdvancedOptions = existing != null &&
        (selectedTags.isNotEmpty ||
            prepMinutesBefore != null ||
            repeatType != ScheduleRepeatType.none);

    showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final palette = ctx.bygoPalette;
            final summaryParts = <String>[
              if (selectedTags.isNotEmpty)
                selectedTags.map((t) => '#$t').join(' '),
              if (selectedTime != null && prepMinutesBefore != null)
                prepMinutesBefore! >= 60
                    ? '${prepMinutesBefore! ~/ 60}시간 전'
                    : '${prepMinutesBefore!}분 전',
              if (repeatType != ScheduleRepeatType.none) repeatType.unitLabel,
            ];
            final advancedSummary = summaryParts.isEmpty
                ? '태그 · 준비시간 · 반복'
                : summaryParts.join(' · ');

            return AlertDialog(
              title: Text(
                existing == null
                    ? '${startDate.month}월 ${startDate.day}일 일정 추가'
                    : '일정 수정',
              ),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 1. 외출 상황 체크리스트 연결 (단일 선택)
                      if (widget.situations.isNotEmpty) ...[
                        const Text(
                          '외출 상황 체크리스트 연결',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            ChoiceChip(
                              label: const Text('연결 안 함'),
                              selected: selectedSituationName == null ||
                                  selectedSituationName!.isEmpty,
                              onSelected: (_) {
                                HapticFeedback.selectionClick();
                                setDialogState(
                                    () => selectedSituationName = null);
                              },
                            ),
                            ...widget.situations.map((sit) {
                              final isSelected =
                                  selectedSituationName == sit.name;
                              return ChoiceChip(
                                avatar: Icon(
                                  sit.iconData,
                                  size: 16,
                                  color: isSelected ? Colors.white : sit.color,
                                ),
                                label: Text(sit.name),
                                selected: isSelected,
                                selectedColor: sit.color,
                                labelStyle: TextStyle(
                                  color: isSelected ? Colors.white : null,
                                  fontWeight: isSelected
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                ),
                                onSelected: (sel) {
                                  HapticFeedback.selectionClick();
                                  setDialogState(() {
                                    selectedSituationName =
                                        sel ? sit.name : null;
                                    if (sel &&
                                        titleController.text.trim().isEmpty) {
                                      titleController.text = sit.name;
                                    }
                                  });
                                },
                              );
                            }),
                          ],
                        ),
                        const SizedBox(height: 14),
                      ],

                      // 2. 일정 이름
                      TextField(
                        controller: titleController,
                        decoration: const InputDecoration(
                          labelText: '일정 이름 *',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // 3. 시작일 및 시간 선택 (시간 미지정 시 종일 일정)
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                final picked = await showDatePicker(
                                  context: ctx,
                                  initialDate: startDate,
                                  firstDate: DateTime(_minCalendarYear),
                                  lastDate: DateTime(_maxCalendarYear),
                                );
                                if (picked != null) {
                                  final normPicked = DateTime(
                                    picked.year,
                                    picked.month,
                                    picked.day,
                                  );
                                  setDialogState(() {
                                    if (endDate != null) {
                                      if (normPicked.isAfter(endDate!)) {
                                        final oldSpan =
                                            Schedule.calendarDayDiff(
                                          startDate,
                                          endDate!,
                                        );
                                        endDate = Schedule.addCalendarDays(
                                          normPicked,
                                          oldSpan,
                                        );
                                      } else if (normPicked
                                          .isAtSameMomentAs(endDate!)) {
                                        endDate = null;
                                      }
                                    }
                                    startDate = normPicked;
                                    if (repeatEndDate.isBefore(startDate)) {
                                      repeatEndDate = Schedule.addCalendarDays(
                                        startDate,
                                        30,
                                      );
                                    }
                                  });
                                }
                              },
                              icon: const Icon(Icons.calendar_today, size: 16),
                              label: Text(
                                '${startDate.year}.${startDate.month}.${startDate.day}',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                HapticFeedback.selectionClick();
                                final parts =
                                    (selectedTime ?? '09:00').split(':');
                                final initial = TimeOfDay(
                                  hour: int.tryParse(parts[0]) ?? 9,
                                  minute: parts.length > 1
                                      ? (int.tryParse(parts[1]) ?? 0)
                                      : 0,
                                );
                                final picked = await showTimePicker(
                                  context: ctx,
                                  initialTime: initial,
                                );
                                if (picked != null) {
                                  setDialogState(() {
                                    selectedTime =
                                        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
                                  });
                                }
                              },
                              icon: Icon(
                                selectedTime == null
                                    ? Icons.today
                                    : Icons.access_time,
                                size: 16,
                              ),
                              label: Text(
                                selectedTime == null
                                    ? '시간 미지정 (종일)'
                                    : '시간: $selectedTime',
                              ),
                            ),
                          ),
                          if (selectedTime != null)
                            IconButton(
                              tooltip: '시간 지우기 (종일 일정으로 변경)',
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () => setDialogState(() {
                                selectedTime = null;
                                selectedEndTime = null;
                                prepMinutesBefore = null;
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              key: const ValueKey('schedule_end_date_button'),
                              onPressed: () async {
                                HapticFeedback.selectionClick();
                                final picked = await showDatePicker(
                                  context: ctx,
                                  initialDate: endDate ?? startDate,
                                  firstDate: startDate,
                                  lastDate: DateTime(_maxCalendarYear),
                                );
                                if (picked != null) {
                                  final normPicked = DateTime(
                                    picked.year,
                                    picked.month,
                                    picked.day,
                                  );
                                  setDialogState(() {
                                    endDate = normPicked.isAfter(startDate)
                                        ? normPicked
                                        : null;
                                  });
                                }
                              },
                              icon: const Icon(
                                Icons.date_range_outlined,
                                size: 16,
                              ),
                              label: Text(
                                endDate == null
                                    ? '종료 날짜: 시작일과 동일'
                                    : '종료: ${endDate!.year}.${endDate!.month}.${endDate!.day} (${Schedule.calendarDayDiff(startDate, endDate!) + 1}일간)',
                              ),
                            ),
                          ),
                          if (endDate != null)
                            IconButton(
                              key: const ValueKey(
                                'schedule_end_date_clear_button',
                              ),
                              tooltip: '종료 날짜 지우기',
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () =>
                                  setDialogState(() => endDate = null),
                            ),
                        ],
                      ),
                      if (selectedTime != null) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () async {
                                  HapticFeedback.selectionClick();
                                  final startParts = selectedTime!.split(':');
                                  final defaultHour =
                                      ((int.tryParse(startParts[0]) ?? 9) + 1) %
                                          24;
                                  final defaultMinute = startParts.length > 1
                                      ? (int.tryParse(startParts[1]) ?? 0)
                                      : 0;
                                  final endParts = selectedEndTime?.split(':');
                                  final initial = TimeOfDay(
                                    hour: endParts != null
                                        ? (int.tryParse(endParts[0]) ??
                                            defaultHour)
                                        : defaultHour,
                                    minute: endParts != null &&
                                            endParts.length > 1
                                        ? (int.tryParse(endParts[1]) ??
                                            defaultMinute)
                                        : defaultMinute,
                                  );
                                  final picked = await showTimePicker(
                                    context: ctx,
                                    initialTime: initial,
                                  );
                                  if (picked != null) {
                                    setDialogState(() {
                                      selectedEndTime =
                                          '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
                                    });
                                  }
                                },
                                icon: const Icon(Icons.schedule, size: 16),
                                label: Text(
                                  selectedEndTime == null
                                      ? '종료 시간 (선택)'
                                      : '종료: $selectedEndTime',
                                ),
                              ),
                            ),
                            if (selectedEndTime != null)
                              IconButton(
                                tooltip: '종료 시간 지우기',
                                icon: const Icon(Icons.close, size: 18),
                                onPressed: () =>
                                    setDialogState(() => selectedEndTime = null),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 14),

                      Material(
                        color: palette.subtleSurface,
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          key: const ValueKey(
                            'schedule_advanced_options_toggle',
                          ),
                          borderRadius: BorderRadius.circular(10),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setDialogState(
                              () => showAdvancedOptions = !showAdvancedOptions,
                            );
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.tune,
                                  size: 16,
                                  color: palette.inkSecondary,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '상세 옵션',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: palette.inkPrimary,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    advancedSummary,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.right,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: palette.inkMuted,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  showAdvancedOptions
                                      ? Icons.keyboard_arrow_up
                                      : Icons.keyboard_arrow_down,
                                  size: 18,
                                  color: palette.inkMuted,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      if (showAdvancedOptions) ...[
                        const SizedBox(height: 14),
                        // 4. 다중 태그 선택 및 직접 추가
                        const Text(
                          '태그',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        if (tagPool.isNotEmpty) ...[
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: tagPool.map((t) {
                              final isSelected = selectedTags.contains(t);
                              return FilterChip(
                                label: Text('#$t'),
                                selected: isSelected,
                                onSelected: (sel) {
                                  HapticFeedback.selectionClick();
                                  setDialogState(() {
                                    if (sel) {
                                      selectedTags.add(t);
                                    } else {
                                      selectedTags.remove(t);
                                    }
                                  });
                                },
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 8),
                        ],
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: tagInputController,
                                decoration: const InputDecoration(
                                  hintText: '새 태그 입력',
                                  prefixText: '#',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                ),
                                onSubmitted: (val) {
                                  final clean =
                                      val.trim().replaceAll('#', '');
                                  if (clean.isNotEmpty) {
                                    setDialogState(() {
                                      tagPool.add(clean);
                                      if (!selectedTags.contains(clean)) {
                                        selectedTags.add(clean);
                                      }
                                      tagInputController.clear();
                                    });
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton.tonal(
                              onPressed: () {
                                final clean = tagInputController.text
                                    .trim()
                                    .replaceAll('#', '');
                                if (clean.isNotEmpty) {
                                  setDialogState(() {
                                    tagPool.add(clean);
                                    if (!selectedTags.contains(clean)) {
                                      selectedTags.add(clean);
                                    }
                                    tagInputController.clear();
                                  });
                                }
                              },
                              child: const Text('태그 추가'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // 5. 사전 준비시간 알림 설정 (시간 지정 일정일 때만 노출)
                        if (selectedTime != null) ...[
                          const Text(
                            '준비시간',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 6),
                          DropdownButtonFormField<int?>(
                            initialValue: prepMinutesBefore,
                            decoration: const InputDecoration(
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                            ),
                            items: const [
                              DropdownMenuItem(
                                  value: null, child: Text('설정 안 함')),
                              DropdownMenuItem(value: 10, child: Text('10분 전')),
                              DropdownMenuItem(value: 15, child: Text('15분 전')),
                              DropdownMenuItem(value: 30, child: Text('30분 전')),
                              DropdownMenuItem(value: 60, child: Text('1시간 전')),
                              DropdownMenuItem(
                                  value: 120, child: Text('2시간 전')),
                            ],
                            onChanged: (val) =>
                                setDialogState(() => prepMinutesBefore = val),
                          ),
                          const SizedBox(height: 14),
                        ],

                        // 6. 반복 설정 (n일/주/개월/년 + 요일 + 종료 조건)
                        const Text(
                          '반복 주기 설정',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            if (repeatType != ScheduleRepeatType.none) ...[
                              SizedBox(
                                width: 64,
                                child: TextField(
                                  controller: intervalController,
                                  keyboardType: TextInputType.number,
                                  textAlign: TextAlign.center,
                                  decoration: const InputDecoration(
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Expanded(
                              child:
                                  DropdownButtonFormField<ScheduleRepeatType>(
                                initialValue: repeatType,
                                decoration: const InputDecoration(
                                  border: OutlineInputBorder(),
                                  contentPadding: EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                ),
                                items: ScheduleRepeatType.values
                                    .map(
                                      (rt) => DropdownMenuItem(
                                        value: rt,
                                        child: Text(rt.unitLabel),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (val) {
                                  if (val != null) {
                                    setDialogState(() => repeatType = val);
                                  }
                                },
                              ),
                            ),
                          ],
                        ),

                        if (repeatType == ScheduleRepeatType.weekly) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 4,
                            children: List.generate(7, (index) {
                              final weekdayNum = index + 1;
                              final isSelected =
                                  repeatWeekdays.contains(weekdayNum);
                              return FilterChip(
                                label: Text(_weekdayLabels[index]),
                                selected: isSelected,
                                onSelected: (selected) {
                                  HapticFeedback.selectionClick();
                                  setDialogState(() {
                                    if (selected) {
                                      repeatWeekdays.add(weekdayNum);
                                      repeatWeekdays.sort();
                                    } else if (repeatWeekdays.length > 1) {
                                      repeatWeekdays.remove(weekdayNum);
                                    }
                                  });
                                },
                              );
                            }),
                          ),
                        ],

                        if (repeatType != ScheduleRepeatType.none) ...[
                          const SizedBox(height: 10),
                          DropdownButtonFormField<String>(
                            initialValue: repeatEndMode,
                            decoration: const InputDecoration(
                              labelText: '반복 종료 조건',
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'infinite',
                                child: Text('계속 반복'),
                              ),
                              DropdownMenuItem(
                                value: 'endDate',
                                child: Text('종료일 지정'),
                              ),
                              DropdownMenuItem(
                                value: 'count',
                                child: Text('반복 횟수(N회) 지정'),
                              ),
                            ],
                            onChanged: (val) {
                              if (val != null) {
                                setDialogState(() => repeatEndMode = val);
                              }
                            },
                          ),
                          if (repeatEndMode == 'endDate') ...[
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: () async {
                                final picked = await showDatePicker(
                                  context: ctx,
                                  initialDate: repeatEndDate,
                                  firstDate: startDate,
                                  lastDate: DateTime(_maxCalendarYear),
                                );
                                if (picked != null) {
                                  setDialogState(() => repeatEndDate = picked);
                                }
                              },
                              icon: const Icon(Icons.event_busy, size: 16),
                              label: Text(
                                '종료일: ${repeatEndDate.year}.${repeatEndDate.month}.${repeatEndDate.day}',
                              ),
                            ),
                          ] else if (repeatEndMode == 'count') ...[
                            const SizedBox(height: 8),
                            TextField(
                              controller: countController,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: '총 반복 횟수 (회)',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ],
                        ],
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                if (existing != null)
                  TextButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _deleteScheduleWithOptions(existing, _selectedDay);
                    },
                    icon: const Icon(
                      Icons.delete_outline,
                      color: Colors.redAccent,
                      size: 18,
                    ),
                    label: const Text(
                      '삭제',
                      style: TextStyle(color: Colors.redAccent),
                    ),
                  ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('취소'),
                ),
                FilledButton(
                  onPressed: () async {
                    final title = titleController.text.trim();
                    if (title.isEmpty) return;

                    final parsedInterval =
                        (int.tryParse(intervalController.text.trim()) ?? 1)
                            .clamp(1, 365);
                    final parsedCount = repeatEndMode == 'count'
                        ? (int.tryParse(countController.text.trim()) ?? 1)
                            .clamp(1, 999)
                        : null;
                    final finalEndDate =
                        repeatEndMode == 'endDate' ? repeatEndDate : null;
                    final finalWeekdays =
                        repeatType == ScheduleRepeatType.weekly
                            ? List<int>.from(repeatWeekdays)
                            : <int>[];

                    HapticFeedback.mediumImpact();

                    final isAllDay = selectedTime == null;
                    final effectiveTime =
                        selectedTime ?? (existing?.time ?? '00:00');
                    final effectiveEndTime = isAllDay ? null : selectedEndTime;
                    final effectivePrep =
                        isAllDay ? null : prepMinutesBefore;
                    final effectiveEndDate =
                        (endDate != null && endDate!.isAfter(startDate))
                            ? endDate
                            : null;
                    final newSpanDays = effectiveEndDate != null
                        ? Schedule.calendarDayDiff(startDate, effectiveEndDate)
                        : 0;

                    if (existing == null) {
                      final created = Schedule(
                        id: DateTime.now().microsecondsSinceEpoch.toString(),
                        date: startDate,
                        endDate: effectiveEndDate,
                        title: title,
                        time: effectiveTime,
                        endTime: effectiveEndTime,
                        tags: selectedTags,
                        situationName: selectedSituationName,
                        repeatType: repeatType,
                        repeatInterval: parsedInterval,
                        repeatWeekdays: finalWeekdays,
                        repeatEndDate: finalEndDate,
                        repeatCount: parsedCount,
                        prepMinutesBefore: effectivePrep,
                        isAllDay: isAllDay,
                        lastEditedTime: DateTime.now(),
                      );
                      widget.schedules.add(created);
                      widget.onScheduleSavedOrUpdated?.call(created);
                      _notifySchedules();
                      if (ctx.mounted) Navigator.pop(ctx);
                      return;
                    }

                    if (!existing.isRepeating) {
                      final situationChanged =
                          existing.situationName != selectedSituationName;
                      final oldStartKey =
                          Schedule.dateKey(existing.normalizedStartDate);
                      final newStartKey = Schedule.dateKey(startDate);
                      if (situationChanged) {
                        existing.checkedItemIdsByDate.clear();
                      } else if (oldStartKey != newStartKey &&
                          existing.checkedItemIdsByDate
                              .containsKey(oldStartKey)) {
                        existing.checkedItemIdsByDate[newStartKey] =
                            List<String>.from(
                          existing.checkedItemIdsByDate.remove(oldStartKey)!,
                        );
                      }
                      existing.date = startDate;
                      existing.endDate = effectiveEndDate;
                      existing.title = title;
                      existing.time = effectiveTime;
                      existing.endTime = effectiveEndTime;
                      existing.tags = List<String>.from(selectedTags);
                      existing.situationName = selectedSituationName;
                      existing.repeatType = repeatType;
                      existing.repeatInterval = parsedInterval;
                      existing.repeatWeekdays = finalWeekdays;
                      existing.repeatEndDate = finalEndDate;
                      existing.repeatCount = parsedCount;
                      existing.prepMinutesBefore = effectivePrep;
                      existing.isAllDay = isAllDay;
                      existing.markUpdated();
                      widget.onScheduleSavedOrUpdated?.call(existing);
                      _notifySchedules();
                      if (ctx.mounted) Navigator.pop(ctx);
                      return;
                    }

                    // 기존 반복 일정 수정 시 범위 선택 다이얼로그
                    final editScope = await showDialog<String>(
                      context: ctx,
                      builder: (scopeCtx) => AlertDialog(
                        title: const Text('반복 일정 수정'),
                        content: const Text('변경 사항을 적용할 범위를 선택해 주세요.'),
                        actions: [
                          TextButton(
                            onPressed: () =>
                                Navigator.pop(scopeCtx, 'only_this'),
                            child: const Text('이 일정만 변경'),
                          ),
                          TextButton(
                            onPressed: () =>
                                Navigator.pop(scopeCtx, 'this_and_following'),
                            child: const Text('이 일정 및 이후 일정 변경'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(scopeCtx, 'all'),
                            child: const Text(
                              '전체 반복 일정 변경',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                    );

                    if (editScope == null) return;

                    final normSelectedDay = DateTime(
                      _selectedDay.year,
                      _selectedDay.month,
                      _selectedDay.day,
                    );
                    final occStart =
                        existing.occurrenceStartOn(normSelectedDay) ??
                            normSelectedDay;

                    if (editScope == 'only_this') {
                      final key = Schedule.dateKey(occStart);
                      if (!existing.excludedDates.contains(key)) {
                        existing.excludedDates.add(key);
                        existing.markUpdated();
                      }
                      final detachedChecked =
                          selectedSituationName == existing.situationName &&
                                  existing.checkedItemIdsByDate.containsKey(key)
                              ? <String, List<String>>{
                                  key: List<String>.from(
                                    existing.checkedItemIdsByDate[key]!,
                                  ),
                                }
                              : null;
                      final singleEndDate = newSpanDays > 0
                          ? Schedule.addCalendarDays(occStart, newSpanDays)
                          : null;
                      final single = Schedule(
                        id: DateTime.now().microsecondsSinceEpoch.toString(),
                        date: occStart,
                        endDate: singleEndDate,
                        title: title,
                        time: effectiveTime,
                        endTime: effectiveEndTime,
                        tags: selectedTags,
                        situationName: selectedSituationName,
                        repeatType: ScheduleRepeatType.none,
                        prepMinutesBefore: effectivePrep,
                        isAllDay: isAllDay,
                        checkedItemIdsByDate: detachedChecked,
                        lastEditedTime: DateTime.now(),
                      );
                      widget.schedules.add(single);
                      widget.onScheduleSavedOrUpdated?.call(single);
                    } else if (editScope == 'this_and_following') {
                      final selectedKey = Schedule.dateKey(occStart);
                      final dayBefore = Schedule.addCalendarDays(occStart, -1);
                      existing.repeatEndDate = dayBefore;
                      existing.repeatCount = null;
                      existing.markUpdated();

                      final splitChecked =
                          selectedSituationName == existing.situationName
                              ? <String, List<String>>{
                                  for (final entry
                                      in existing.checkedItemIdsByDate.entries)
                                    if (entry.key.compareTo(selectedKey) >= 0)
                                      entry.key: List<String>.from(entry.value),
                                }
                              : null;
                      final splitEndDate = newSpanDays > 0
                          ? Schedule.addCalendarDays(occStart, newSpanDays)
                          : null;
                      final split = Schedule(
                        id: DateTime.now().microsecondsSinceEpoch.toString(),
                        date: occStart,
                        endDate: splitEndDate,
                        title: title,
                        time: effectiveTime,
                        endTime: effectiveEndTime,
                        tags: selectedTags,
                        situationName: selectedSituationName,
                        repeatType: repeatType,
                        repeatInterval: parsedInterval,
                        repeatWeekdays: finalWeekdays,
                        repeatEndDate: finalEndDate,
                        repeatCount: parsedCount,
                        prepMinutesBefore: effectivePrep,
                        isAllDay: isAllDay,
                        checkedItemIdsByDate: splitChecked,
                        lastEditedTime: DateTime.now(),
                      );
                      widget.schedules.add(split);
                      widget.onScheduleSavedOrUpdated?.call(split);
                    } else {
                      final situationChanged =
                          existing.situationName != selectedSituationName;
                      existing.date = startDate;
                      existing.endDate = effectiveEndDate;
                      existing.title = title;
                      existing.time = effectiveTime;
                      existing.endTime = effectiveEndTime;
                      existing.tags = List<String>.from(selectedTags);
                      existing.situationName = selectedSituationName;
                      if (situationChanged) {
                        existing.checkedItemIdsByDate.clear();
                      }
                      existing.repeatType = repeatType;
                      existing.repeatInterval = parsedInterval;
                      existing.repeatWeekdays = finalWeekdays;
                      existing.repeatEndDate = finalEndDate;
                      existing.repeatCount = parsedCount;
                      existing.prepMinutesBefore = effectivePrep;
                      existing.isAllDay = isAllDay;
                      existing.markUpdated();
                      widget.onScheduleSavedOrUpdated?.call(existing);
                    }

                    _notifySchedules();
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: const Text('저장'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showMonthYearPickerSheet(DateTime initialFocusedDay) async {
    HapticFeedback.selectionClick();
    final now = DateTime.now();
    int displayYear =
        initialFocusedDay.year.clamp(_minCalendarYear, _maxCalendarYear);
    bool isSelectingYear = false;
    final totalYearPages =
        ((_maxCalendarYear - _minCalendarYear + 1) / _yearsPerGridPage).ceil();
    int yearPageIndex =
        ((displayYear - _minCalendarYear) ~/ _yearsPerGridPage)
            .clamp(0, totalYearPages - 1);
    final yearPageController = PageController(initialPage: yearPageIndex);

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final scheme = Theme.of(ctx).colorScheme;
            final palette = ctx.bygoPalette;
            final pageStartYear =
                _minCalendarYear + (yearPageIndex * _yearsPerGridPage);
            final pageEndYear =
                (pageStartYear + _yearsPerGridPage - 1).clamp(
              _minCalendarYear,
              _maxCalendarYear,
            );
            final canGoPrev = isSelectingYear
                ? yearPageIndex > 0
                : displayYear > _minCalendarYear;
            final canGoNext = isSelectingYear
                ? yearPageIndex < totalYearPages - 1
                : displayYear < _maxCalendarYear;

            return SafeArea(
              top: false,
              child: Padding(
                key: const ValueKey('month_year_picker_sheet'),
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        IconButton(
                          key: const ValueKey('month_year_prev_year_button'),
                          tooltip: isSelectingYear ? '이전 연도 범위' : '이전 연도',
                          onPressed: canGoPrev
                              ? () {
                                  HapticFeedback.selectionClick();
                                  if (isSelectingYear) {
                                    yearPageController.previousPage(
                                      duration:
                                          const Duration(milliseconds: 220),
                                      curve: Curves.easeOutCubic,
                                    );
                                  } else {
                                    setSheetState(() {
                                      displayYear--;
                                      yearPageIndex =
                                          (displayYear - _minCalendarYear) ~/
                                              _yearsPerGridPage;
                                    });
                                  }
                                }
                              : null,
                          icon: const Icon(Icons.chevron_left),
                        ),
                        InkWell(
                          key: const ValueKey('month_year_toggle_year_button'),
                          borderRadius: BorderRadius.circular(10),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setSheetState(() {
                              isSelectingYear = !isSelectingYear;
                              if (isSelectingYear) {
                                yearPageIndex =
                                    ((displayYear - _minCalendarYear) ~/
                                            _yearsPerGridPage)
                                        .clamp(0, totalYearPages - 1);
                              }
                            });
                            if (isSelectingYear) {
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (yearPageController.hasClients) {
                                  yearPageController.jumpToPage(yearPageIndex);
                                }
                              });
                            }
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  isSelectingYear
                                      ? '$pageStartYear–$pageEndYear'
                                      : '$displayYear년',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                    color: palette.inkPrimary,
                                    letterSpacing: -0.3,
                                  ),
                                ),
                                const SizedBox(width: 2),
                                Icon(
                                  isSelectingYear
                                      ? Icons.keyboard_arrow_up
                                      : Icons.keyboard_arrow_down,
                                  size: 20,
                                  color: palette.inkSecondary,
                                ),
                              ],
                            ),
                          ),
                        ),
                        IconButton(
                          key: const ValueKey('month_year_next_year_button'),
                          tooltip: isSelectingYear ? '다음 연도 범위' : '다음 연도',
                          onPressed: canGoNext
                              ? () {
                                  HapticFeedback.selectionClick();
                                  if (isSelectingYear) {
                                    yearPageController.nextPage(
                                      duration:
                                          const Duration(milliseconds: 220),
                                      curve: Curves.easeOutCubic,
                                    );
                                  } else {
                                    setSheetState(() {
                                      displayYear++;
                                      yearPageIndex =
                                          (displayYear - _minCalendarYear) ~/
                                              _yearsPerGridPage;
                                    });
                                  }
                                }
                              : null,
                          icon: const Icon(Icons.chevron_right),
                        ),
                        const Spacer(),
                        TextButton(
                          key: const ValueKey('month_year_this_month_button'),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            final clampedYear =
                                now.year.clamp(_minCalendarYear, _maxCalendarYear);
                            Navigator.pop(ctx);
                            setState(() {
                              _focusedDay =
                                  DateTime(clampedYear, now.month, now.day);
                            });
                          },
                          style: TextButton.styleFrom(
                            foregroundColor: scheme.primary,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: const Text(
                            '이번 달',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (!isSelectingYear)
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: 12,
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 1.9,
                        ),
                        itemBuilder: (context, index) {
                          final month = index + 1;
                          final isFocusedMonth =
                              displayYear == _focusedDay.year &&
                                  month == _focusedDay.month;
                          final isCurrentMonth =
                              displayYear == now.year && month == now.month;

                          return Material(
                            color: isFocusedMonth
                                ? scheme.primary
                                : palette.subtleSurface,
                            borderRadius: BorderRadius.circular(12),
                            child: InkWell(
                              key: ValueKey('month_year_month_$month'),
                              borderRadius: BorderRadius.circular(12),
                              onTap: () {
                                HapticFeedback.selectionClick();
                                Navigator.pop(ctx);
                                setState(() {
                                  _focusedDay = DateTime(displayYear, month, 1);
                                });
                              },
                              child: Container(
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(12),
                                  border: (!isFocusedMonth && isCurrentMonth)
                                      ? Border.all(
                                          color: scheme.primary,
                                          width: 1.4,
                                        )
                                      : null,
                                ),
                                child: Text(
                                  '$month월',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight:
                                        (isFocusedMonth || isCurrentMonth)
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                    color: isFocusedMonth
                                        ? scheme.onPrimary
                                        : (isCurrentMonth
                                            ? scheme.primary
                                            : palette.inkPrimary),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      )
                    else
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            height: 208,
                            child: PageView.builder(
                              key: const ValueKey('month_year_year_pager'),
                              controller: yearPageController,
                              itemCount: totalYearPages,
                              onPageChanged: (page) {
                                setSheetState(() => yearPageIndex = page);
                              },
                              itemBuilder: (context, pageIdx) {
                                final startY = _minCalendarYear +
                                    (pageIdx * _yearsPerGridPage);
                                return GridView.builder(
                                  physics: const NeverScrollableScrollPhysics(),
                                  itemCount: _yearsPerGridPage,
                                  gridDelegate:
                                      const SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 4,
                                    mainAxisSpacing: 8,
                                    crossAxisSpacing: 8,
                                    mainAxisExtent: 46,
                                  ),
                                  itemBuilder: (context, index) {
                                    final year = startY + index;
                                    final isSelectedYear = year == displayYear;
                                    final isCurrentYear = year == now.year;

                                    return Material(
                                      color: isSelectedYear
                                          ? scheme.primary
                                          : palette.subtleSurface,
                                      borderRadius: BorderRadius.circular(12),
                                      child: InkWell(
                                        key: ValueKey('month_year_year_$year'),
                                        borderRadius: BorderRadius.circular(12),
                                        onTap: () {
                                          HapticFeedback.selectionClick();
                                          setSheetState(() {
                                            displayYear = year;
                                            isSelectingYear = false;
                                          });
                                        },
                                        child: Container(
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            border: (!isSelectedYear &&
                                                    isCurrentYear)
                                                ? Border.all(
                                                    color: scheme.primary,
                                                    width: 1.4,
                                                  )
                                                : null,
                                          ),
                                          child: Text(
                                            '$year',
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: (isSelectedYear ||
                                                      isCurrentYear)
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: isSelectedYear
                                                  ? scheme.onPrimary
                                                  : (isCurrentYear
                                                      ? scheme.primary
                                                      : palette.inkPrimary),
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                );
                              },
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: List.generate(totalYearPages, (idx) {
                              final active = idx == yearPageIndex;
                              return AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                margin:
                                    const EdgeInsets.symmetric(horizontal: 3),
                                width: active ? 16 : 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: active
                                      ? scheme.primary
                                      : palette.hairline,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              );
                            }),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    yearPageController.dispose();
  }

  void _showLinkedChecklistSheet(
    Schedule schedule,
    Situation situation,
    DateTime targetDate,
  ) {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final validItemIds = situation.items.map((e) => e.id).toList();
            final total = validItemIds.length;
            final checked =
                schedule.checkedCountForDate(targetDate, validItemIds);
            final progress =
                schedule.checklistProgressForDate(targetDate, validItemIds);
            final isComplete =
                schedule.isChecklistCompleteForDate(targetDate, validItemIds);
            final activeColor = isComplete ? Colors.green : situation.color;

            void refreshBoth() {
              setSheetState(() {});
              _notifySchedules();
            }

            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.65,
              minChildSize: 0.4,
              maxChildSize: 0.9,
              builder: (_, scrollController) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            backgroundColor:
                                activeColor.withValues(alpha: 0.15),
                            child: Icon(
                              isComplete ? Icons.verified : situation.iconData,
                              color: activeColor,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${schedule.title} (${schedule.rangeDisplayTextForDay(targetDate)})',
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  isComplete
                                      ? '외출 준비 완료! 🎉'
                                      : '${situation.name} 체크리스트 현황: $checked / $total개 (${(progress * 100).round()}%)',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: isComplete
                                        ? Colors.green
                                        : Colors.grey.shade600,
                                    fontWeight: isComplete
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (total > 0)
                            FilledButton.tonalIcon(
                              onPressed: () {
                                final nextState = !isComplete;
                                if (nextState) {
                                  HapticFeedback.heavyImpact();
                                } else {
                                  HapticFeedback.lightImpact();
                                }
                                schedule.setAllChecklistItemsChecked(
                                  targetDate,
                                  validItemIds,
                                  nextState,
                                );
                                refreshBoth();
                              },
                              icon: Icon(
                                isComplete
                                    ? Icons.restart_alt
                                    : Icons.done_all,
                                size: 18,
                              ),
                              label: Text(isComplete ? '전체 해제' : '전체 체크'),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TweenAnimationBuilder<double>(
                        tween: Tween<double>(begin: 0, end: progress),
                        duration: const Duration(milliseconds: 250),
                        builder: (context, value, _) {
                          return ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: LinearProgressIndicator(
                              value: value,
                              minHeight: 8,
                              backgroundColor:
                                  Colors.grey.withValues(alpha: 0.2),
                              valueColor:
                                  AlwaysStoppedAnimation<Color>(activeColor),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 12),
                      Expanded(
                        child: situation.items.isEmpty
                            ? const Center(
                                child: Text(
                                  '등록된 체크리스트 항목이 없습니다. [상황·체크리스트] 탭에서 추가해 보세요.',
                                ),
                              )
                            : ListView.builder(
                                controller: scrollController,
                                itemCount: situation.items.length,
                                itemBuilder: (context, idx) {
                                  final item = situation.items[idx];
                                  final isItemChecked = schedule
                                      .isChecklistItemChecked(
                                          targetDate, item.id);
                                  return CheckboxListTile(
                                    key: ValueKey(
                                        'sheet_${schedule.id}_${schedule.checklistDateKeyFor(targetDate)}_${item.id}'),
                                    checkboxShape: const CircleBorder(),
                                    value: isItemChecked,
                                    activeColor: activeColor,
                                    controlAffinity:
                                        ListTileControlAffinity.leading,
                                    title: Text(
                                      item.name,
                                      style: TextStyle(
                                        decoration: isItemChecked
                                            ? TextDecoration.lineThrough
                                            : null,
                                        color: isItemChecked
                                            ? Colors.grey
                                            : null,
                                      ),
                                    ),
                                    onChanged: (val) {
                                      schedule.setChecklistItemChecked(
                                        targetDate,
                                        item.id,
                                        val ?? false,
                                      );
                                      if (schedule.isChecklistCompleteForDate(
                                          targetDate, validItemIds)) {
                                        HapticFeedback.heavyImpact();
                                      } else {
                                        HapticFeedback.lightImpact();
                                      }
                                      refreshBoth();
                                    },
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildCalendarDayCell(
    BuildContext context,
    DateTime day,
    DateTime focusedDay,
    ColorScheme scheme, {
    required List<Schedule> filteredSchedules,
    required List<TodoItem> activeTodos,
    required Map<String, Situation> situationByName,
    required Map<String, Situation> situationByTag,
    required Map<String, CalendarWeekLayout> weekLayoutCache,
    required Map<String, bool> weekHolidayCache,
  }) {
    final palette = context.bygoPalette;
    final normDay = DateTime(day.year, day.month, day.day);
    final isToday = isSameDay(day, DateTime.now());
    final isSelected = isSameDay(day, _selectedDay);
    final isOutside = day.month != focusedDay.month;
    final isWeekend =
        day.weekday == DateTime.saturday || day.weekday == DateTime.sunday;
    final holiday = widget.showHolidays
        ? KoreanHolidayService.instance.getHoliday(day)
        : null;
    final holidayRed = palette.holidayRed;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selectedBg = holiday != null
        ? palette.holidayBg
        : scheme.primary.withValues(alpha: isDark ? 0.24 : 0.13);

    final col = normDay.weekday % 7; // 0(일) ~ 6(토)
    final weekStart = Schedule.addCalendarDays(normDay, -col);
    final weekKey = Schedule.dateKey(weekStart);

    final weekLayout = weekLayoutCache.putIfAbsent(
      weekKey,
      () => CalendarWeekLayout.compute(
        weekStart: weekStart,
        schedules: filteredSchedules,
        todos: activeTodos,
      ),
    );
    final weekHasHoliday = weekHolidayCache.putIfAbsent(
      weekKey,
      () =>
          widget.showHolidays &&
          weekLayout.weekDays
              .any((d) => KoreanHolidayService.instance.getHoliday(d) != null),
    );

    const double dateRowHeight = 16.0;
    const double holidayRowHeight = 10.5;
    const double badgeHeight = 12.0;
    const double badgeGap = 1.0;
    const double moreLineHeight = 9.0;
    // DecoratedBox 상단 선(0.0, border는 내부를 밀지 않음) + margin(1.0) + (border+padding 합산 2.0) = 3.0px
    const double cellContentTopOffset = 3.0;

    return LayoutBuilder(
      builder: (context, outerConstraints) {
        final cellW = outerConstraints.maxWidth;
        final cellH = outerConstraints.maxHeight;

        final dateText = Text(
          '${day.day}',
          key: ValueKey('calendar_day_text_${day.year}_${day.month}_${day.day}'),
          maxLines: 1,
          textAlign: TextAlign.center,
          textScaler: MediaQuery.textScalerOf(context).clamp(
            maxScaleFactor: 1.15,
          ),
          style: TextStyle(
            fontSize: 11.5,
            height: 1.15,
            fontWeight: (isToday || isSelected || holiday != null)
                ? FontWeight.w700
                : FontWeight.w500,
            color: holiday != null
                ? (isOutside ? holidayRed.withValues(alpha: 0.4) : holidayRed)
                : isOutside
                    ? palette.inkMuted.withValues(alpha: 0.4)
                    : isToday
                        ? scheme.primary
                        : isSelected
                            ? scheme.primary
                            : isWeekend
                                ? palette.inkSecondary
                                : palette.inkPrimary,
          ),
        );

        final cellDecoration = DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: palette.hairline, width: 0.7),
            ),
          ),
          child: AnimatedContainer(
            key: ValueKey('calendar_cell_${day.year}_${day.month}_${day.day}'),
            width: double.infinity,
            height: double.infinity,
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOut,
            margin: const EdgeInsets.symmetric(horizontal: 1.0, vertical: 1.0),
            padding: isToday
                ? const EdgeInsets.fromLTRB(0.0, 0.4, 0.0, 0.0)
                : const EdgeInsets.fromLTRB(1.5, 2.0, 1.5, 1.0),
            decoration: BoxDecoration(
              shape: BoxShape.rectangle,
              borderRadius: BorderRadius.circular(8.0),
              color: isSelected
                  ? selectedBg
                  : selectedBg.withValues(alpha: 0.0),
              border: isToday
                  ? Border.all(color: scheme.primary, width: 1.6)
                  : null,
            ),
            child: cellH < 21.0
                ? Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: dateText,
                    ),
                  )
                : _buildCellInnerContent(
                    day: day,
                    dateText: dateText,
                    holiday: holiday,
                    holidayRed: holidayRed,
                    isOutside: isOutside,
                    cellH: cellH,
                    dateRowHeight: dateRowHeight,
                    holidayRowHeight: holidayRowHeight,
                    cellContentTopOffset: cellContentTopOffset,
                    badgeHeight: badgeHeight,
                    badgeGap: badgeGap,
                    moreLineHeight: moreLineHeight,
                    col: col,
                    weekHasHoliday: weekHasHoliday,
                    weekLayout: weekLayout,
                    scheme: scheme,
                    situationByName: situationByName,
                    situationByTag: situationByTag,
                  ),
          ),
        );

        if (cellH < 21.0) {
          return cellDecoration;
        }

        final canShowHoliday = cellH >= 33.0;
        final reserveHolidayRow = canShowHoliday &&
            weekHasHoliday &&
            (holiday != null || weekLayout.hasMultiDaySpan);
        final eventAreaTop = cellContentTopOffset +
            dateRowHeight +
            (reserveHolidayRow ? holidayRowHeight : 0.0);
        final eventAvailableHeight = cellH - eventAreaTop - 2.6;

        if (eventAvailableHeight < badgeHeight) {
          return cellDecoration;
        }

        final maxLanes = ((eventAvailableHeight + badgeGap) /
                (badgeHeight + badgeGap))
            .floor();
        final visibleLanes = _computeVisibleLanesForWeek(
          weekLayout: weekLayout,
          maxLanes: maxLanes,
          eventAvailableHeight: eventAvailableHeight,
          badgeHeight: badgeHeight,
          badgeGap: badgeGap,
          moreLineHeight: moreLineHeight,
        );

        final endingBars = weekLayout
            .multiDayEndingAt(col)
            .where((p) => p.lane < visibleLanes)
            .toList();

        if (endingBars.isEmpty) {
          return RepaintBoundary(child: cellDecoration);
        }

        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(child: RepaintBoundary(child: cellDecoration)),
            ...endingBars.map(
              (placed) => _buildSpanningBarOverlay(
                placed: placed,
                weekLayout: weekLayout,
                weekStart: weekStart,
                focusedDay: focusedDay,
                cellW: cellW,
                eventAreaTop: eventAreaTop,
                badgeHeight: badgeHeight,
                badgeGap: badgeGap,
                scheme: scheme,
                situationByName: situationByName,
                situationByTag: situationByTag,
              ),
            ),
          ],
        );
      },
    );
  }

  int _computeVisibleLanesForWeek({
    required CalendarWeekLayout weekLayout,
    required int maxLanes,
    required double eventAvailableHeight,
    required double badgeHeight,
    required double badgeGap,
    required double moreLineHeight,
  }) {
    if (maxLanes <= 0) return 0;
    if (!weekLayout.hasMultiDaySpan || maxLanes < 2) return maxLanes;

    final usedHeight = maxLanes * badgeHeight + (maxLanes - 1) * badgeGap;
    final leftoverHeight = eventAvailableHeight - usedHeight;
    if (leftoverHeight >= moreLineHeight + badgeGap) return maxLanes;

    for (int c = 0; c < 7; c++) {
      final overflow = weekLayout.overflowCount(c, maxLanes);
      if (overflow <= 0) continue;
      final lastSlot = weekLayout.slotsAt(c)[maxLanes - 1];
      if (lastSlot != null && lastSlot.segment.isMultiDay) {
        return maxLanes - 1;
      }
    }
    return maxLanes;
  }

  Widget _buildCellInnerContent({
    required DateTime day,
    required Widget dateText,
    required KoreanHoliday? holiday,
    required Color holidayRed,
    required bool isOutside,
    required double cellH,
    required double dateRowHeight,
    required double holidayRowHeight,
    required double cellContentTopOffset,
    required double badgeHeight,
    required double badgeGap,
    required double moreLineHeight,
    required int col,
    required bool weekHasHoliday,
    required CalendarWeekLayout weekLayout,
    required ColorScheme scheme,
    required Map<String, Situation> situationByName,
    required Map<String, Situation> situationByTag,
  }) {
    final canShowHoliday = cellH >= 33.0;
    final reserveHolidayRow = canShowHoliday &&
        weekHasHoliday &&
        (holiday != null || weekLayout.hasMultiDaySpan);
    final eventAreaTop = cellContentTopOffset +
        dateRowHeight +
        (reserveHolidayRow ? holidayRowHeight : 0.0);
    final eventAvailableHeight = cellH - eventAreaTop - 2.6;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: dateRowHeight,
          child: Center(child: dateText),
        ),
        if (holiday != null && canShowHoliday)
          SizedBox(
            height: holidayRowHeight,
            child: Center(
              child: Text(
                holiday.shortName,
                key: ValueKey(
                  'calendar_holiday_text_${day.year}_${day.month}_${day.day}',
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                textScaler: MediaQuery.textScalerOf(context).clamp(
                  maxScaleFactor: 1.05,
                ),
                style: TextStyle(
                  fontSize: 8.0,
                  height: 1.1,
                  fontWeight: FontWeight.w600,
                  color: isOutside
                      ? holidayRed.withValues(alpha: 0.45)
                      : holidayRed,
                ),
              ),
            ),
          )
        else if (reserveHolidayRow)
          SizedBox(height: holidayRowHeight),
        Expanded(
          child: _buildCellLaneColumn(
            col: col,
            weekLayout: weekLayout,
            availableHeight: eventAvailableHeight,
            badgeHeight: badgeHeight,
            badgeGap: badgeGap,
            moreLineHeight: moreLineHeight,
            scheme: scheme,
            isOutside: isOutside,
            situationByName: situationByName,
            situationByTag: situationByTag,
          ),
        ),
      ],
    );
  }

  Widget _buildCellLaneColumn({
    required int col,
    required CalendarWeekLayout weekLayout,
    required double availableHeight,
    required double badgeHeight,
    required double badgeGap,
    required double moreLineHeight,
    required ColorScheme scheme,
    required bool isOutside,
    required Map<String, Situation> situationByName,
    required Map<String, Situation> situationByTag,
  }) {
    final covering = weekLayout.allCovering(col);
    if (covering.isEmpty) {
      return const SizedBox.shrink();
    }

    if (availableHeight < badgeHeight) {
      if (availableHeight < 5.0) {
        return const SizedBox.shrink();
      }
      return Center(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: covering.take(4).map((placed) {
            Color dotColor = scheme.primary;
            final sc = placed.segment.schedule;
            if (sc != null) {
              dotColor = _findSituationForScheduleIndexed(
                    sc,
                    situationByName,
                    situationByTag,
                  )?.color ??
                  scheme.primary;
            } else if (placed.segment.todo != null) {
              dotColor = Colors.teal;
            }
            return Container(
              margin: const EdgeInsets.symmetric(horizontal: 1.0),
              width: 4.0,
              height: 4.0,
              decoration: BoxDecoration(
                color: isOutside ? dotColor.withValues(alpha: 0.5) : dotColor,
                shape: BoxShape.circle,
              ),
            );
          }).toList(),
        ),
      );
    }

    final maxLanes =
        ((availableHeight + badgeGap) / (badgeHeight + badgeGap)).floor();
    final visibleLanes = _computeVisibleLanesForWeek(
      weekLayout: weekLayout,
      maxLanes: maxLanes,
      eventAvailableHeight: availableHeight,
      badgeHeight: badgeHeight,
      badgeGap: badgeGap,
      moreLineHeight: moreLineHeight,
    );
    final slots = weekLayout.slotsAt(col);
    final extraCount = weekLayout.overflowCount(col, visibleLanes);
    final usedHeight =
        visibleLanes * badgeHeight + (visibleLanes - 1) * badgeGap;
    final leftoverHeight = availableHeight - usedHeight;
    final showSeparateMoreLine =
        extraCount > 0 && leftoverHeight >= moreLineHeight + badgeGap;
    final lastSlot = visibleLanes > 0 ? slots[visibleLanes - 1] : null;
    final showMiniOverflowPill = extraCount > 0 &&
        !showSeparateMoreLine &&
        (lastSlot == null || lastSlot.segment.isMultiDay);

    final column = ClipRect(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (int lane = 0; lane < visibleLanes; lane++) ...[
            if (lane > 0) SizedBox(height: badgeGap),
            Builder(
              builder: (context) {
                final placed = slots[lane];
                if (placed == null || placed.segment.isMultiDay) {
                  return SizedBox(height: badgeHeight);
                }

                final seg = placed.segment;
                Color badgeColor = scheme.primary;
                String title = seg.title;
                bool isCompleted = false;

                if (seg.schedule != null) {
                  final sit = _findSituationForScheduleIndexed(
                    seg.schedule!,
                    situationByName,
                    situationByTag,
                  );
                  badgeColor = sit?.color ?? scheme.primary;
                } else if (seg.todo != null) {
                  badgeColor = context.bygoPalette.todoAccent;
                  isCompleted = seg.todo!.isCompleted;
                }

                final showInlineExtra = extraCount > 0 &&
                    !showSeparateMoreLine &&
                    !showMiniOverflowPill &&
                    lane == visibleLanes - 1;
                final titleStyle = TextStyle(
                  fontSize: 8.5,
                  height: 1.1,
                  fontWeight: FontWeight.w600,
                  color: isOutside
                      ? badgeColor.withValues(alpha: 0.55)
                      : badgeColor,
                  decoration:
                      isCompleted ? TextDecoration.lineThrough : null,
                );

                return Container(
                  height: badgeHeight,
                  padding: const EdgeInsets.symmetric(horizontal: 3.0),
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: isOutside ? 0.08 : 0.14),
                    borderRadius: BorderRadius.circular(4.0),
                  ),
                  child: showInlineExtra
                      ? Row(
                          children: [
                            Expanded(
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textScaler: TextScaler.noScaling,
                                style: titleStyle,
                              ),
                            ),
                            const SizedBox(width: 2.0),
                            Text(
                              '+$extraCount',
                              maxLines: 1,
                              textScaler: TextScaler.noScaling,
                              style: titleStyle.copyWith(
                                fontSize: 7.5,
                                fontWeight: FontWeight.w800,
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ],
                        )
                      : Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textScaler: TextScaler.noScaling,
                          style: titleStyle,
                        ),
                );
              },
            ),
          ],
          if (showSeparateMoreLine) ...[
            SizedBox(height: badgeGap),
            SizedBox(
              height: moreLineHeight,
              child: Center(
                child: Text(
                  '+$extraCount',
                  maxLines: 1,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontSize: 8.0,
                    height: 1.0,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );

    if (!showMiniOverflowPill) {
      return column;
    }

    return Stack(
      children: [
        column,
        Positioned(
          right: 1.0,
          bottom: 0.0,
          child: IgnorePointer(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 2.5, vertical: 0.5),
              decoration: BoxDecoration(
                color: scheme.surface.withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(4.0),
              ),
              child: Text(
                '+$extraCount',
                maxLines: 1,
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: 7.0,
                  height: 1.0,
                  fontWeight: FontWeight.w800,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSpanningBarOverlay({
    required PlacedWeekSegment placed,
    required CalendarWeekLayout weekLayout,
    required DateTime weekStart,
    required DateTime focusedDay,
    required double cellW,
    required double eventAreaTop,
    required double badgeHeight,
    required double badgeGap,
    required ColorScheme scheme,
    required Map<String, Situation> situationByName,
    required Map<String, Situation> situationByTag,
  }) {
    final seg = placed.segment;
    final sc = seg.schedule!;
    final leftInset = seg.continuesFromPrevWeek ? 0.0 : 2.5;
    final rightInset = seg.continuesToNextWeek ? 0.0 : 2.5;
    final barWidth = seg.spanCols * cellW - leftInset - rightInset;
    if (barWidth <= 2.0) {
      return const SizedBox.shrink();
    }

    final left = -(seg.spanCols - 1) * cellW + leftInset;
    final top = eventAreaTop + placed.lane * (badgeHeight + badgeGap);

    bool isAllOutside = true;
    for (int c = seg.startCol; c <= seg.endCol; c++) {
      if (weekLayout.weekDays[c].month == focusedDay.month) {
        isAllOutside = false;
        break;
      }
    }

    final sit = _findSituationForScheduleIndexed(
      sc,
      situationByName,
      situationByTag,
    );
    final badgeColor = sit?.color ?? scheme.primary;
    final borderRadius = BorderRadius.horizontal(
      left: seg.continuesFromPrevWeek ? Radius.zero : const Radius.circular(4.0),
      right: seg.continuesToNextWeek ? Radius.zero : const Radius.circular(4.0),
    );

    return Positioned(
      left: left,
      top: top,
      width: barWidth,
      height: badgeHeight,
      child: IgnorePointer(
        child: ClipRRect(
          borderRadius: borderRadius,
          child: Container(
            key: ValueKey(
              'calendar_span_${sc.id}_${Schedule.dateKey(weekStart)}_${seg.startCol}_${seg.endCol}',
            ),
            height: badgeHeight,
            color: badgeColor.withValues(alpha: isAllOutside ? 0.09 : 0.17),
            child: Row(
              children: [
                if (!seg.continuesFromPrevWeek)
                  Container(
                    width: 2.5,
                    height: badgeHeight,
                    color: badgeColor.withValues(alpha: isAllOutside ? 0.55 : 1.0),
                  ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3.5),
                    child: Text(
                      sc.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(
                        fontSize: 8.5,
                        height: 1.1,
                        fontWeight: FontWeight.w700,
                        color: isAllOutside
                            ? badgeColor.withValues(alpha: 0.55)
                            : badgeColor,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }


  double _maxSafeCalendarHeight(double maxHeight) {
    // Reserve vertical room for filter bar, drag handle, divider, and selected-day header
    const double chromeHeight = 124.0;
    final available = maxHeight - chromeHeight;
    if (available <= 140.0) {
      return available > 80.0 ? available : 80.0;
    }
    return available.clamp(140.0, 620.0);
  }

  double _targetHeightForStage(_CalendarHeightStage stage, double maxHeight) {
    final maxSafe = _maxSafeCalendarHeight(maxHeight);
    switch (stage) {
      case _CalendarHeightStage.twoWeeks:
        final minH = 185.0 < maxSafe ? 185.0 : maxSafe;
        final maxH = 260.0 < maxSafe ? 260.0 : maxSafe;
        return (maxHeight * 0.30).clamp(minH, maxH);
      case _CalendarHeightStage.month:
        final minH = maxHeight >= 600.0 ? 320.0 : 200.0;
        final clampedMin = minH < maxSafe ? minH : maxSafe;
        final clampedMax = 430.0 < maxSafe ? 430.0 : maxSafe;
        return (maxHeight * 0.52).clamp(clampedMin, clampedMax);
      case _CalendarHeightStage.expanded:
        final minH = maxHeight >= 640.0 ? 440.0 : 240.0;
        final clampedMin = minH < maxSafe ? minH : maxSafe;
        final clampedMax = 620.0 < maxSafe ? 620.0 : maxSafe;
        return (maxHeight * 0.74).clamp(clampedMin, clampedMax);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final scheme = Theme.of(context).colorScheme;
    final palette = context.bygoPalette;
    _ensureDerivedData();
    final activeSchedules = _cachedActiveSchedules;
    final activeTodos = _cachedActiveTodos;
    final allTags = _cachedAllTags;
    final activeTagFilters = _cachedActiveTagFilters;
    final situationByName = _cachedSituationByName;
    final situationByTag = _cachedSituationByTag;
    final filteredSchedules = _cachedFilteredSchedules;
    final visibleTodos = _cachedVisibleTodos;
    final weekLayoutCache = _weekLayoutCache;
    final weekHolidayCache = _weekHolidayCache;
    final daySchedules = _getSchedulesForDayFrom(
      _selectedDay,
      activeSchedules,
      activeTagFilters,
    );
    final dayTodos = _getTodosForDayFrom(_selectedDay, activeTodos);
    final selectedHoliday = widget.showHolidays
        ? KoreanHolidayService.instance.getHoliday(_selectedDay)
        : null;
    final holidayBannerRed = palette.holidayRed;
    final isAllSchedulesSelected = _selectedTags.isEmpty;

    final isSearching = widget.searchQuery.trim().isNotEmpty;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final maxH = constraints.maxHeight;
          final hTwo =
              _targetHeightForStage(_CalendarHeightStage.twoWeeks, maxH);
          final hMon =
              _targetHeightForStage(_CalendarHeightStage.month, maxH);
          final stageHeight = _targetHeightForStage(_heightStage, maxH);
          final twoWeeksThreshold = (hTwo + hMon) / 2;

          return Column(
            children: [
              // --- 상단 다중 태그·할 일 필터 바 & 오늘 이동 버튼 ---
              if (!isSearching)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 12, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              FilterChip(
                                label: const Text('전체'),
                                selected: isAllSchedulesSelected,
                                showCheckmark: false,
                                side: BorderSide.none,
                                shape: const StadiumBorder(),
                                visualDensity: VisualDensity.compact,
                                backgroundColor: palette.subtleSurface,
                                selectedColor: scheme.primary,
                                labelStyle: TextStyle(
                                  fontSize: 12,
                                  fontWeight: isAllSchedulesSelected
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                  color: isAllSchedulesSelected
                                      ? scheme.onPrimary
                                      : palette.inkSecondary,
                                ),
                                onSelected: (_) {
                                  HapticFeedback.selectionClick();
                                  setState(() {
                                    _selectedTags.clear();
                                    _invalidateDerivedData();
                                  });
                                  _storage.saveCalendarSelectedTags(
                                    const [],
                                  );
                                },
                              ),
                              const SizedBox(width: 6),
                              FilterChip(
                                avatar: Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    color: palette.todoAccent,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                label: const Text('할 일'),
                                selected: _showTodosInCalendar,
                                showCheckmark: false,
                                side: BorderSide.none,
                                shape: const StadiumBorder(),
                                visualDensity: VisualDensity.compact,
                                backgroundColor: palette.subtleSurface,
                                selectedColor: palette.todoBg,
                                labelStyle: TextStyle(
                                  fontSize: 12,
                                  fontWeight: _showTodosInCalendar
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                  color: _showTodosInCalendar
                                      ? palette.todoAccent
                                      : palette.inkSecondary,
                                ),
                                onSelected: (sel) {
                                  HapticFeedback.selectionClick();
                                  setState(() {
                                    _showTodosInCalendar = sel;
                                    _invalidateDerivedData();
                                  });
                                  _storage.saveCalendarShowTodos(sel);
                                },
                              ),
                              const SizedBox(width: 6),
                              ...allTags.map((tag) {
                                final isSelected = _selectedTags.contains(tag);
                                return Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: FilterChip(
                                    label: Text('#$tag'),
                                    selected: isSelected,
                                    showCheckmark: false,
                                    side: BorderSide.none,
                                    shape: const StadiumBorder(),
                                    visualDensity: VisualDensity.compact,
                                    backgroundColor: palette.subtleSurface,
                                    selectedColor: scheme.primary,
                                    labelStyle: TextStyle(
                                      fontSize: 12,
                                      fontWeight: isSelected
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: isSelected
                                          ? scheme.onPrimary
                                          : palette.inkSecondary,
                                    ),
                                    onSelected: (selected) {
                                      HapticFeedback.selectionClick();
                                      setState(() {
                                        if (selected) {
                                          _selectedTags.add(tag);
                                        } else {
                                          _selectedTags.remove(tag);
                                        }
                                        _invalidateDerivedData();
                                      });
                                      _storage.saveCalendarSelectedTags(
                                        _selectedTags.toList(),
                                      );
                                    },
                                  ),
                                );
                              }),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Material(
                        color: scheme.primary.withValues(
                          alpha: Theme.of(context).brightness == Brightness.dark
                              ? 0.18
                              : 0.10,
                        ),
                        borderRadius: BorderRadius.circular(999),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            final now = DateTime.now();
                            setState(() {
                              _focusedDay = now;
                              _selectedDay = now;
                            });
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            child: Text(
                              '오늘',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: scheme.primary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              if (isSearching)
                Expanded(
                  child: _searchedSchedules.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.search_off_outlined,
                                size: 36,
                                color: palette.inkMuted,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '일치하는 일정이 없습니다.',
                                style: TextStyle(color: palette.inkMuted),
                              ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          itemCount: _searchedSchedules.length,
                          itemBuilder: (context, idx) {
                            final sc = _searchedSchedules[idx];
                            return ListTile(
                              leading: const Icon(Icons.event_note),
                              title: Text(sc.title),
                              subtitle: Text(
                                sc.isMultiDay
                                    ? '${sc.rangeDisplayTextForDay(sc.date)}  ${sc.tags.map((t) => '#$t').join(' ')}'
                                    : '${Schedule.dateKey(sc.date)} (${sc.timeDisplayText})  ${sc.tags.map((t) => '#$t').join(' ')}',
                              ),
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() {
                                  _selectedDay = sc.date;
                                  _focusedDay = sc.date;
                                });
                                widget.onCloseSearch?.call();
                              },
                            );
                          },
                        ),
                )
              else ...[
                if (widget.showTips)
                  BygoTipBanner(
                    icon: Icons.touch_app_outlined,
                    text: '팁: 날짜를 길게 누르면 일정을 바로 추가하며, 달력 하단 바를 끌어 높이를 3단계로 조절할 수 있습니다.',
                    margin: const EdgeInsets.fromLTRB(16, 2, 16, 4),
                    closeButtonKey:
                        const ValueKey('calendar_tip_close_button'),
                    onDismiss: widget.onDismissTips,
                  ),

                    // --- 3단계 반응형 높이 조절 달력 (드래그 중 국소 리빌드) ---
                    ValueListenableBuilder<double?>(
                      valueListenable: _dragHeightNotifier,
                      builder: (context, dragHeight, _) {
                        final effectiveHeight = dragHeight ?? stageHeight;
                        final effectiveFormat = dragHeight != null
                            ? (dragHeight < twoWeeksThreshold
                                ? CalendarFormat.twoWeeks
                                : CalendarFormat.month)
                            : (_heightStage == _CalendarHeightStage.twoWeeks
                                ? CalendarFormat.twoWeeks
                                : CalendarFormat.month);
                        return AnimatedContainer(
                          duration: dragHeight != null
                              ? Duration.zero
                              : const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          height: effectiveHeight,
                          child: TableCalendar<Object>(
                            firstDay: DateTime.utc(_minCalendarYear, 1, 1),
                            lastDay: DateTime.utc(_maxCalendarYear, 12, 31),
                            focusedDay: _focusedDay,
                            calendarFormat: effectiveFormat,
                            selectedDayPredicate: (day) =>
                                isSameDay(_selectedDay, day),
                            shouldFillViewport: true,
                            formatAnimationDuration:
                                const Duration(milliseconds: 1),
                            daysOfWeekHeight: 26.0,
                            daysOfWeekStyle: DaysOfWeekStyle(
                              weekdayStyle: TextStyle(
                                fontSize: 12.0,
                                height: 1.2,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurfaceVariant,
                              ),
                              weekendStyle: TextStyle(
                                fontSize: 12.0,
                                height: 1.2,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurfaceVariant
                                    .withValues(alpha: 0.78),
                              ),
                            ),
                            headerStyle: const HeaderStyle(
                              titleCentered: true,
                              formatButtonVisible: false,
                              headerPadding:
                                  EdgeInsets.symmetric(vertical: 4.0),
                            ),
                            onHeaderTapped: _showMonthYearPickerSheet,
                            calendarStyle: const CalendarStyle(
                              canMarkersOverflow: true,
                            ),
                            onDaySelected: (selectedDay, focusedDay) {
                              HapticFeedback.selectionClick();
                              setState(() {
                                _selectedDay = selectedDay;
                                _focusedDay = focusedDay;
                              });
                            },
                            onDayLongPressed: (selectedDay, focusedDay) {
                              HapticFeedback.heavyImpact();
                              setState(() {
                                _selectedDay = selectedDay;
                                _focusedDay = focusedDay;
                              });
                              _showScheduleDialog(targetDate: selectedDay);
                            },
                            onPageChanged: (focusedDay) {
                              _focusedDay = focusedDay;
                            },
                            calendarBuilders: CalendarBuilders<Object>(
                              prioritizedBuilder: (context, day, focusedDay) {
                                return _buildCalendarDayCell(
                                  context,
                                  day,
                                  focusedDay,
                                  scheme,
                                  filteredSchedules: filteredSchedules,
                                  activeTodos: visibleTodos,
                                  situationByName: situationByName,
                                  situationByTag: situationByTag,
                                  weekLayoutCache: weekLayoutCache,
                                  weekHolidayCache: weekHolidayCache,
                                );
                              },
                            ),
                          ),
                        );
                      },
                    ),

                    // --- 3단계 자석 스냅 드래그 영역 (핸들 바 + 선택 날짜 헤더 통합) ---
                    GestureDetector(
                      key: const ValueKey('calendar_drag_handle'),
                      behavior: HitTestBehavior.opaque,
                      onVerticalDragStart: (_) {
                        _dragStartHeight =
                            _dragHeightNotifier.value ?? stageHeight;
                      },
                      onVerticalDragUpdate: (details) {
                        final maxSafe = _maxSafeCalendarHeight(maxH);
                        final upperDrag = (maxH * 0.78).clamp(80.0, maxSafe);
                        final lowerDrag = 170.0 < upperDrag ? 170.0 : upperDrag;
                        final current =
                            _dragHeightNotifier.value ?? stageHeight;
                        _dragHeightNotifier.value =
                            (current + details.delta.dy)
                                .clamp(lowerDrag, upperDrag);
                      },
                      onVerticalDragCancel: () {
                        _dragStartHeight = null;
                        _dragHeightNotifier.value = null;
                      },
                      onVerticalDragEnd: (details) {
                        final current =
                            _dragHeightNotifier.value ?? stageHeight;
                        final startHeight = _dragStartHeight ?? stageHeight;
                        final delta = current - startHeight;
                        final velocity = details.primaryVelocity ?? 0.0;

                        final hTwo = _targetHeightForStage(
                            _CalendarHeightStage.twoWeeks, maxH);
                        final hMon = _targetHeightForStage(
                            _CalendarHeightStage.month, maxH);
                        final hExp = _targetHeightForStage(
                            _CalendarHeightStage.expanded, maxH);

                        _CalendarHeightStage nearestStage() {
                          final d1 = (current - hTwo).abs();
                          final d2 = (current - hMon).abs();
                          final d3 = (current - hExp).abs();
                          if (d1 <= d2 && d1 <= d3) {
                            return _CalendarHeightStage.twoWeeks;
                          }
                          if (d2 <= d3) {
                            return _CalendarHeightStage.month;
                          }
                          return _CalendarHeightStage.expanded;
                        }

                        _CalendarHeightStage nextStage;
                        const flingVelocityThreshold = 240.0;
                        const shortDragThreshold = 24.0;

                        if (velocity < -flingVelocityThreshold ||
                            delta < -shortDragThreshold) {
                          final nearest = nearestStage();
                          if (_heightStage == _CalendarHeightStage.expanded) {
                            nextStage = nearest == _CalendarHeightStage.twoWeeks
                                ? _CalendarHeightStage.twoWeeks
                                : _CalendarHeightStage.month;
                          } else {
                            nextStage = _CalendarHeightStage.twoWeeks;
                          }
                        } else if (velocity > flingVelocityThreshold ||
                            delta > shortDragThreshold) {
                          final nearest = nearestStage();
                          if (_heightStage == _CalendarHeightStage.twoWeeks) {
                            nextStage = nearest == _CalendarHeightStage.expanded
                                ? _CalendarHeightStage.expanded
                                : _CalendarHeightStage.month;
                          } else {
                            nextStage = _CalendarHeightStage.expanded;
                          }
                        } else {
                          nextStage = nearestStage();
                        }

                        final stageChanged = nextStage != _heightStage;
                        if (stageChanged) {
                          HapticFeedback.selectionClick();
                        }
                        _dragStartHeight = null;
                        _dragHeightNotifier.value = null;
                        if (stageChanged) {
                          setState(() => _heightStage = nextStage);
                          _storage.saveCalendarHeightStage(_heightStage.name);
                        }
                      },
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            alignment: Alignment.center,
                            child: Container(
                              width: 40,
                              height: 4,
                              decoration: BoxDecoration(
                                color: palette.hairline,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                          Divider(height: 1, color: palette.hairline),
                          // --- 선택된 날짜 헤더 (에디토리얼 타임라인) ---
                          Padding(
                            padding: const EdgeInsets.fromLTRB(18, 10, 18, 6),
                            child: Row(
                              children: [
                                Text(
                                  '${_selectedDay.month}월 ${_selectedDay.day}일 (${_weekdayLabels[_selectedDay.weekday - 1]})',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: palette.inkPrimary,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                                const Spacer(),
                                if (daySchedules.isNotEmpty ||
                                    dayTodos.isNotEmpty)
                                  Text(
                                    '일정 ${daySchedules.length} · 할 일 ${dayTodos.length}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w500,
                                      color: palette.inkMuted,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    // --- 선택된 날짜의 일정 및 할 일 리스트 ---
                    Expanded(
                      child: (daySchedules.isEmpty && dayTodos.isEmpty)
                          ? LayoutBuilder(
                              builder: (context, emptyConstraints) =>
                                  SingleChildScrollView(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    minHeight: (emptyConstraints.maxHeight - 12)
                                        .clamp(0.0, double.infinity),
                                  ),
                                  child: Column(
                                    mainAxisAlignment: selectedHoliday != null
                                        ? MainAxisAlignment.start
                                        : MainAxisAlignment.center,
                                    children: [
                                      if (selectedHoliday != null)
                                        Container(
                                          key: const ValueKey(
                                              'selected_day_holiday_banner'),
                                          width: double.infinity,
                                          margin: const EdgeInsets.fromLTRB(
                                              18, 6, 18, 12),
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 8),
                                          decoration: BoxDecoration(
                                            color: palette.holidayBg,
                                            borderRadius:
                                                BorderRadius.circular(10),
                                          ),
                                          child: Row(
                                            children: [
                                              Icon(
                                                Icons.celebration_outlined,
                                                size: 16,
                                                color: holidayBannerRed,
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  selectedHoliday.name,
                                                  style: TextStyle(
                                                    fontSize: 12.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: holidayBannerRed,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 16),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              '${_selectedDay.month}월 ${_selectedDay.day}일에 등록된 일정이 없습니다.',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                color: palette.inkMuted,
                                                fontSize: 13.5,
                                              ),
                                            ),
                                            const SizedBox(height: 8),
                                            TextButton.icon(
                                              onPressed: () =>
                                                  _showScheduleDialog(
                                                      targetDate: _selectedDay),
                                              icon: const Icon(Icons.add,
                                                  size: 18),
                                              label: const Text(
                                                  '이 날짜에 일정 추가하기'),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            )
                          : ListView(
                              padding: const EdgeInsets.fromLTRB(
                                  12, 4, 12, 88),
                              children: [
                                if (selectedHoliday != null)
                                  Container(
                                    key: const ValueKey(
                                        'selected_day_holiday_banner'),
                                    width: double.infinity,
                                    margin: const EdgeInsets.fromLTRB(
                                        6, 4, 6, 8),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: palette.holidayBg,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.celebration_outlined,
                                          size: 16,
                                          color: holidayBannerRed,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            selectedHoliday.name,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700,
                                              color: holidayBannerRed,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ...daySchedules.map((sc) {
                                      final occStart =
                                          sc.occurrenceStartOn(_selectedDay) ??
                                              sc.normalizedStartDate;
                                      final occEnd = Schedule.addCalendarDays(
                                        occStart,
                                        sc.durationDays,
                                      );
                                      final linkedSituation =
                                          _findSituationForSchedule(sc);
                                      final color = linkedSituation?.color ??
                                          scheme.primary;
                                      final validItemIds = linkedSituation
                                              ?.items
                                              .map((e) => e.id)
                                              .toList() ??
                                          const <String>[];
                                      final checkedCount =
                                          linkedSituation != null
                                              ? sc.checkedCountForDate(
                                                  _selectedDay, validItemIds)
                                              : 0;
                                      final progress = linkedSituation != null
                                          ? sc.checklistProgressForDate(
                                              _selectedDay, validItemIds)
                                          : 0.0;
                                      final isComplete =
                                          linkedSituation != null &&
                                              sc.isChecklistCompleteForDate(
                                                  _selectedDay, validItemIds);

                                      return Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Dismissible(
                                            key: ValueKey(
                                                'sched_${sc.id}_${Schedule.dateKey(occStart)}'),
                                            direction:
                                                DismissDirection.endToStart,
                                            confirmDismiss: (_) async {
                                              await _deleteScheduleWithOptions(
                                                  sc, _selectedDay);
                                              return false;
                                            },
                                            background: Container(
                                              margin:
                                                  const EdgeInsets.symmetric(
                                                      vertical: 2),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 20),
                                              alignment: Alignment.centerRight,
                                              decoration: BoxDecoration(
                                                color: Colors.redAccent,
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                              child: const Row(
                                                mainAxisAlignment:
                                                    MainAxisAlignment.end,
                                                children: [
                                                  Text(
                                                    '일정 삭제',
                                                    style: TextStyle(
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                    ),
                                                  ),
                                                  SizedBox(width: 8),
                                                  Icon(Icons.delete_outline,
                                                      color: Colors.white),
                                                ],
                                              ),
                                            ),
                                            child: ListTile(
                                              contentPadding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 4,
                                              ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                              onTap: () {
                                                if (linkedSituation != null) {
                                                  _showLinkedChecklistSheet(
                                                    sc,
                                                    linkedSituation,
                                                    _selectedDay,
                                                  );
                                                } else {
                                                  _showScheduleDialog(
                                                      existing: sc);
                                                }
                                              },
                                              leading: SizedBox(
                                                width: 56,
                                                child: Row(
                                                  children: [
                                                    Expanded(
                                                      child: Column(
                                                        mainAxisAlignment:
                                                            MainAxisAlignment
                                                                .center,
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        children: [
                                                          Text(
                                                            sc.isMultiDay
                                                                ? '${occStart.month}/${occStart.day}'
                                                                : (sc.isAllDay
                                                                    ? '종일'
                                                                    : sc.time),
                                                            maxLines: 1,
                                                            style: TextStyle(
                                                              fontSize: 12,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600,
                                                              color: palette
                                                                  .inkPrimary,
                                                            ),
                                                          ),
                                                          if (sc.isMultiDay)
                                                            Text(
                                                              '~${occEnd.month}/${occEnd.day}',
                                                              maxLines: 1,
                                                              style: TextStyle(
                                                                fontSize: 10.5,
                                                                color: palette
                                                                    .inkMuted,
                                                              ),
                                                            )
                                                          else if (!sc.isAllDay &&
                                                              sc.hasEndTime)
                                                            Text(
                                                              sc.endTime!,
                                                              maxLines: 1,
                                                              style: TextStyle(
                                                                fontSize: 10.5,
                                                                color: palette
                                                                    .inkMuted,
                                                              ),
                                                            ),
                                                        ],
                                                      ),
                                                    ),
                                                    const SizedBox(width: 6),
                                                    Container(
                                                      width: 3,
                                                      height: 36,
                                                      decoration: BoxDecoration(
                                                        color: isComplete
                                                            ? palette.todoAccent
                                                            : color,
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(2),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              title: Row(
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      sc.title,
                                                      style: TextStyle(
                                                        fontSize: 14,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color:
                                                            palette.inkPrimary,
                                                      ),
                                                    ),
                                                  ),
                                                  if (sc.googleEventId !=
                                                      null) ...[
                                                    const SizedBox(width: 5),
                                                    Icon(
                                                      Icons.cloud_done_outlined,
                                                      size: 14,
                                                      color: palette.inkMuted,
                                                    ),
                                                  ],
                                                ],
                                              ),
                                              subtitle: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  if (sc.isMultiDay) ...[
                                                    const SizedBox(height: 2),
                                                    Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Icon(
                                                          Icons
                                                              .date_range_outlined,
                                                          size: 12,
                                                          color: palette
                                                              .inkSecondary,
                                                        ),
                                                        const SizedBox(
                                                            width: 4),
                                                        Flexible(
                                                          child: Text(
                                                            sc.rangeDisplayTextForDay(
                                                                _selectedDay),
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: TextStyle(
                                                              fontSize: 11.5,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w500,
                                                              color: palette
                                                                  .inkSecondary,
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ],
                                                  if (sc.tags.isNotEmpty ||
                                                      sc.isRepeating ||
                                                      sc.hasPrepTime) ...[
                                                    const SizedBox(height: 2),
                                                    Wrap(
                                                      spacing: 6,
                                                      runSpacing: 2,
                                                      children: [
                                                        ...sc.tags.map(
                                                          (t) => Text(
                                                            '#$t',
                                                            style: TextStyle(
                                                              fontSize: 11.5,
                                                              color: palette
                                                                  .inkSecondary,
                                                            ),
                                                          ),
                                                        ),
                                                        if (sc.isRepeating)
                                                          Text(
                                                            sc.repeatSummaryText,
                                                            style: TextStyle(
                                                              fontSize: 11.5,
                                                              color: palette
                                                                  .inkMuted,
                                                            ),
                                                          ),
                                                        if (sc.hasPrepTime &&
                                                            sc.prepSummaryText !=
                                                                null)
                                                          Text(
                                                            sc.prepSummaryText!,
                                                            style: TextStyle(
                                                              fontSize: 11.5,
                                                              color: palette
                                                                  .inkMuted,
                                                            ),
                                                          ),
                                                      ],
                                                    ),
                                                  ],
                                                  if (linkedSituation != null &&
                                                      linkedSituation
                                                          .items.isNotEmpty) ...[
                                                    const SizedBox(height: 5),
                                                    ClipRRect(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              3),
                                                      child:
                                                          LinearProgressIndicator(
                                                        value: progress,
                                                        minHeight: 4,
                                                        backgroundColor:
                                                            palette.hairline,
                                                        valueColor:
                                                            AlwaysStoppedAnimation<
                                                                Color>(
                                                          isComplete
                                                              ? palette
                                                                  .todoAccent
                                                              : color,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                              trailing: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  if (linkedSituation != null &&
                                                      linkedSituation
                                                          .items.isNotEmpty)
                                                    Container(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                        horizontal: 8,
                                                        vertical: 4,
                                                      ),
                                                      decoration: BoxDecoration(
                                                        color: isComplete
                                                            ? palette.todoBg
                                                            : palette
                                                                .subtleSurface,
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(8),
                                                      ),
                                                      child: Text(
                                                        isComplete
                                                            ? '준비 완료 🎉'
                                                            : '${linkedSituation.name} $checkedCount/${validItemIds.length}',
                                                        style: TextStyle(
                                                          fontSize: 11,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: isComplete
                                                              ? palette
                                                                  .todoAccent
                                                              : palette
                                                                  .inkSecondary,
                                                        ),
                                                      ),
                                                    ),
                                                  IconButton(
                                                    tooltip: '일정 수정',
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    icon: Icon(
                                                      Icons.edit_outlined,
                                                      size: 18,
                                                      color: palette.inkMuted,
                                                    ),
                                                    onPressed: () =>
                                                        _showScheduleDialog(
                                                            existing: sc),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                          Divider(
                                            height: 1,
                                            indent: 8,
                                            endIndent: 8,
                                            color: palette.subtleHairline,
                                          ),
                                        ],
                                      );
                                    }),

                                    // --- 캘린더에 연동 표시되는 할 일(To-Do) 타임라인 행 ---
                                    ...dayTodos.map((todo) {
                                      final isOverdue =
                                          todo.isOverdueAt(DateTime.now());
                                      return Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Dismissible(
                                            key: ValueKey('cal_todo_${todo.id}'),
                                            direction:
                                                DismissDirection.endToStart,
                                            onDismissed: (_) =>
                                                _deleteTodo(todo),
                                            background: Container(
                                              margin:
                                                  const EdgeInsets.symmetric(
                                                vertical: 2,
                                              ),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 20,
                                              ),
                                              alignment: Alignment.centerRight,
                                              decoration: BoxDecoration(
                                                color: Colors.redAccent,
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                              child: const Row(
                                                mainAxisAlignment:
                                                    MainAxisAlignment.end,
                                                children: [
                                                  Text(
                                                    '할 일 삭제',
                                                    style: TextStyle(
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                    ),
                                                  ),
                                                  SizedBox(width: 8),
                                                  Icon(
                                                    Icons.delete_outline,
                                                    color: Colors.white,
                                                  ),
                                                ],
                                              ),
                                            ),
                                            child: CheckboxListTile(
                                              contentPadding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 6,
                                                vertical: 0,
                                              ),
                                              checkboxShape:
                                                  const CircleBorder(),
                                              value: todo.isCompleted,
                                              activeColor: palette.todoAccent,
                                              controlAffinity:
                                                  ListTileControlAffinity
                                                      .leading,
                                              title: Text(
                                                todo.title,
                                                style: TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w500,
                                                  decoration: todo.isCompleted
                                                      ? TextDecoration
                                                          .lineThrough
                                                      : null,
                                                  color: todo.isCompleted
                                                      ? palette.inkMuted
                                                      : (isOverdue
                                                          ? palette.holidayRed
                                                          : palette.inkPrimary),
                                                ),
                                              ),
                                              subtitle: Text(
                                                todo.dueTime != null
                                                    ? '할 일 · 마감 ${todo.dueTime}'
                                                    : '할 일 · 하루 종일',
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  color: isOverdue
                                                      ? palette.holidayRed
                                                      : palette.todoAccent,
                                                ),
                                              ),
                                              onChanged: (val) {
                                                HapticFeedback.lightImpact();
                                                setState(() {
                                                  todo.toggleCompleted(
                                                    val ?? false,
                                                    DateTime.now(),
                                                  );
                                                  _invalidateDerivedData();
                                                });
                                                widget.onTodosChanged
                                                    ?.call(widget.todos);
                                              },
                                            ),
                                          ),
                                          Divider(
                                            height: 1,
                                            indent: 8,
                                            endIndent: 8,
                                            color: palette.subtleHairline,
                                          ),
                                        ],
                                      );
                                    }),
                                  ],
                                ),
                    ),
                  ],
                ],
              );
            },
          ),
          floatingActionButton: FloatingActionButton(
            heroTag: 'calendar_fab',
            tooltip: '일정 추가',
            shape: const CircleBorder(),
            onPressed: () => _showScheduleDialog(targetDate: _selectedDay),
            child: const Icon(Icons.add, size: 26),
          ),
        );
  }
}