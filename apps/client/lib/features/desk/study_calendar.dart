import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'study_controller.dart';

/// Recheck on resume because mobile and web platforms can suspend timers.
class StudyCalendar extends ConsumerStatefulWidget {
  const StudyCalendar({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<StudyCalendar> createState() => _StudyCalendarState();
}

class _StudyCalendarState extends ConsumerState<StudyCalendar> {
  late final AppLifecycleListener _lifecycle;
  Timer? _midnight;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _checkDate);
    _schedule();
  }

  void _schedule() {
    final now = ref.read(studyClockProvider)().toLocal();
    // A local day can be shorter or longer than 24 hours.
    final next = DateTime(now.year, now.month, now.day + 1);
    _midnight?.cancel();
    _midnight = Timer(next.difference(now), _checkDate);
  }

  void _checkDate() {
    ref.read(studyProvider.notifier).refreshToday();
    _schedule();
  }

  @override
  void dispose() {
    _midnight?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
