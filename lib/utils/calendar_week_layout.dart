import '../models/schedule_model.dart';
import '../models/todo_model.dart';

class WeekEventSegment {
  final Schedule? schedule;
  final TodoItem? todo;
  final DateTime? occurrenceStart;
  final int startCol;
  final int endCol;
  final bool continuesFromPrevWeek;
  final bool continuesToNextWeek;

  const WeekEventSegment({
    this.schedule,
    this.todo,
    this.occurrenceStart,
    required this.startCol,
    required this.endCol,
    required this.continuesFromPrevWeek,
    required this.continuesToNextWeek,
  }) : assert(schedule != null || todo != null);

  bool get isMultiDay => schedule != null && schedule!.isMultiDay;

  int get spanCols => endCol - startCol + 1;

  bool get isAllDay {
    if (schedule != null) return schedule!.isAllDay;
    return todo?.dueTime == null || todo!.dueTime!.trim().isEmpty;
  }

  int get sortTimeMinutes {
    if (isAllDay) return -1;
    final raw = schedule != null ? schedule!.time : todo!.dueTime!;
    final parts = raw.trim().split(':');
    final hour = parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 23) : 23;
    final minute = parts.length > 1 ? (int.tryParse(parts[1]) ?? 59) : 59;
    return hour * 60 + minute;
  }

  String get title => schedule != null ? schedule!.title : todo!.title;

  String get id => schedule != null ? schedule!.id : todo!.id;

  bool coversCol(int col) => col >= startCol && col <= endCol;
}

class PlacedWeekSegment {
  final WeekEventSegment segment;
  final int lane;

  const PlacedWeekSegment({
    required this.segment,
    required this.lane,
  });
}

class CalendarWeekLayout {
  final DateTime weekStart;
  final List<DateTime> weekDays;
  final List<PlacedWeekSegment> placed;
  final bool hasMultiDaySpan;

  CalendarWeekLayout._({
    required this.weekStart,
    required this.weekDays,
    required this.placed,
    required this.hasMultiDaySpan,
  });

  static CalendarWeekLayout compute({
    required DateTime weekStart,
    required List<Schedule> schedules,
    required List<TodoItem> todos,
  }) {
    final normWeekStart =
        DateTime(weekStart.year, weekStart.month, weekStart.day);
    final weekDays = List<DateTime>.generate(
      7,
      (i) => Schedule.addCalendarDays(normWeekStart, i),
    );
    final weekEnd = weekDays[6];

    final segments = <WeekEventSegment>[];

    for (final sc in schedules) {
      if (sc.isDeleted) continue;
      final occStarts = sc.occurrenceStartsIntersecting(normWeekStart, weekEnd);
      for (final occStart in occStarts) {
        final occEnd = Schedule.addCalendarDays(occStart, sc.durationDays);
        final continuesFromPrev = occStart.isBefore(normWeekStart);
        final continuesToNext = occEnd.isAfter(weekEnd);
        final startCol = continuesFromPrev
            ? 0
            : Schedule.calendarDayDiff(normWeekStart, occStart);
        final endCol = continuesToNext
            ? 6
            : Schedule.calendarDayDiff(normWeekStart, occEnd);
        if (startCol > 6 || endCol < 0 || startCol > endCol) continue;

        segments.add(
          WeekEventSegment(
            schedule: sc,
            occurrenceStart: occStart,
            startCol: startCol,
            endCol: endCol,
            continuesFromPrevWeek: continuesFromPrev,
            continuesToNextWeek: continuesToNext,
          ),
        );
      }
    }

    for (final todo in todos) {
      if (todo.isDeleted || todo.dueDate == null) continue;
      final due = DateTime(
        todo.dueDate!.year,
        todo.dueDate!.month,
        todo.dueDate!.day,
      );
      if (due.isBefore(normWeekStart) || due.isAfter(weekEnd)) continue;
      final col = Schedule.calendarDayDiff(normWeekStart, due);
      segments.add(
        WeekEventSegment(
          todo: todo,
          startCol: col,
          endCol: col,
          continuesFromPrevWeek: false,
          continuesToNextWeek: false,
        ),
      );
    }

    segments.sort((a, b) {
      final startCmp = a.startCol.compareTo(b.startCol);
      if (startCmp != 0) return startCmp;

      final spanCmp = b.spanCols.compareTo(a.spanCols);
      if (spanCmp != 0) return spanCmp;

      if (a.isMultiDay != b.isMultiDay) {
        return a.isMultiDay ? -1 : 1;
      }

      if (a.isAllDay != b.isAllDay) {
        return a.isAllDay ? -1 : 1;
      }

      final timeCmp = a.sortTimeMinutes.compareTo(b.sortTimeMinutes);
      if (timeCmp != 0) return timeCmp;

      final aIsSchedule = a.schedule != null;
      final bIsSchedule = b.schedule != null;
      if (aIsSchedule != bIsSchedule) {
        return aIsSchedule ? -1 : 1;
      }

      final titleCmp = a.title.compareTo(b.title);
      if (titleCmp != 0) return titleCmp;
      return a.id.compareTo(b.id);
    });

    final laneOccupied = <List<bool>>[];
    final placed = <PlacedWeekSegment>[];
    bool hasMultiDaySpan = false;

    for (final seg in segments) {
      if (seg.isMultiDay) {
        hasMultiDaySpan = true;
      }
      int assignedLane = -1;
      for (int lane = 0; lane < laneOccupied.length; lane++) {
        bool free = true;
        for (int col = seg.startCol; col <= seg.endCol; col++) {
          if (laneOccupied[lane][col]) {
            free = false;
            break;
          }
        }
        if (free) {
          assignedLane = lane;
          break;
        }
      }
      if (assignedLane == -1) {
        assignedLane = laneOccupied.length;
        laneOccupied.add(List<bool>.filled(7, false));
      }
      for (int col = seg.startCol; col <= seg.endCol; col++) {
        laneOccupied[assignedLane][col] = true;
      }
      placed.add(PlacedWeekSegment(segment: seg, lane: assignedLane));
    }

    return CalendarWeekLayout._(
      weekStart: normWeekStart,
      weekDays: weekDays,
      placed: placed,
      hasMultiDaySpan: hasMultiDaySpan,
    );
  }

  Map<int, PlacedWeekSegment> slotsAt(int col) {
    final map = <int, PlacedWeekSegment>{};
    for (final p in placed) {
      if (p.segment.coversCol(col)) {
        map[p.lane] = p;
      }
    }
    return map;
  }

  List<PlacedWeekSegment> multiDayEndingAt(int col) {
    return placed
        .where((p) => p.segment.isMultiDay && p.segment.endCol == col)
        .toList();
  }

  List<PlacedWeekSegment> allCovering(int col) {
    final list = placed.where((p) => p.segment.coversCol(col)).toList()
      ..sort((a, b) => a.lane.compareTo(b.lane));
    return list;
  }

  int overflowCount(int col, int visibleLanes) {
    int count = 0;
    for (final p in placed) {
      if (p.segment.coversCol(col) && p.lane >= visibleLanes) {
        count++;
      }
    }
    return count;
  }
}
