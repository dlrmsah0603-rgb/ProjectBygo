import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/refresh_task_model.dart';
import '../models/todo_model.dart';
import '../theme/app_theme.dart';
import '../widgets/bygo_tip_banner.dart';

enum _TodoTabMode { todos, refresh }

enum _TodoQuickFilter { all, today, overdue, noDue }

enum _RefreshSortOrder { newest, shortestFirst, longestFirst }

class _TodoDateGroup {
  final String key;
  final DateTime? dueDate;
  final List<TodoItem> items;

  const _TodoDateGroup({
    required this.key,
    required this.dueDate,
    required this.items,
  });
}

class _DateSemanticBadge {
  final String label;
  final Color textColor;
  final Color backgroundColor;

  const _DateSemanticBadge({
    required this.label,
    required this.textColor,
    required this.backgroundColor,
  });
}

class TodoScreen extends StatefulWidget {
  final List<TodoItem> todos;
  final List<RefreshTask> refreshTasks;
  final String dailyResetTime;
  final bool showTips;
  final String searchQuery;
  final VoidCallback? onDismissTips;
  final bool? isGoogleTasksSynced;
  final bool isSyncingTasks;
  final VoidCallback? onSyncGoogleTasks;
  final ValueChanged<List<TodoItem>> onTodosChanged;
  final ValueChanged<List<RefreshTask>>? onRefreshTasksChanged;

  const TodoScreen({
    super.key,
    required this.todos,
    this.refreshTasks = const [],
    this.dailyResetTime = '00:00',
    this.showTips = true,
    this.searchQuery = '',
    this.onDismissTips,
    this.isGoogleTasksSynced,
    this.isSyncingTasks = false,
    this.onSyncGoogleTasks,
    required this.onTodosChanged,
    this.onRefreshTasksChanged,
  });

  @override
  State<TodoScreen> createState() => _TodoScreenState();
}

