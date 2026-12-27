import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/schedule_model.dart';
import '../models/situation_model.dart';
import '../theme/app_theme.dart';
import '../widgets/bygo_tip_banner.dart';

class SituationScreen extends StatefulWidget {
  final List<Situation> situations;
  final List<Schedule> schedules;
  final bool showTips;
  final String searchQuery;
  final VoidCallback? onDismissTips;
  final String? selectedSituationId;
  final ValueChanged<String?>? onSelectedSituationChanged;
  final ValueChanged<String?>? onSelectSituation;
  final ValueChanged<List<Situation>> onSituationsChanged;
  final ValueChanged<List<Schedule>>? onSchedulesChanged;
  final ValueChanged<Situation>? onChecklistCompleted;

  const SituationScreen({
    super.key,
    required this.situations,
    this.schedules = const [],
    this.showTips = true,
    this.searchQuery = '',
    this.onDismissTips,
    this.selectedSituationId,
    this.onSelectedSituationChanged,
    this.onSelectSituation,
    required this.onSituationsChanged,
    this.onSchedulesChanged,
    this.onChecklistCompleted,
  });

  @override
  State<SituationScreen> createState() => _SituationScreenState();
}

class _SituationScreenState extends State<SituationScreen>
    with AutomaticKeepAliveClientMixin<SituationScreen> {
  @override
  bool get wantKeepAlive => true;
  String? _internalSelectedSituationId;

  // 다중 선택 및 순서 변경 모드 상태
  bool _isMultiSelectMode = false;
  final Set<String> _multiSelectedIds = <String>{};

  static const List<Color> _availableColors = [
    Colors.blue,
    Colors.green,
    Colors.orange,
    Colors.purple,
    Colors.red,
    Colors.teal,
    Colors.indigo,
    Colors.pink,
  ];

  String? get _effectiveSelectedId =>
      widget.selectedSituationId ?? _internalSelectedSituationId;

  void _updateSelectedSituationId(String? id) {
    setState(() => _internalSelectedSituationId = id);
    widget.onSelectedSituationChanged?.call(id);
    widget.onSelectSituation?.call(id);
  }

  Situation? get _selectedSituation {
    final targetId = _effectiveSelectedId;
    if (targetId == null) return null;
    for (final s in widget.situations) {
      if (s.id == targetId) return s;
    }
    return null;
  }

  void _notifyParent() {
    setState(() {});
    widget.onSituationsChanged(widget.situations);
  }

  /// 일정의 날짜와 "HH:mm" 문자열을 결합하여 DateTime으로 변환
  DateTime? _parseRecordDateTime(DateTime date, String timeStr) {
    final parts = timeStr.split(':');
    if (parts.length != 2) return null;
    final hh = int.tryParse(parts[0]);
    final mm = int.tryParse(parts[1]);
    if (hh == null || mm == null) return null;
    return DateTime(date.year, date.month, date.day, hh, mm);
  }

  /// 체크리스트 100% 달성 시 당일 캘린더에 완료 기록 추가 (30분 이내 확인 바텀시트 / 30분 초과 다중 기록 자동 추가)
  Future<void> _handleChecklistCompletedRecord(Situation situation) async {
    if (widget.onChecklistCompleted != null) {
      widget.onChecklistCompleted!(situation);
      return;
    }
    if (widget.onSchedulesChanged == null) return;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final currentTimeStr = '$hh:$mm';
    final recordTitle = '${situation.name} 체크리스트 완료';

    // 당일 동일 상황의 가장 최근 자동 기록 탐색
    Schedule? latestRecord;
    DateTime? latestRecordTime;
    for (final sc in widget.schedules) {
      if (!sc.isDeleted &&
          sc.isAutoRecord &&
          (sc.situationName == situation.name ||
              sc.tag.trim() == situation.name.trim()) &&
          sc.date.year == today.year &&
          sc.date.month == today.month &&
          sc.date.day == today.day) {
        final parsed = _parseRecordDateTime(today, sc.time) ?? sc.lastEditedTime;
        if (latestRecord == null ||
            parsed.isAfter(latestRecordTime!) ||
            (parsed.isAtSameMomentAs(latestRecordTime) &&
                sc.lastEditedTime.isAfter(latestRecord.lastEditedTime))) {
          latestRecord = sc;
          latestRecordTime = parsed;
        }
      }
    }

    if (latestRecord == null || latestRecordTime == null) {
      _addNewCompletedRecord(
        situation: situation,
        now: now,
        today: today,
        currentTimeStr: currentTimeStr,
        recordTitle: recordTitle,
        isAdditional: false,
      );
      return;
    }

    final diffMinutes = now.difference(latestRecordTime).inMinutes;
    if (diffMinutes >= 0 && diffMinutes <= 30) {
      final choice = await _showDuplicateRecordBottomSheet(
        situationName: situation.name,
        previousTimeStr: latestRecord.time,
        currentTimeStr: currentTimeStr,
      );
      if (!mounted) return;

      if (choice == 'update') {
        _updateExistingCompletedRecord(
          situation: situation,
          existingRecord: latestRecord,
          today: today,
          currentTimeStr: currentTimeStr,
          recordTitle: recordTitle,
        );
      } else if (choice == 'add') {
        _addNewCompletedRecord(
          situation: situation,
          now: now,
          today: today,
          currentTimeStr: currentTimeStr,
          recordTitle: recordTitle,
          isAdditional: true,
        );
      } else {
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('체크리스트가 완료되었습니다. (캘린더 기록 유지)'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } else {
      // 30분 초과 시 별도 팝업 없이 새로운 외출 기록으로 자동 추가
      _addNewCompletedRecord(
        situation: situation,
        now: now,
        today: today,
        currentTimeStr: currentTimeStr,
        recordTitle: recordTitle,
        isAdditional: true,
      );
    }
  }

  Future<String?> _showDuplicateRecordBottomSheet({
    required String situationName,
    required String previousTimeStr,
    required String currentTimeStr,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return showModalBottomSheet<String>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: scheme.outlineVariant,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Text(
                  '방금 전($previousTimeStr) 완료된 \'$situationName\' 기록이 있습니다.\n현재 시각($currentTimeStr)으로 어떻게 처리할까요?',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          HapticFeedback.lightImpact();
                          Navigator.of(ctx).pop('update');
                        },
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                        ),
                        child: const Text('기존 시간 갱신'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: () {
                          HapticFeedback.lightImpact();
                          Navigator.of(ctx).pop('add');
                        },
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                        ),
                        child: const Text('새 기록 추가'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _updateExistingCompletedRecord({
    required Situation situation,
    required Schedule existingRecord,
    required DateTime today,
    required String currentTimeStr,
    required String recordTitle,
  }) {
    setState(() {
      existingRecord.time = currentTimeStr;
      existingRecord.title = recordTitle;
      existingRecord.setAllChecklistItemsChecked(
        today,
        situation.items.map((e) => e.id),
        true,
      );
      existingRecord.markUpdated();
    });
    widget.onSchedulesChanged!(widget.schedules);

    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          "🎉 '${situation.name}' 완료 기록 시각이 $currentTimeStr로 갱신되었습니다.",
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _addNewCompletedRecord({
    required Situation situation,
    required DateTime now,
    required DateTime today,
    required String currentTimeStr,
    required String recordTitle,
    required bool isAdditional,
  }) {
    final newlyAdded = Schedule(
      id: 'record_${now.microsecondsSinceEpoch}',
      date: today,
      title: recordTitle,
      time: currentTimeStr,
      tags: <String>[situation.name],
      situationName: situation.name,
      isAutoRecord: true,
      checkedItemIdsByDate: situation.items.isEmpty
          ? null
          : <String, List<String>>{
              Schedule.dateKey(today):
                  situation.items.map((e) => e.id).toList(),
            },
      lastEditedTime: now,
    );

    setState(() {
      widget.schedules.add(newlyAdded);
    });
    widget.onSchedulesChanged!(widget.schedules);

    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isAdditional
              ? "🎉 '${situation.name}' 외출 기록이 캘린더에 추가되었습니다."
              : "🎉 '${situation.name}' 체크리스트 완료! 캘린더에 기록이 자동 추가되었습니다.",
        ),
        behavior: SnackBarBehavior.floating,
        action: SnackBarAction(
          label: '실행 취소',
          onPressed: () {
            HapticFeedback.lightImpact();
            setState(() => widget.schedules.remove(newlyAdded));
            widget.onSchedulesChanged!(widget.schedules);
          },
        ),
      ),
    );
  }

  void _exitMultiSelectMode() {
    HapticFeedback.selectionClick();
    setState(() {
      _isMultiSelectMode = false;
      _multiSelectedIds.clear();
    });
  }

  void _deleteSelectedSituations() {
    if (_multiSelectedIds.isEmpty) {
      _exitMultiSelectMode();
      return;
    }

    final backupList = List<Situation>.from(widget.situations);
    final deletedCount = _multiSelectedIds.length;

    HapticFeedback.heavyImpact();
    setState(() {
      widget.situations.removeWhere((s) => _multiSelectedIds.contains(s.id));
      if (_effectiveSelectedId != null &&
          _multiSelectedIds.contains(_effectiveSelectedId)) {
        _updateSelectedSituationId(null);
      }
      _multiSelectedIds.clear();
      _isMultiSelectMode = false;
    });
    widget.onSituationsChanged(widget.situations);

    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$deletedCount개의 외출 상황이 삭제되었습니다.'),
        behavior: SnackBarBehavior.floating,
        action: SnackBarAction(
          label: '실행 취소',
          onPressed: () {
            HapticFeedback.lightImpact();
            setState(() {
              widget.situations
                ..clear()
                ..addAll(backupList);
            });
            widget.onSituationsChanged(widget.situations);
          },
        ),
      ),
    );
  }

  void _toggleAllItems(Situation situation) {
    final wasAllChecked = situation.isAllChecked;
    final targetState = !wasAllChecked;
    if (targetState) {
      HapticFeedback.heavyImpact();
    } else {
      HapticFeedback.mediumImpact();
    }
    for (final item in situation.items) {
      item.isChecked = targetState;
    }
    _notifyParent();
    if (!wasAllChecked && situation.isAllChecked) {
      _handleChecklistCompletedRecord(situation);
    }
  }

  void _toggleSingleItem(Situation situation, ChecklistItem item) {
    final wasAllChecked = situation.isAllChecked;
    item.isChecked = !item.isChecked;
    if (situation.isAllChecked) {
      HapticFeedback.heavyImpact();
    } else {
      HapticFeedback.lightImpact();
    }
    _notifyParent();
    if (!wasAllChecked && situation.isAllChecked) {
      _handleChecklistCompletedRecord(situation);
    }
  }

  void _deleteChecklistItem(Situation situation, int index) {
    final removedItem = situation.items.removeAt(index);
    HapticFeedback.mediumImpact();
    _notifyParent();

    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text("'${removedItem.name}' 항목이 삭제되었습니다."),
        behavior: SnackBarBehavior.floating,
        action: SnackBarAction(
          label: '실행 취소',
          onPressed: () {
            HapticFeedback.lightImpact();
            final insertIndex = index.clamp(0, situation.items.length);
            situation.items.insert(insertIndex, removedItem);
            _notifyParent();
          },
        ),
      ),
    );
  }

  void _showSituationDialog({Situation? existing}) {
    HapticFeedback.selectionClick();
    final nameController = TextEditingController(text: existing?.name ?? '');
    int selectedIconCode =
        existing?.iconCodePoint ?? Situation.availableIcons.first.codePoint;
    int selectedColorValue =
        existing?.colorValue ?? Colors.blue.toARGB32();

    showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: Text(existing == null ? '새 외출 상황 추가' : '외출 상황 수정'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: nameController,
                      decoration: const InputDecoration(
                        labelText: '상황 이름',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      '아이콘 선택',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: Situation.availableIcons.map((icon) {
                        final isSelected = icon.codePoint == selectedIconCode;
                        return InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setDialogState(
                              () => selectedIconCode = icon.codePoint,
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? Color(selectedColorValue)
                                      .withValues(alpha: 0.2)
                                  : Colors.transparent,
                              border: Border.all(
                                color: isSelected
                                    ? Color(selectedColorValue)
                                    : Colors.grey.shade400,
                                width: isSelected ? 2 : 1,
                              ),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(
                              icon,
                              color: isSelected
                                  ? Color(selectedColorValue)
                                  : null,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      '테마 컬러 선택',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: _availableColors.map((color) {
                        final colorVal = color.toARGB32();
                        final isSelected = colorVal == selectedColorValue;
                        return GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setDialogState(() => selectedColorValue = colorVal);
                          },
                          child: CircleAvatar(
                            radius: 16,
                            backgroundColor: color,
                            child: isSelected
                                ? const Icon(
                                    Icons.check,
                                    color: Colors.white,
                                    size: 18,
                                  )
                                : null,
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('취소'),
                ),
                FilledButton(
                  onPressed: () {
                    final name = nameController.text.trim();
                    if (name.isEmpty) return;

                    HapticFeedback.mediumImpact();
                    if (existing == null) {
                      final newSituation = Situation(
                        id: DateTime.now()
                            .microsecondsSinceEpoch
                            .toString(),
                        name: name,
                        tag: name,
                        items: [],
                        iconCodePoint: selectedIconCode,
                        colorValue: selectedColorValue,
                      );
                      widget.situations.add(newSituation);
                      _updateSelectedSituationId(newSituation.id);
                    } else {
                      final oldName = existing.name;
                      existing.name = name;
                      existing.tag = name;
                      existing.iconCodePoint = selectedIconCode;
                      existing.colorValue = selectedColorValue;

                      if (oldName != name &&
                          widget.onSchedulesChanged != null) {
                        for (final sc in widget.schedules) {
                          if (sc.situationName == oldName) {
                            sc.situationName = name;
                            sc.markUpdated();
                          }
                        }
                        widget.onSchedulesChanged!(widget.schedules);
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

  void _showItemDialog(Situation situation, {ChecklistItem? existing}) {
    HapticFeedback.selectionClick();
    final controller = TextEditingController(text: existing?.name ?? '');

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? '체크리스트 항목 추가' : '항목 이름 수정'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: '항목 이름',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (_) {
            final text = controller.text.trim();
            if (text.isEmpty) return;
            HapticFeedback.lightImpact();
            if (existing == null) {
              situation.items.add(
                ChecklistItem(
                  id: DateTime.now().microsecondsSinceEpoch.toString(),
                  name: text,
                ),
              );
            } else {
              existing.name = text;
            }
            _notifyParent();
            Navigator.pop(ctx);
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () {
              final text = controller.text.trim();
              if (text.isEmpty) return;
              HapticFeedback.lightImpact();
              if (existing == null) {
                situation.items.add(
                  ChecklistItem(
                    id: DateTime.now().microsecondsSinceEpoch.toString(),
                    name: text,
                  ),
                );
              } else {
                existing.name = text;
              }
              _notifyParent();
              Navigator.pop(ctx);
            },
            child: const Text('저장'),
          ),
        ],
      ),
    );
  }

  Widget _buildSituationChipContent(
    Situation situation, {
    required bool isSelected,
    required bool isMultiSelected,
    bool isFeedback = false,
  }) {
    final isComplete = situation.isAllChecked;
    final baseColor = isComplete ? Colors.green : situation.color;
    final effectiveColor =
        (_isMultiSelectMode && isMultiSelected) ? Colors.redAccent : baseColor;
    final isFilled =
        _isMultiSelectMode ? isMultiSelected : isSelected;

    final palette = context.bygoPalette;
    final bgColor = isFilled ? palette.inkPrimary : palette.subtleSurface;
    final fgColor = isFilled ? palette.canvas : palette.inkSecondary;
    final dotColor = isComplete ? palette.todoAccent : situation.color;

    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(999),
      elevation: isFeedback ? 4 : 0,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 160),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 13,
            vertical: 8,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_isMultiSelectMode) ...[
                Icon(
                  isMultiSelected
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                  size: 16,
                  color: isFilled ? palette.canvas : effectiveColor,
                ),
                const SizedBox(width: 6),
              ] else ...[
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 7),
              ],
              Flexible(
                child: Text(
                  situation.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: isFilled ? FontWeight.w700 : FontWeight.w500,
                    color: fgColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSituationButtons({
    required List<Situation> visibleSituations,
    required bool isSearching,
    String? effectiveSelectedId,
  }) {
    final allSelected =
        widget.situations.isNotEmpty &&
        _multiSelectedIds.length == widget.situations.length;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  isSearching
                      ? '검색 결과 (${visibleSituations.length})'
                      : _isMultiSelectMode
                          ? '${_multiSelectedIds.length}개 선택됨 · 드래그하여 순서 변경'
                          : '외출 상황 선택 (꾹 눌러 순서 변경·다중 삭제)',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: _isMultiSelectMode && !isSearching
                        ? Theme.of(context).colorScheme.primary
                        : Colors.grey,
                  ),
                ),
              ),
              if (_isMultiSelectMode && !isSearching) ...[
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      if (allSelected) {
                        _multiSelectedIds.clear();
                      } else {
                        _multiSelectedIds.addAll(
                          widget.situations.map((s) => s.id),
                        );
                      }
                    });
                  },
                  child: Text(allSelected ? '전체 해제' : '전체 선택'),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: _exitMultiSelectMode,
                  child: const Text('완료'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: visibleSituations.map((situation) {
              final isSelected = situation.id == effectiveSelectedId;
              final isMultiSelected = _multiSelectedIds.contains(situation.id);

              if (isSearching) {
                return GestureDetector(
                  key: ValueKey('search_${situation.id}'),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    _updateSelectedSituationId(situation.id);
                  },
                  child: _buildSituationChipContent(
                    situation,
                    isSelected: isSelected,
                    isMultiSelected: false,
                  ),
                );
              }

              return DragTarget<String>(
                key: ValueKey(situation.id),
                onWillAcceptWithDetails: (details) {
                  final draggedId = details.data;
                  if (draggedId == situation.id) return false;

                  final oldIndex = widget.situations
                      .indexWhere((s) => s.id == draggedId);
                  final newIndex = widget.situations
                      .indexWhere((s) => s.id == situation.id);

                  if (oldIndex != -1 &&
                      newIndex != -1 &&
                      oldIndex != newIndex) {
                    HapticFeedback.selectionClick();
                    setState(() {
                      final moved = widget.situations.removeAt(oldIndex);
                      widget.situations.insert(newIndex, moved);
                    });
                  }
                  return true;
                },
                onAcceptWithDetails: (_) {
                  widget.onSituationsChanged(widget.situations);
                },
                builder: (context, candidateData, rejectedData) {
                  return LongPressDraggable<String>(
                    data: situation.id,
                    delay: const Duration(milliseconds: 350),
                    onDragStarted: () {
                      HapticFeedback.mediumImpact();
                      setState(() {
                        if (!_isMultiSelectMode) {
                          _isMultiSelectMode = true;
                          _multiSelectedIds.add(situation.id);
                        }
                      });
                    },
                    onDragEnd: (_) {
                      widget.onSituationsChanged(widget.situations);
                    },
                    feedback: Transform.scale(
                      scale: 1.06,
                      child: _buildSituationChipContent(
                        situation,
                        isSelected: isSelected,
                        isMultiSelected: isMultiSelected,
                        isFeedback: true,
                      ),
                    ),
                    childWhenDragging: Opacity(
                      opacity: 0.3,
                      child: _buildSituationChipContent(
                        situation,
                        isSelected: isSelected,
                        isMultiSelected: isMultiSelected,
                      ),
                    ),
                    child: GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          if (_isMultiSelectMode) {
                            if (_multiSelectedIds.contains(situation.id)) {
                              _multiSelectedIds.remove(situation.id);
                              if (_multiSelectedIds.isEmpty) {
                                _isMultiSelectMode = false;
                              }
                            } else {
                              _multiSelectedIds.add(situation.id);
                            }
                          } else {
                            if (_effectiveSelectedId == situation.id) {
                              _updateSelectedSituationId(null);
                            } else {
                              _updateSelectedSituationId(situation.id);
                            }
                          }
                        });
                      },
                      child: _buildSituationChipContent(
                        situation,
                        isSelected: isSelected,
                        isMultiSelected: isMultiSelected,
                      ),
                    ),
                  );
                },
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildChecklistItemRow({
    required Situation situation,
    required ChecklistItem item,
    required int index,
    required bool showDivider,
    required bool showDragHandle,
    required Color activeColor,
    required BygoPalette palette,
  }) {
    return Column(
      key: ValueKey('${situation.id}_${item.id}'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Dismissible(
          key: ValueKey('dismiss_${situation.id}_${item.id}'),
          direction: DismissDirection.horizontal,
          background: Container(
            margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              color: palette.todoAccent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(
                  item.isChecked ? Icons.remove_done : Icons.check_circle,
                  color: Colors.white,
                ),
                const SizedBox(width: 8),
                Text(
                  item.isChecked ? '체크 해제' : '챙김 완료!',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          secondaryBackground: Container(
            margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.centerRight,
            decoration: BoxDecoration(
              color: Colors.redAccent.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  '삭제',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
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
          confirmDismiss: (direction) async {
            if (direction == DismissDirection.startToEnd) {
              _toggleSingleItem(situation, item);
              return false;
            }
            return true;
          },
          onDismissed: (_) {
            final realIndex =
                situation.items.indexWhere((e) => e.id == item.id);
            if (realIndex != -1) {
              _deleteChecklistItem(situation, realIndex);
            }
          },
          child: ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            leading: Checkbox(
              shape: const CircleBorder(),
              value: item.isChecked,
              activeColor: activeColor,
              side: BorderSide(color: palette.inkMuted, width: 1.6),
              onChanged: (_) => _toggleSingleItem(situation, item),
            ),
            title: Text(
              item.name,
              style: TextStyle(
                fontSize: 14,
                fontWeight: item.isChecked ? FontWeight.w400 : FontWeight.w500,
                decoration: item.isChecked ? TextDecoration.lineThrough : null,
                color: item.isChecked ? palette.inkMuted : palette.inkPrimary,
              ),
            ),
            onTap: () => _toggleSingleItem(situation, item),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: Icon(
                    Icons.edit_outlined,
                    size: 17,
                    color: palette.inkMuted,
                  ),
                  tooltip: '항목 수정',
                  onPressed: () => _showItemDialog(
                    situation,
                    existing: item,
                  ),
                ),
                if (showDragHandle)
                  ReorderableDragStartListener(
                    index: index,
                    child: Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: Icon(
                        Icons.drag_handle,
                        color: palette.inkMuted.withValues(alpha: 0.6),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (showDivider)
          Divider(
            height: 1,
            indent: 16,
            endIndent: 16,
            color: palette.subtleHairline,
          ),
      ],
    );
  }

  Widget _buildSelectedSituationChecklist(
    Situation situation, {
    String searchQuery = '',
  }) {
    final palette = context.bygoPalette;
    final total = situation.items.length;
    final checked = situation.checkedCount;
    final progress = situation.progress;
    final isComplete = situation.isAllChecked;
    final activeColor = isComplete ? palette.todoAccent : situation.color;
    final isSearching = searchQuery.isNotEmpty;
    final matchesSitName = situation.name.toLowerCase().contains(searchQuery);
    final visibleItems = (!isSearching || matchesSitName)
        ? situation.items
        : situation.items
            .where((item) => item.name.toLowerCase().contains(searchQuery))
            .toList();

    return Expanded(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 88),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // --- 상단 진행률 요약 카드 ---
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: palette.cardSurface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: palette.hairline, width: 1),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: activeColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          situation.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w700,
                            color: palette.inkPrimary,
                          ),
                        ),
                      ),
                      if (total > 0)
                        RichText(
                          text: TextSpan(
                            children: [
                              TextSpan(
                                text: '$checked',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: activeColor,
                                ),
                              ),
                              TextSpan(
                                text: ' / $total 완료',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: palette.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      PopupMenuButton<String>(
                        icon: Icon(
                          Icons.more_horiz,
                          color: palette.inkMuted,
                        ),
                        onSelected: (value) {
                          if (value == 'edit') {
                            _showSituationDialog(existing: situation);
                          } else if (value == 'delete') {
                            HapticFeedback.mediumImpact();
                            widget.situations.remove(situation);
                            _updateSelectedSituationId(null);
                            _notifyParent();
                          }
                        },
                        itemBuilder: (ctx) => const [
                          PopupMenuItem(
                            value: 'edit',
                            child: Text('상황 수정'),
                          ),
                          PopupMenuItem(
                            value: 'delete',
                            child: Text('상황 삭제'),
                          ),
                        ],
                      ),
                    ],
                  ),
                  if (total > 0) ...[
                    const SizedBox(height: 10),
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0, end: progress),
                      duration: const Duration(milliseconds: 250),
                      builder: (context, value, _) {
                        return ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: value,
                            minHeight: 6,
                            backgroundColor: palette.hairline,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(activeColor),
                          ),
                        );
                      },
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          total == 0
                              ? '체크리스트 항목을 추가해 주세요'
                              : isComplete
                                  ? '준비 완료! 모든 항목을 체크했습니다 🎉'
                                  : '${(progress * 100).round()}% 진행 중',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: isComplete
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: isComplete
                                ? palette.todoAccent
                                : palette.inkMuted,
                          ),
                        ),
                      ),
                      if (total > 0)
                        TextButton(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          onPressed: () => _toggleAllItems(situation),
                          child: Text(
                            isComplete ? '초기화' : '전체 체크',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: isComplete
                                  ? palette.inkMuted
                                  : activeColor,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (visibleItems.isNotEmpty)
              Container(
                key: ValueKey('situation_checklist_card_${situation.id}'),
                decoration: BoxDecoration(
                  color: palette.cardSurface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: palette.hairline, width: 1),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(13),
                  child: Material(
                    type: MaterialType.transparency,
                    child: isSearching
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (int i = 0; i < visibleItems.length; i++)
                                _buildChecklistItemRow(
                                  situation: situation,
                                  item: visibleItems[i],
                                  index: i,
                                  showDivider: i < visibleItems.length - 1,
                                  showDragHandle: false,
                                  activeColor: activeColor,
                                  palette: palette,
                                ),
                            ],
                          )
                        : ReorderableListView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            buildDefaultDragHandles: false,
                            itemCount: visibleItems.length,
                            onReorderStart: (_) =>
                                HapticFeedback.selectionClick(),
                            onReorderItem: (oldIndex, newIndex) {
                              HapticFeedback.mediumImpact();
                              if (newIndex > oldIndex) newIndex -= 1;
                              final moved = situation.items.removeAt(oldIndex);
                              situation.items.insert(newIndex, moved);
                              _notifyParent();
                            },
                            itemBuilder: (context, iIndex) {
                              final item = visibleItems[iIndex];
                              return _buildChecklistItemRow(
                                situation: situation,
                                item: item,
                                index: iIndex,
                                showDivider: iIndex < visibleItems.length - 1,
                                showDragHandle: true,
                                activeColor: activeColor,
                                palette: palette,
                              );
                            },
                          ),
                  ),
                ),
              ),
            const SizedBox(height: 10),
            Material(
              color: palette.cardSurface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: palette.hairline, width: 1),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _showItemDialog(situation),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.add, size: 18, color: activeColor),
                      const SizedBox(width: 8),
                      Text(
                        '체크리스트 항목 추가',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: activeColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final palette = context.bygoPalette;
    final query = widget.searchQuery.trim().toLowerCase();
    final isSearching = query.isNotEmpty;
    final matchedSituations = isSearching
        ? widget.situations
            .where(
              (s) =>
                  s.name.toLowerCase().contains(query) ||
                  s.items.any((item) => item.name.toLowerCase().contains(query)),
            )
            .toList()
        : widget.situations;

    Situation? selectedSituation = _selectedSituation;
    if (isSearching) {
      if (selectedSituation == null ||
          !matchedSituations.any((s) => s.id == selectedSituation!.id)) {
        selectedSituation =
            matchedSituations.isNotEmpty ? matchedSituations.first : null;
      }
    }

    return Scaffold(
      body: Column(
        children: [
          if (widget.showTips && !isSearching)
            BygoTipBanner(
              icon: Icons.touch_app_outlined,
              text: '팁: 상황 버튼을 꾹 누르면 순서 변경 및 다중 삭제가 가능하며, 항목을 좌우로 밀어 체크·삭제할 수 있습니다.',
              margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              closeButtonKey: const ValueKey('situation_tip_close_button'),
              onDismiss: widget.onDismissTips,
            ),
          if (widget.situations.isEmpty)
            Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.backpack_outlined,
                      size: 64,
                      color: Colors.grey,
                    ),
                    const SizedBox(height: 12),
                    const Text('등록된 외출 상황이 없습니다.'),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () => _showSituationDialog(),
                      icon: const Icon(Icons.add),
                      label: const Text('첫 외출 상황 만들기'),
                    ),
                  ],
                ),
              ),
            )
          else if (isSearching && matchedSituations.isEmpty)
            Expanded(
              child: Center(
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
              ),
            )
          else ...[
            _buildSituationButtons(
              visibleSituations: matchedSituations,
              isSearching: isSearching,
              effectiveSelectedId: selectedSituation?.id,
            ),
            Divider(height: 1, color: palette.hairline),
            if (selectedSituation == null)
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.touch_app_outlined,
                        size: 48,
                        color: Colors.grey.shade400,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '위에서 외출 상황 버튼을 선택하면\n체크리스트가 표시됩니다.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.grey.shade600,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              _buildSelectedSituationChecklist(
                selectedSituation,
                searchQuery: query,
              ),
          ],
        ],
      ),
      floatingActionButton: _isMultiSelectMode && !isSearching
          ? FloatingActionButton.extended(
              heroTag: 'situation_delete_fab',
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
              onPressed: _deleteSelectedSituations,
              icon: const Icon(Icons.delete_outline),
              label: Text(
                _multiSelectedIds.isEmpty
                    ? '선택 취소'
                    : '${_multiSelectedIds.length}개 상황 삭제',
              ),
            )
          : FloatingActionButton(
              heroTag: 'situation_fab',
              tooltip: '새 상황 추가',
              shape: const CircleBorder(),
              onPressed: () => _showSituationDialog(),
              child: const Icon(Icons.add, size: 26),
            ),
    );
  }
}