class _TodoScreenState extends State<TodoScreen>
    with AutomaticKeepAliveClientMixin<TodoScreen> {
  @override
  bool get wantKeepAlive => true;
  static const List<String> _weekdayLabels = [
    '월',
    '화',
    '수',
    '목',
    '금',
    '토',
    '일',
  ];

  static const List<int> _durationPresets = [5, 10, 15, 30];
  static const List<String> _refreshTagPresets = [
    '몸 움직이기',
    '정리',
    '환기',
    '휴식',
    '가벼운 학습',
  ];

  _TodoTabMode _activeMode = _TodoTabMode.todos;
  _TodoQuickFilter _quickFilter = _TodoQuickFilter.all;
  _RefreshSortOrder _refreshSortOrder = _RefreshSortOrder.newest;
  bool _isOngoingExpanded = true;
  bool _isCompletedExpanded = false;
  bool _isRefreshOngoingExpanded = true;
  bool _isRefreshCompletedExpanded = false;
  final Set<String> _collapsedOngoingDateKeys = <String>{};
  final Set<String> _collapsedCompletedDateKeys = <String>{};
  late List<RefreshTask> _refreshTasks;

  // Derived list memoization caches (mode-scoped)
  int _todoCacheVersion = 0;
  int _cachedTodoVersion = -1;
  String _cachedTodoDayKey = '';
  List<TodoItem> _cachedOngoingTodos = const [];
  List<TodoItem> _cachedCompletedTodos = const [];
  List<_TodoDateGroup> _cachedOngoingGroups = const [];
  List<_TodoDateGroup> _cachedCompletedGroups = const [];

  int _refreshCacheVersion = 0;
  int _cachedRefreshVersion = -1;
  List<RefreshTask> _cachedRefreshOngoing = const [];
  List<RefreshTask> _cachedRefreshCompleted = const [];

  @override
  void initState() {
    super.initState();
    _refreshTasks = List<RefreshTask>.from(widget.refreshTasks);
  }

  @override
  void didUpdateWidget(covariant TodoScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.todos, oldWidget.todos)) {
      _todoCacheVersion++;
    }
    if (!identical(widget.refreshTasks, oldWidget.refreshTasks)) {
      _refreshTasks = List<RefreshTask>.from(widget.refreshTasks);
      _refreshCacheVersion++;
    }
    if (widget.searchQuery != oldWidget.searchQuery) {
      _todoCacheVersion++;
      _refreshCacheVersion++;
    }
  }

  void _ensureTodoDerived(DateTime now, String query) {
    final dayKey = '${now.year}-${now.month}-${now.day}';
    if (_cachedTodoVersion == _todoCacheVersion &&
        _cachedTodoDayKey == dayKey) {
      return;
    }
    _cachedTodoVersion = _todoCacheVersion;
    _cachedTodoDayKey = dayKey;
    final filteredTodos = _activeTodos.where((todo) {
      if (!_matchesQuickFilter(todo, now)) return false;
      if (query.isEmpty) return true;
      final matchTitle = todo.title.toLowerCase().contains(query);
      final matchSub =
          todo.subItems.any((s) => s.name.toLowerCase().contains(query));
      return matchTitle || matchSub;
    }).toList();

    _cachedOngoingTodos = filteredTodos.where((t) => !t.isCompleted).toList();
    _cachedCompletedTodos = filteredTodos.where((t) => t.isCompleted).toList();
    _cachedOngoingGroups = _groupTodosByDate(_cachedOngoingTodos);
    _cachedCompletedGroups = _groupTodosByDate(_cachedCompletedTodos);
  }

  void _ensureRefreshDerived(String query) {
    if (_cachedRefreshVersion == _refreshCacheVersion) return;
    _cachedRefreshVersion = _refreshCacheVersion;
    final filteredTasks = query.isEmpty
        ? _refreshTasks
        : _refreshTasks.where((task) {
            final matchTitle = task.title.toLowerCase().contains(query);
            final matchMemo = (task.memo ?? '').toLowerCase().contains(query);
            final matchTag = (task.tag ?? '').toLowerCase().contains(query);
            return matchTitle || matchMemo || matchTag;
          }).toList();
    _cachedRefreshOngoing = _sortRefreshTasks(
      filteredTasks.where((t) => !t.isCompleted).toList(),
    );
    _cachedRefreshCompleted = _sortRefreshTasks(
      filteredTasks.where((t) => t.isCompleted).toList(),
    );
  }

  List<TodoItem> get _activeTodos =>
      widget.todos.where((t) => !t.isDeleted).toList();

  void _notifyParent() {
    setState(() => _todoCacheVersion++);
    widget.onTodosChanged(widget.todos);
  }

  void _notifyRefreshChanged() {
    setState(() => _refreshCacheVersion++);
    widget.onRefreshTasksChanged?.call(List<RefreshTask>.from(_refreshTasks));
  }

  List<TodoItem> _sortTodos(List<TodoItem> list) {
    final copy = List<TodoItem>.from(list);
    copy.sort((a, b) {
      if (a.dueDate == null && b.dueDate == null) return 0;
      if (a.dueDate == null) return 1; // 기한 없음은 최하단 배치
      if (b.dueDate == null) return -1;

      final da = DateTime(a.dueDate!.year, a.dueDate!.month, a.dueDate!.day);
      final db = DateTime(b.dueDate!.year, b.dueDate!.month, b.dueDate!.day);
      final cmp = da.compareTo(db);
      if (cmp != 0) return cmp;

      final ta = a.dueTime ?? '23:59';
      final tb = b.dueTime ?? '23:59';
      return ta.compareTo(tb);
    });
    return copy;
  }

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
    });
    _notifyParent();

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
            });
            _notifyParent();
          },
        ),
      ),
    );
  }

  void _showTodoDialog({TodoItem? existing}) {
    HapticFeedback.selectionClick();
    final titleController =
        TextEditingController(text: existing?.title ?? '');
    final subItemController = TextEditingController();
    final intervalController = TextEditingController(
      text: (existing?.repeatInterval ?? 1).toString(),
    );
    final countController = TextEditingController(
      text: (existing?.repeatCount ?? 10).toString(),
    );

    DateTime? selectedDueDate = existing?.dueDate;
    int? reminderMinutesBefore = existing?.reminderMinutesBefore;
    String? selectedDueTime = existing?.dueTime;
    TodoRepeatType repeatType = existing?.repeatType ?? TodoRepeatType.none;
    final List<int> repeatWeekdays = List<int>.from(
      existing?.repeatWeekdays.isNotEmpty == true
          ? existing!.repeatWeekdays
          : <int>[(selectedDueDate ?? DateTime.now()).weekday],
    );

    String repeatEndMode = 'infinite';
    if (existing?.repeatCount != null && existing!.repeatCount! > 0) {
      repeatEndMode = 'count';
    } else if (existing?.repeatEndDate != null) {
      repeatEndMode = 'endDate';
    }
    DateTime repeatEndDate = existing?.repeatEndDate ??
        (selectedDueDate ?? DateTime.now()).add(const Duration(days: 30));

    final List<TodoSubItem> subItems =
        existing?.subItems.map((e) => e.copyWith()).toList() ?? <TodoSubItem>[];
    bool showAdvancedOptions = existing != null &&
        (reminderMinutesBefore != null ||
            repeatType != TodoRepeatType.none ||
            subItems.isNotEmpty);

    showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final palette = ctx.bygoPalette;
            final summaryParts = <String>[
              if (selectedDueDate != null &&
                  selectedDueTime != null &&
                  reminderMinutesBefore != null)
                reminderMinutesBefore! >= 60
                    ? '${reminderMinutesBefore! ~/ 60}시간 전'
                    : '${reminderMinutesBefore!}분 전',
              if (selectedDueDate != null && repeatType != TodoRepeatType.none)
                repeatType.unitLabel,
              if (subItems.isNotEmpty) '세부 ${subItems.length}개',
            ];
            final advancedSummary = summaryParts.isEmpty
                ? '알림 · 반복 · 세부 사항'
                : summaryParts.join(' · ');

            return AlertDialog(
              title: Text(existing == null ? '새 할 일 추가' : '할 일 수정'),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: titleController,
                        decoration: const InputDecoration(
                          labelText: '할 일 제목 *',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // 마감 기한 날짜 선택 (미지정 시 '기한 없음')
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                final picked = await showDatePicker(
                                  context: ctx,
                                  initialDate:
                                      selectedDueDate ?? DateTime.now(),
                                  firstDate: DateTime(2020),
                                  lastDate: DateTime(2035),
                                );
                                if (picked != null) {
                                  setDialogState(() {
                                    selectedDueDate = picked;
                                    if (!repeatWeekdays
                                        .contains(picked.weekday)) {
                                      repeatWeekdays
                                        ..clear()
                                        ..add(picked.weekday);
                                    }
                                  });
                                }
                              },
                              icon: const Icon(Icons.event, size: 16),
                              label: Text(
                                selectedDueDate == null
                                    ? '마감일: 기한 없음'
                                    : '마감일: ${selectedDueDate!.year}.${selectedDueDate!.month}.${selectedDueDate!.day}',
                              ),
                            ),
                          ),
                          if (selectedDueDate != null)
                            IconButton(
                              tooltip: '기한 없음으로 변경',
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () {
                                setDialogState(() {
                                  selectedDueDate = null;
                                  selectedDueTime = null;
                                  reminderMinutesBefore = null;
                                  repeatType = TodoRepeatType.none;
                                });
                              },
                            ),
                        ],
                      ),

                      if (selectedDueDate != null) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () async {
                                  TimeOfDay initial =
                                      const TimeOfDay(hour: 18, minute: 0);
                                  if (selectedDueTime != null &&
                                      selectedDueTime!.contains(':')) {
                                    final parts = selectedDueTime!.split(':');
                                    initial = TimeOfDay(
                                      hour: int.tryParse(parts[0]) ?? 18,
                                      minute: int.tryParse(parts[1]) ?? 0,
                                    );
                                  }
                                  final picked = await showTimePicker(
                                    context: ctx,
                                    initialTime: initial,
                                  );
                                  if (picked != null) {
                                    setDialogState(() {
                                      selectedDueTime =
                                          '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
                                    });
                                  }
                                },
                                icon: const Icon(Icons.access_time, size: 16),
                                label: Text(
                                  selectedDueTime == null
                                      ? '시간 미지정 (하루 종일)'
                                      : '마감 시간: $selectedDueTime',
                                ),
                              ),
                            ),
                            if (selectedDueTime != null)
                              IconButton(
                                tooltip: '시간 지우기',
                                icon: const Icon(Icons.close, size: 18),
                                onPressed: () => setDialogState(() {
                                  selectedDueTime = null;
                                  reminderMinutesBefore = null;
                                }),
                              ),
                          ],
                        ),
                      ],

                      const SizedBox(height: 14),
                      Material(
                        color: palette.subtleSurface,
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          key: const ValueKey('todo_advanced_options_toggle'),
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
                        if (selectedDueDate != null) ...[
                          if (selectedDueTime != null) ...[
                            const SizedBox(height: 12),
                            const Text(
                              '알림 시간',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 6),
                            DropdownButtonFormField<int?>(
                              initialValue: reminderMinutesBefore,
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
                              onChanged: (val) => setDialogState(
                                  () => reminderMinutesBefore = val),
                            ),
                          ],
                          const SizedBox(height: 12),
                          // 반복 주기 설정 (일정과 동일한 n일/주/개월/년 + 요일 + 종료 조건)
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
                              if (repeatType != TodoRepeatType.none) ...[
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
                                child: DropdownButtonFormField<TodoRepeatType>(
                                  initialValue: repeatType,
                                  decoration: const InputDecoration(
                                    border: OutlineInputBorder(),
                                    contentPadding: EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 8,
                                    ),
                                  ),
                                  items: TodoRepeatType.values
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
                          if (repeatType == TodoRepeatType.weekly) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 4,
                              children: List.generate(7, (idx) {
                                final wNum = idx + 1;
                                final isSelected =
                                    repeatWeekdays.contains(wNum);
                                return FilterChip(
                                  label: Text(_weekdayLabels[idx]),
                                  selected: isSelected,
                                  onSelected: (sel) {
                                    HapticFeedback.selectionClick();
                                    setDialogState(() {
                                      if (sel) {
                                        repeatWeekdays.add(wNum);
                                        repeatWeekdays.sort();
                                      } else if (repeatWeekdays.length > 1) {
                                        repeatWeekdays.remove(wNum);
                                      }
                                    });
                                  },
                                );
                              }),
                            ),
                          ],
                          if (repeatType != TodoRepeatType.none) ...[
                            const SizedBox(height: 8),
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
                                    firstDate:
                                        selectedDueDate ?? DateTime.now(),
                                    lastDate: DateTime(2035),
                                  );
                                  if (picked != null) {
                                    setDialogState(
                                        () => repeatEndDate = picked);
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
                        const SizedBox(height: 14),
                        const Text(
                          '세부 사항',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        ...subItems.asMap().entries.map((entry) {
                          final idx = entry.key;
                          final sub = entry.value;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Row(
                              children: [
                                const Icon(Icons.subdirectory_arrow_right,
                                    size: 16, color: Colors.grey),
                                const SizedBox(width: 6),
                                Expanded(child: Text(sub.name)),
                                IconButton(
                                  icon: const Icon(Icons.close, size: 16),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () {
                                    setDialogState(
                                        () => subItems.removeAt(idx));
                                  },
                                ),
                              ],
                            ),
                          );
                        }),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: subItemController,
                                decoration: const InputDecoration(
                                  hintText: '세부 사항 입력 후 추가',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                ),
                                onSubmitted: (val) {
                                  final text = val.trim();
                                  if (text.isNotEmpty) {
                                    setDialogState(() {
                                      subItems.add(
                                        TodoSubItem(
                                          id: DateTime.now()
                                              .microsecondsSinceEpoch
                                              .toString(),
                                          name: text,
                                        ),
                                      );
                                      subItemController.clear();
                                    });
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton.tonal(
                              onPressed: () {
                                final text = subItemController.text.trim();
                                if (text.isNotEmpty) {
                                  setDialogState(() {
                                    subItems.add(
                                      TodoSubItem(
                                        id: DateTime.now()
                                            .microsecondsSinceEpoch
                                            .toString(),
                                        name: text,
                                      ),
                                    );
                                    subItemController.clear();
                                  });
                                }
                              },
                              child: const Text('추가'),
                            ),
                          ],
                        ),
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
                      _deleteTodo(existing);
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
                  onPressed: () {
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
                    final effectiveRepeat = selectedDueDate == null
                        ? TodoRepeatType.none
                        : repeatType;

                    HapticFeedback.mediumImpact();
                    if (existing == null) {
                      widget.todos.add(
                        TodoItem(
                          id: DateTime.now().microsecondsSinceEpoch.toString(),
                          title: title,
                          dueDate: selectedDueDate,
                          dueTime: selectedDueTime,
                          repeatType: effectiveRepeat,
                          repeatInterval: parsedInterval,
                          repeatWeekdays:
                              effectiveRepeat == TodoRepeatType.weekly
                                  ? List<int>.from(repeatWeekdays)
                                  : <int>[],
                          repeatEndDate: finalEndDate,
                          repeatCount: parsedCount,
                          anchorDay:
                              effectiveRepeat == TodoRepeatType.lastDayOfMonth
                                  ? 31
                                  : selectedDueDate?.day,
                          reminderMinutesBefore: reminderMinutesBefore,
                          subItems: subItems,
                          lastEditedTime: DateTime.now(),
                        ),
                      );
                      _isOngoingExpanded = true;
                      _collapsedOngoingDateKeys
                          .remove(_dateGroupKey(selectedDueDate));
                    } else {
                      existing.title = title;
                      existing.dueDate = selectedDueDate;
                      existing.dueTime = selectedDueTime;
                      existing.repeatType = effectiveRepeat;
                      existing.repeatInterval = parsedInterval;
                      existing.repeatWeekdays =
                          effectiveRepeat == TodoRepeatType.weekly
                              ? List<int>.from(repeatWeekdays)
                              : <int>[];
                      existing.repeatEndDate = finalEndDate;
                      existing.repeatCount = parsedCount;
                      existing.anchorDay =
                          effectiveRepeat == TodoRepeatType.lastDayOfMonth
                              ? 31
                              : selectedDueDate?.day;
                      existing.reminderMinutesBefore = reminderMinutesBefore;
                      existing.subItems = subItems;
                      existing.markUpdated();
                      if (!existing.isCompleted) {
                        _collapsedOngoingDateKeys
                            .remove(_dateGroupKey(selectedDueDate));
                      }
                    }

                    _notifyParent();
                    Navigator.pop(ctx);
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

  String _dateGroupKey(DateTime? d) {
    if (d == null) return 'none';
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  String _formatDateHeader(DateTime? d, DateTime now) {
    if (d == null) return '기한 없음';
    const weekdays = ['', '월', '화', '수', '목', '금', '토', '일'];
    if (d.year == now.year) {
      return '${d.month}월 ${d.day}일 (${weekdays[d.weekday]})';
    }
    return '${d.year}년 ${d.month}월 ${d.day}일 (${weekdays[d.weekday]})';
  }

  List<_TodoDateGroup> _groupTodosByDate(List<TodoItem> list) {
    final sorted = _sortTodos(list);
    final groups = <_TodoDateGroup>[];
    String? lastKey;

    for (final todo in sorted) {
      final key = _dateGroupKey(todo.dueDate);
      if (key != lastKey) {
        lastKey = key;
        groups.add(
          _TodoDateGroup(
            key: key,
            dueDate: todo.dueDate,
            items: <TodoItem>[todo],
          ),
        );
      } else {
        groups.last.items.add(todo);
      }
    }
    return groups;
  }

  _DateSemanticBadge? _buildSemanticBadge(
    DateTime? dueDate,
    DateTime now,
    BygoPalette palette,
    ColorScheme scheme,
    bool isDark, {
    required bool isCompletedSection,
  }) {
    if (isCompletedSection || dueDate == null) return null;
    final dueUtc = DateTime.utc(dueDate.year, dueDate.month, dueDate.day);
    final todayUtc = DateTime.utc(now.year, now.month, now.day);
    final diffDays = dueUtc.difference(todayUtc).inDays;

    if (diffDays < 0) {
      return _DateSemanticBadge(
        label: '지연 D+${-diffDays}',
        textColor: palette.holidayRed,
        backgroundColor: palette.holidayBg,
      );
    }
    if (diffDays == 0) {
      return _DateSemanticBadge(
        label: '오늘',
        textColor: scheme.onPrimary,
        backgroundColor: scheme.primary,
      );
    }
    if (diffDays == 1) {
      return _DateSemanticBadge(
        label: '내일',
        textColor: scheme.primary,
        backgroundColor: scheme.primary.withValues(alpha: isDark ? 0.22 : 0.12),
      );
    }
    return null;
  }

  Widget _buildExpandCollapseAllButton({
    required Key key,
    required List<_TodoDateGroup> groups,
    required Set<String> collapsedSet,
    required BygoPalette palette,
  }) {
    final allCollapsed = groups.every((g) => collapsedSet.contains(g.key));
    return Material(
      color: palette.subtleSurface,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(999),
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() {
            final keys = groups.map((g) => g.key);
            if (allCollapsed) {
              collapsedSet.removeAll(keys);
            } else {
              collapsedSet.addAll(keys);
            }
          });
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                allCollapsed ? Icons.unfold_more : Icons.unfold_less,
                size: 14,
                color: palette.inkSecondary,
              ),
              const SizedBox(width: 2),
              Text(
                allCollapsed ? '전체 펼치기' : '전체 접기',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: palette.inkSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTodoCard(
    TodoItem todo,
    DateTime now, {
    bool showBottomDivider = true,
  }) {
    final isOverdue = todo.isOverdueAt(now);
    final scheme = Theme.of(context).colorScheme;

    return Dismissible(
      key: ValueKey('todo_${todo.id}'),
      direction: DismissDirection.horizontal,
      background: Container(
        margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: Colors.redAccent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      secondaryBackground: Container(
        margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(
          color: Colors.redAccent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      onDismissed: (_) => _deleteTodo(todo),
      child: Builder(
        builder: (context) {
          final palette = context.bygoPalette;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ListTile(
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      leading: Checkbox(
                        shape: const CircleBorder(),
                        value: todo.isCompleted,
                        activeColor: scheme.primary,
                        checkColor: scheme.onPrimary,
                        side: BorderSide(
                          color: isOverdue
                              ? palette.holidayRed
                              : palette.inkMuted,
                          width: 1.6,
                        ),
                        onChanged: (val) {
                          HapticFeedback.lightImpact();
                          setState(() {
                            todo.toggleCompleted(val ?? false, DateTime.now());
                          });
                          _notifyParent();
                        },
                      ),
                      title: Row(
                        children: [
                          Flexible(
                            child: Text(
                              todo.title,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: todo.isCompleted
                                    ? FontWeight.w400
                                    : FontWeight.w600,
                                decoration: todo.isCompleted
                                    ? TextDecoration.lineThrough
                                    : null,
                                color: todo.isCompleted
                                    ? palette.inkMuted
                                    : (isOverdue
                                        ? palette.holidayRed
                                        : palette.inkPrimary),
                              ),
                            ),
                          ),
                          if (todo.googleTaskId != null) ...[
                            const SizedBox(width: 6),
                            Icon(
                              Icons.cloud_done_outlined,
                              size: 14,
                              color: palette.inkMuted,
                            ),
                          ],
                        ],
                      ),
                      subtitle: (todo.dueTime != null ||
                              todo.isRepeating ||
                              todo.hasReminder)
                          ? Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  if (todo.dueTime != null)
                                    Text(
                                      '${todo.dueTime} 마감',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: isOverdue
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                        color: isOverdue
                                            ? palette.holidayRed
                                            : palette.inkSecondary,
                                      ),
                                    ),
                                  if (todo.hasReminder &&
                                      todo.reminderSummaryText != null)
                                    Text(
                                      todo.reminderSummaryText!,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: palette.inkMuted,
                                      ),
                                    ),
                                  if (todo.isRepeating)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: scheme.primary
                                            .withValues(alpha: 0.10),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.repeat,
                                            size: 11,
                                            color: scheme.primary,
                                          ),
                                          const SizedBox(width: 3),
                                          Text(
                                            todo.repeatSummaryText,
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w600,
                                              color: scheme.primary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            )
                          : null,
                      trailing: IconButton(
                        icon: Icon(
                          Icons.edit_outlined,
                          size: 18,
                          color: palette.inkMuted,
                        ),
                        onPressed: () => _showTodoDialog(existing: todo),
                      ),
                      onTap: () => _showTodoDialog(existing: todo),
                    ),

                    // 세부 사항(Sub-tasks) 개별 체크 리스트 (바깥 날짜 카드와 톤 분리)
                    if (todo.hasSubItems)
                      Container(
                        key: ValueKey('todo_subitems_${todo.id}'),
                        margin: const EdgeInsets.fromLTRB(56, 0, 12, 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: palette.subtleSurface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: palette.hairline,
                            width: 0.8,
                          ),
                        ),
                        child: Column(
                          children: todo.subItems.map((sub) {
                            return InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() {
                                  sub.isChecked = !sub.isChecked;
                                  todo.markUpdated();
                                });
                                _notifyParent();
                              },
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 3.5),
                                child: Row(
                                  children: [
                                    Icon(
                                      sub.isChecked
                                          ? Icons.check_box_rounded
                                          : Icons.check_box_outline_blank_rounded,
                                      size: 17,
                                      color: sub.isChecked
                                          ? palette.todoAccent
                                          : palette.inkMuted,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        sub.name,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          decoration: sub.isChecked
                                              ? TextDecoration.lineThrough
                                              : null,
                                          color: sub.isChecked
                                              ? palette.inkMuted
                                              : palette.inkSecondary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                  ],
                ),
              ),
              if (showBottomDivider)
                Divider(
                  height: 1,
                  indent: 16,
                  endIndent: 16,
                  color: palette.subtleHairline,
                ),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _buildDateGroupedCards({
    required List<_TodoDateGroup> groups,
    required DateTime now,
    required bool isCompletedSection,
    required BygoPalette palette,
    required ColorScheme scheme,
    required bool isDark,
    bool forceExpanded = false,
  }) {
    final sectionPrefix = isCompletedSection ? 'completed' : 'ongoing';
    final collapsedSet = isCompletedSection
        ? _collapsedCompletedDateKeys
        : _collapsedOngoingDateKeys;

    return groups.map((group) {
      final isCollapsed = !forceExpanded && collapsedSet.contains(group.key);
      final badge = _buildSemanticBadge(
        group.dueDate,
        now,
        palette,
        scheme,
        isDark,
        isCompletedSection: isCompletedSection,
      );
      final isOverdueHeader = !isCompletedSection &&
          group.dueDate != null &&
          DateTime(
            group.dueDate!.year,
            group.dueDate!.month,
            group.dueDate!.day,
            23,
            59,
            59,
          ).isBefore(now);

      return Container(
        key: ValueKey('todo_date_card_${sectionPrefix}_${group.key}'),
        margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        decoration: BoxDecoration(
          color: palette.cardSurface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: palette.hairline, width: 1),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(13),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  key: ValueKey(
                    'todo_date_header_${sectionPrefix}_${group.key}',
                  ),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      if (isCollapsed) {
                        collapsedSet.remove(group.key);
                      } else {
                        collapsedSet.add(group.key);
                      }
                    });
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    child: Row(
                      children: [
                        if (badge != null) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: badge.backgroundColor,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              badge.label,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: badge.textColor,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: Text(
                            _formatDateHeader(group.dueDate, now),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: isOverdueHeader
                                  ? palette.holidayRed
                                  : palette.inkPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: palette.subtleSurface,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${group.items.length}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: palette.inkSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          isCollapsed
                              ? Icons.keyboard_arrow_down
                              : Icons.keyboard_arrow_up,
                          size: 18,
                          color: palette.inkMuted,
                        ),
                      ],
                    ),
                  ),
                ),
                if (!isCollapsed) ...[
                  Divider(height: 1, color: palette.subtleHairline),
                  for (int i = 0; i < group.items.length; i++)
                    _buildTodoCard(
                      group.items[i],
                      now,
                      showBottomDivider: i < group.items.length - 1,
                    ),
                ],
              ],
            ),
          ),
        ),
      );
    }).toList();
  }

  List<RefreshTask> _sortRefreshTasks(List<RefreshTask> list) {
    final copy = List<RefreshTask>.from(list);
    copy.sort((a, b) {
      switch (_refreshSortOrder) {
        case _RefreshSortOrder.newest:
          return b.createdAt.compareTo(a.createdAt);
        case _RefreshSortOrder.shortestFirst:
          if (a.hasDuration != b.hasDuration) {
            return a.hasDuration ? -1 : 1;
          }
          if (a.hasDuration && b.hasDuration) {
            final cmp = a.durationMinutes!.compareTo(b.durationMinutes!);
            if (cmp != 0) return cmp;
          }
          return b.createdAt.compareTo(a.createdAt);
        case _RefreshSortOrder.longestFirst:
          if (a.hasDuration != b.hasDuration) {
            return a.hasDuration ? -1 : 1;
          }
          if (a.hasDuration && b.hasDuration) {
            final cmp = b.durationMinutes!.compareTo(a.durationMinutes!);
            if (cmp != 0) return cmp;
          }
          return b.createdAt.compareTo(a.createdAt);
      }
    });
    return copy;
  }

  void _deleteRefreshTask(RefreshTask task) {
    final snapshot = _refreshTasks
        .map((t) => t.copyWith(lastEditedTime: t.lastEditedTime))
        .toList();

    HapticFeedback.mediumImpact();
    _refreshTasks.removeWhere((t) => t.id == task.id);
    _notifyRefreshChanged();

    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text("'${task.title}' 리프레시 태스크가 삭제되었습니다."),
        behavior: SnackBarBehavior.floating,
        action: SnackBarAction(
          label: '실행 취소',
          onPressed: () {
            HapticFeedback.lightImpact();
            _refreshTasks
              ..clear()
              ..addAll(snapshot);
            _notifyRefreshChanged();
          },
        ),
      ),
    );
  }

  void _showRefreshTaskDialog({RefreshTask? existing}) {
    HapticFeedback.selectionClick();
    final titleController =
        TextEditingController(text: existing?.title ?? '');
    final existingDuration = existing?.durationMinutes;
    bool isCustomDuration = existingDuration != null &&
        !_durationPresets.contains(existingDuration);
    int? selectedDuration = isCustomDuration ? null : existingDuration;
    final customDurationController = TextEditingController(
      text: isCustomDuration ? '$existingDuration' : '',
    );
    final tagController = TextEditingController(text: existing?.tag ?? '');
    final memoController = TextEditingController(text: existing?.memo ?? '');
    RefreshRepeatType repeatType =
        existing?.repeatType ?? RefreshRepeatType.none;
    final intervalController = TextEditingController(
      text: (existing?.repeatInterval ?? 1).toString(),
    );

    String? titleError;
    String? durationError;

    showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final scheme = Theme.of(ctx).colorScheme;
            return AlertDialog(
              title: Text(existing == null ? '리프레시 태스크 추가' : '리프레시 태스크 수정'),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: titleController,
                        decoration: InputDecoration(
                          labelText: '제목 *',
                          hintText: '예: 창문 열고 5분 스트레칭',
                          border: const OutlineInputBorder(),
                          errorText: titleError,
                        ),
                        onChanged: (_) {
                          if (titleError != null) {
                            setDialogState(() => titleError = null);
                          }
                        },
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        '소요 시간',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          ChoiceChip(
                            label: const Text('미지정'),
                            selected:
                                !isCustomDuration && selectedDuration == null,
                            onSelected: (_) => setDialogState(() {
                              isCustomDuration = false;
                              selectedDuration = null;
                              durationError = null;
                            }),
                          ),
                          ..._durationPresets.map((mins) {
                            return ChoiceChip(
                              label: Text('$mins분'),
                              selected: !isCustomDuration &&
                                  selectedDuration == mins,
                              onSelected: (_) => setDialogState(() {
                                isCustomDuration = false;
                                selectedDuration = mins;
                                durationError = null;
                              }),
                            );
                          }),
                          ChoiceChip(
                            label: const Text('직접 입력'),
                            selected: isCustomDuration,
                            onSelected: (_) => setDialogState(() {
                              isCustomDuration = true;
                              selectedDuration = null;
                              durationError = null;
                            }),
                          ),
                        ],
                      ),
                      if (isCustomDuration) ...[
                        const SizedBox(height: 8),
                        TextField(
                          controller: customDurationController,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          decoration: InputDecoration(
                            labelText: '소요 시간 (분)',
                            hintText: '예: 20',
                            suffixText: '분',
                            border: const OutlineInputBorder(),
                            isDense: true,
                            errorText: durationError,
                          ),
                          onChanged: (_) {
                            if (durationError != null) {
                              setDialogState(() => durationError = null);
                            }
                          },
                        ),
                      ],
                      const SizedBox(height: 14),
                      const Text(
                        '카테고리 / 분위기 태그',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: _refreshTagPresets.map((preset) {
                          final selected = tagController.text.trim() == preset;
                          return ChoiceChip(
                            label: Text('#$preset'),
                            selected: selected,
                            onSelected: (_) => setDialogState(() {
                              tagController.text = selected ? '' : preset;
                            }),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: tagController,
                        decoration: const InputDecoration(
                          labelText: '태그 직접 입력 (선택)',
                          hintText: '예: 산책, 물 마시기',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (_) => setDialogState(() {}),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: memoController,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: '메모 / 설명 (선택)',
                          hintText: '부담 없이 떠올릴 수 있는 짧은 힌트',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        '반복',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: RefreshRepeatType.values.map((type) {
                          return ChoiceChip(
                            label: Text(type.unitLabel),
                            selected: repeatType == type,
                            onSelected: (_) => setDialogState(() {
                              repeatType = type;
                            }),
                          );
                        }).toList(),
                      ),
                      if (repeatType != RefreshRepeatType.none) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            SizedBox(
                              width: 84,
                              child: TextField(
                                controller: intervalController,
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                                decoration: const InputDecoration(
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                  labelText: '간격',
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              repeatType.unitLabel,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('취소'),
                ),
                FilledButton(
                  onPressed: () {
                    final title = titleController.text.trim();
                    if (title.isEmpty) {
                      setDialogState(
                        () => titleError = '제목을 입력해 주세요.',
                      );
                      return;
                    }

                    int? resolvedDuration = selectedDuration;
                    if (isCustomDuration) {
                      final parsed =
                          int.tryParse(customDurationController.text.trim());
                      if (parsed == null || parsed <= 0) {
                        setDialogState(
                          () => durationError = '1분 이상의 숫자를 입력해 주세요.',
                        );
                        return;
                      }
                      resolvedDuration = parsed;
                    }

                    final rawInterval =
                        int.tryParse(intervalController.text.trim()) ?? 1;
                    final interval = rawInterval < 1 ? 1 : rawInterval;
                    final tag = tagController.text.trim();
                    final memo = memoController.text.trim();
                    final now = DateTime.now();

                    if (existing == null) {
                      _refreshTasks.add(
                        RefreshTask(
                          id: 'refresh_${now.microsecondsSinceEpoch}',
                          title: title,
                          durationMinutes: resolvedDuration,
                          memo: memo.isEmpty ? null : memo,
                          tag: tag.isEmpty ? null : tag,
                          repeatType: repeatType,
                          repeatInterval: interval,
                          createdAt: now,
                          lastEditedTime: now,
                        ),
                      );
                    } else {
                      existing.title = title;
                      existing.durationMinutes = resolvedDuration;
                      existing.memo = memo.isEmpty ? null : memo;
                      existing.tag = tag.isEmpty ? null : tag;
                      existing.repeatType = repeatType;
                      existing.repeatInterval = interval;
                      if (existing.isCompleted) {
                        if (existing.isRepeating) {
                          final baseDate = RefreshTask.logicalDayFor(
                            existing.completedAt ?? now,
                            dailyResetTime: widget.dailyResetTime,
                          );
                          existing.anchorDay =
                              existing.repeatType == RefreshRepeatType.monthly
                                  ? (existing.anchorDay ?? baseDate.day)
                                  : null;
                          existing.nextActivationDate =
                              existing.calculateNextCycleDate(baseDate);
                        } else {
                          existing.anchorDay = null;
                          existing.nextActivationDate = null;
                        }
                      } else if (existing.repeatType !=
                          RefreshRepeatType.monthly) {
                        existing.anchorDay = null;
                      }
                      existing.markUpdated();
                    }

                    _notifyRefreshChanged();
                    Navigator.pop(ctx);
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

  Widget _buildRefreshTaskCard(
    RefreshTask task, {
    bool showBottomDivider = true,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final palette = context.bygoPalette;
    final hasMeta = task.hasDuration ||
        task.tag != null ||
        task.isRepeating ||
        (task.isCompleted &&
            task.isRepeating &&
            task.nextActivationDate != null);

    return Dismissible(
      key: ValueKey('refresh_${task.id}'),
      direction: DismissDirection.horizontal,
      background: Container(
        margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: Colors.redAccent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      secondaryBackground: Container(
        margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(
          color: Colors.redAccent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      onDismissed: (_) => _deleteRefreshTask(task),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              leading: Checkbox(
                shape: const CircleBorder(),
                value: task.isCompleted,
                activeColor: palette.inkPrimary,
                checkColor: palette.canvas,
                side: BorderSide(color: palette.inkMuted, width: 1.6),
                onChanged: (val) {
                  HapticFeedback.lightImpact();
                  task.toggleCompleted(
                    val ?? false,
                    DateTime.now(),
                    dailyResetTime: widget.dailyResetTime,
                  );
                  _notifyRefreshChanged();
                },
              ),
              title: Text(
                task.title,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight:
                      task.isCompleted ? FontWeight.w400 : FontWeight.w600,
                  decoration:
                      task.isCompleted ? TextDecoration.lineThrough : null,
                  color:
                      task.isCompleted ? palette.inkMuted : palette.inkPrimary,
                ),
              ),
              subtitle: (task.memo != null || hasMeta)
                  ? Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (task.memo != null)
                            Padding(
                              padding: EdgeInsets.only(bottom: hasMeta ? 6 : 0),
                              child: Text(
                                task.memo!,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: task.isCompleted
                                      ? palette.inkMuted
                                      : palette.inkSecondary,
                                ),
                              ),
                            ),
                          if (hasMeta)
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (task.hasDuration &&
                                    task.durationLabel != null)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: palette.todoBg,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.timer_outlined,
                                          size: 11.5,
                                          color: palette.todoAccent,
                                        ),
                                        const SizedBox(width: 3),
                                        Text(
                                          task.durationLabel!,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w600,
                                            color: palette.todoAccent,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                if (task.tag != null)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: palette.subtleSurface,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      '#${task.tag}',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: palette.inkSecondary,
                                      ),
                                    ),
                                  ),
                                if (task.isRepeating)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: scheme.primary
                                          .withValues(alpha: 0.10),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.repeat,
                                          size: 11,
                                          color: scheme.primary,
                                        ),
                                        const SizedBox(width: 3),
                                        Text(
                                          task.repeatSummaryText,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w600,
                                            color: scheme.primary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                if (task.isCompleted &&
                                    task.isRepeating &&
                                    task.nextActivationDate != null)
                                  Text(
                                    '${task.nextActivationDate!.month}/${task.nextActivationDate!.day} 복귀 예정',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: palette.inkMuted,
                                    ),
                                  ),
                              ],
                            ),
                        ],
                      ),
                    )
                  : null,
              trailing: IconButton(
                icon: Icon(
                  Icons.edit_outlined,
                  size: 18,
                  color: palette.inkMuted,
                ),
                onPressed: () => _showRefreshTaskDialog(existing: task),
              ),
              onTap: () => _showRefreshTaskDialog(existing: task),
            ),
          ),
          if (showBottomDivider)
            Divider(
              height: 1,
              indent: 16,
              endIndent: 16,
              color: palette.subtleHairline,
            ),
        ],
      ),
    );
  }

  Widget _buildRefreshListCard({
    required Key key,
    required List<RefreshTask> tasks,
    required BygoPalette palette,
  }) {
    return Container(
      key: key,
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      decoration: BoxDecoration(
        color: palette.cardSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.hairline, width: 1),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(13),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (int i = 0; i < tasks.length; i++)
                _buildRefreshTaskCard(
                  tasks[i],
                  showBottomDivider: i < tasks.length - 1,
                ),
            ],
          ),
        ),
      ),
    );
  }

  bool _matchesQuickFilter(TodoItem todo, DateTime now) {
    switch (_quickFilter) {
      case _TodoQuickFilter.all:
        return true;
      case _TodoQuickFilter.today:
        return todo.dueDate != null &&
            todo.dueDate!.year == now.year &&
            todo.dueDate!.month == now.month &&
            todo.dueDate!.day == now.day;
      case _TodoQuickFilter.overdue:
        return todo.isOverdueAt(now);
      case _TodoQuickFilter.noDue:
        return todo.dueDate == null;
    }
  }

  String _emptyOngoingTodoMessage() {
    switch (_quickFilter) {
      case _TodoQuickFilter.all:
        return '진행 중인 할 일이 없습니다.';
      case _TodoQuickFilter.today:
        return '오늘 마감인 할 일이 없습니다.';
      case _TodoQuickFilter.overdue:
        return '지연된 할 일이 없습니다.';
      case _TodoQuickFilter.noDue:
        return '기한 없는 할 일이 없습니다.';
    }
  }

  Widget _buildQuickFilterBar(BygoPalette palette, ColorScheme scheme) {
    const items = <(_TodoQuickFilter, String)>[
      (_TodoQuickFilter.all, '전체'),
      (_TodoQuickFilter.today, '오늘'),
      (_TodoQuickFilter.overdue, '지연'),
      (_TodoQuickFilter.noDue, '기한 없음'),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (int i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              ChoiceChip(
                key: ValueKey('todo_quick_filter_${items[i].$1.name}'),
                label: Text(items[i].$2),
                selected: _quickFilter == items[i].$1,
                showCheckmark: false,
                side: BorderSide.none,
                shape: const StadiumBorder(),
                visualDensity: VisualDensity.compact,
                backgroundColor: palette.subtleSurface,
                selectedColor: scheme.primary,
                labelStyle: TextStyle(
                  fontSize: 12,
                  fontWeight: _quickFilter == items[i].$1
                      ? FontWeight.w600
                      : FontWeight.w500,
                  color: _quickFilter == items[i].$1
                      ? scheme.onPrimary
                      : palette.inkSecondary,
                ),
                onSelected: (_) {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _quickFilter = items[i].$1;
                    _todoCacheVersion++;
                  });
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildRefreshBody(
    BuildContext context,
    BygoPalette palette,
    ColorScheme scheme,
    String query,
  ) {
    _ensureRefreshDerived(query);
    final ongoingTasks = _cachedRefreshOngoing;
    final completedTasks = _cachedRefreshCompleted;

    if (query.isNotEmpty && ongoingTasks.isEmpty && completedTasks.isEmpty) {
      return Center(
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
              '검색 결과가 없습니다.',
              style: TextStyle(color: palette.inkMuted),
            ),
          ],
        ),
      );
    }

    final effectiveOngoingExpanded = _isRefreshOngoingExpanded ||
        (query.isNotEmpty && ongoingTasks.isNotEmpty);
    final effectiveCompletedExpanded = _isRefreshCompletedExpanded ||
        (query.isNotEmpty && completedTasks.isNotEmpty);

    return ListView(
      padding: const EdgeInsets.only(top: 8, bottom: 88),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                Text(
                  '정렬',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: palette.inkMuted,
                  ),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('최신순'),
                  selected: _refreshSortOrder == _RefreshSortOrder.newest,
                  onSelected: (_) {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _refreshSortOrder = _RefreshSortOrder.newest;
                      _refreshCacheVersion++;
                    });
                  },
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: const Text('짧은 순'),
                  selected:
                      _refreshSortOrder == _RefreshSortOrder.shortestFirst,
                  onSelected: (_) {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _refreshSortOrder = _RefreshSortOrder.shortestFirst;
                      _refreshCacheVersion++;
                    });
                  },
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: const Text('긴 순'),
                  selected: _refreshSortOrder == _RefreshSortOrder.longestFirst,
                  onSelected: (_) {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _refreshSortOrder = _RefreshSortOrder.longestFirst;
                      _refreshCacheVersion++;
                    });
                  },
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 16, 4),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () {
              HapticFeedback.selectionClick();
              setState(
                () => _isRefreshOngoingExpanded = !_isRefreshOngoingExpanded,
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Text(
                    '진행 중 (${ongoingTasks.length})',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: palette.inkPrimary,
                    ),
                  ),
                  const Spacer(),
                  Icon(
                    effectiveOngoingExpanded
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                    color: palette.inkMuted,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (effectiveOngoingExpanded)
          if (ongoingTasks.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 24),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.spa_outlined,
                      size: 30,
                      color: palette.inkMuted,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '등록된 리프레시 태스크가 없습니다.\n5~30분 안에 가볍게 끝내는 틈새 할 일을 + 버튼으로 추가해 보세요.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: palette.inkMuted,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            _buildRefreshListCard(
              key: const ValueKey('refresh_ongoing_card'),
              tasks: ongoingTasks,
              palette: palette,
            ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Divider(height: 1, color: palette.hairline),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () {
              HapticFeedback.selectionClick();
              setState(
                () => _isRefreshCompletedExpanded =
                    !_isRefreshCompletedExpanded,
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Text(
                    '완료됨 (${completedTasks.length})',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: palette.inkPrimary,
                    ),
                  ),
                  const Spacer(),
                  Icon(
                    effectiveCompletedExpanded
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                    color: palette.inkMuted,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (effectiveCompletedExpanded)
          if (completedTasks.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.check_circle_outline,
                      size: 22,
                      color: palette.inkMuted,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '완료된 리프레시 태스크가 없습니다.',
                      style: TextStyle(color: palette.inkMuted),
                    ),
                  ],
                ),
              ),
            )
          else
            _buildRefreshListCard(
              key: const ValueKey('refresh_completed_card'),
              tasks: completedTasks,
              palette: palette,
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final palette = context.bygoPalette;
    final now = DateTime.now();
    final scheme = Theme.of(context).colorScheme;
    final query = widget.searchQuery.trim().toLowerCase();
    final isSearching = query.isNotEmpty;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isRefreshMode = _activeMode == _TodoTabMode.refresh;

    if (!isRefreshMode) {
      _ensureTodoDerived(now, query);
    }
    final ongoingTodos = isRefreshMode ? const <TodoItem>[] : _cachedOngoingTodos;
    final completedTodos =
        isRefreshMode ? const <TodoItem>[] : _cachedCompletedTodos;
    final ongoingGroups =
        isRefreshMode ? const <_TodoDateGroup>[] : _cachedOngoingGroups;
    final completedGroups =
        isRefreshMode ? const <_TodoDateGroup>[] : _cachedCompletedGroups;
    final effectiveOngoingExpanded =
        _isOngoingExpanded || (isSearching && ongoingTodos.isNotEmpty);
    final effectiveCompletedExpanded =
        _isCompletedExpanded || (isSearching && completedTodos.isNotEmpty);

    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<_TodoTabMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment<_TodoTabMode>(
                    value: _TodoTabMode.todos,
                    label: Text('할 일'),
                  ),
                  ButtonSegment<_TodoTabMode>(
                    value: _TodoTabMode.refresh,
                    label: Text('리프레시'),
                  ),
                ],
                selected: {_activeMode},
                onSelectionChanged: (selection) {
                  if (selection.isEmpty) return;
                  final nextMode = selection.first;
                  if (nextMode == _activeMode) return;
                  HapticFeedback.selectionClick();
                  setState(() => _activeMode = nextMode);
                },
              ),
            ),
          ),
          if (widget.showTips && !isSearching)
            BygoTipBanner(
              icon: isRefreshMode ? Icons.spa_outlined : Icons.swipe_outlined,
              text: isRefreshMode
                  ? '팁: 쉬는 시간이나 집중이 떨어질 때 가볍게 해낼 수 있는 일을 모아 두고, 좌우로 밀어 삭제할 수 있습니다.'
                  : '팁: 할 일을 좌우로 밀면 삭제되며, 반복 할 일은 완료 후 다음 주기 하루 시작 시간에 자동으로 진행 중으로 복귀합니다.',
              margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              closeButtonKey: const ValueKey('todo_tip_close_button'),
              onDismiss: widget.onDismissTips,
            ),
          Expanded(
            child: isRefreshMode
                ? _buildRefreshBody(context, palette, scheme, query)
                : (isSearching &&
                        ongoingTodos.isEmpty &&
                        completedTodos.isEmpty)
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
                              '검색 결과가 없습니다.',
                              style: TextStyle(color: palette.inkMuted),
                            ),
                          ],
                        ),
                      )
                    : ListView(
                        padding: const EdgeInsets.only(top: 6, bottom: 88),
                        children: [
                          _buildQuickFilterBar(palette, scheme),
                          // --- [진행 중] 섹션 헤더 ---
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 6, 16, 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      setState(() => _isOngoingExpanded =
                                          !_isOngoingExpanded);
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 6,
                                      ),
                                      child: Row(
                                        children: [
                                          Text(
                                            '진행 중 (${ongoingTodos.length})',
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                              color: palette.inkPrimary,
                                            ),
                                          ),
                                          const Spacer(),
                                          Icon(
                                            effectiveOngoingExpanded
                                                ? Icons.keyboard_arrow_up
                                                : Icons.keyboard_arrow_down,
                                            color: palette.inkMuted,
                                            size: 20,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                if (effectiveOngoingExpanded &&
                                    !isSearching &&
                                    ongoingGroups.isNotEmpty) ...[
                                  const SizedBox(width: 6),
                                  _buildExpandCollapseAllButton(
                                    key: const ValueKey(
                                      'todo_toggle_all_ongoing',
                                    ),
                                    groups: ongoingGroups,
                                    collapsedSet: _collapsedOngoingDateKeys,
                                    palette: palette,
                                  ),
                                ],
                              ],
                            ),
                          ),

                          if (effectiveOngoingExpanded)
                            if (ongoingTodos.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 28,
                                  horizontal: 24,
                                ),
                                child: Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        _quickFilter == _TodoQuickFilter.all
                                            ? Icons.task_alt_outlined
                                            : Icons.filter_list_off_outlined,
                                        size: 30,
                                        color: palette.inkMuted,
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        _emptyOngoingTodoMessage(),
                                        style:
                                            TextStyle(color: palette.inkMuted),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            else
                              ..._buildDateGroupedCards(
                                groups: ongoingGroups,
                                now: now,
                                isCompletedSection: false,
                                palette: palette,
                                scheme: scheme,
                                isDark: isDark,
                                forceExpanded: isSearching,
                              ),

                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 12,
                            ),
                            child: Divider(height: 1, color: palette.hairline),
                          ),

                          // --- [완료됨] 섹션 헤더 ---
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 4, 16, 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      setState(() => _isCompletedExpanded =
                                          !_isCompletedExpanded);
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 6,
                                      ),
                                      child: Row(
                                        children: [
                                          Text(
                                            '완료됨 (${completedTodos.length})',
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                              color: palette.inkPrimary,
                                            ),
                                          ),
                                          const Spacer(),
                                          Icon(
                                            effectiveCompletedExpanded
                                                ? Icons.keyboard_arrow_up
                                                : Icons.keyboard_arrow_down,
                                            color: palette.inkMuted,
                                            size: 20,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                if (effectiveCompletedExpanded &&
                                    !isSearching &&
                                    completedGroups.isNotEmpty) ...[
                                  const SizedBox(width: 6),
                                  _buildExpandCollapseAllButton(
                                    key: const ValueKey(
                                      'todo_toggle_all_completed',
                                    ),
                                    groups: completedGroups,
                                    collapsedSet: _collapsedCompletedDateKeys,
                                    palette: palette,
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (effectiveCompletedExpanded)
                            if (completedTodos.isEmpty)
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 16),
                                child: Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.check_circle_outline,
                                        size: 22,
                                        color: palette.inkMuted,
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        '완료된 할 일이 없습니다.',
                                        style:
                                            TextStyle(color: palette.inkMuted),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            else
                              ..._buildDateGroupedCards(
                                groups: completedGroups,
                                now: now,
                                isCompletedSection: true,
                                palette: palette,
                                scheme: scheme,
                                isDark: isDark,
                                forceExpanded: isSearching,
                              ),
                        ],
                      ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'todo_fab',
        tooltip: isRefreshMode ? '리프레시 태스크 추가' : '할 일 추가',
        shape: const CircleBorder(),
        onPressed: () =>
            isRefreshMode ? _showRefreshTaskDialog() : _showTodoDialog(),
        child: const Icon(Icons.add, size: 26),
      ),
    );
  }
}