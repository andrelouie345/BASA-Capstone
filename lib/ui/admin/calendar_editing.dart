// lib/ui/admin/calendar_editing.dart
// The Round calendar's admin part: set a round's dates, skip it at a school,
// or clear the window using the Electric Calm modal date range dialog.
// A superadmin (no school) sets the region defaults. Admin build only.
import 'package:flutter/material.dart';

import '../../core/models/assessment_calendar.dart';
import '../../core/models/calendar_types.dart' show roundLabel;
import '../common/screen_kit.dart';
import '../common/signed_in_user.dart';
import '../dashboard/calendar_screen.dart';

class AdminCalendarEditor extends CalendarEditor {
  const AdminCalendarEditor();

  @override
  bool canEdit(BuildContext context) {
    final me = vmsOf(context).auth.currentUser;
    return me != null && isAdminOrCoordinator(me);
  }

  @override
  Future<bool> change(
    BuildContext context, {
    required int? schoolId,
    required String year,
    required CalendarInstrument instrument,
    required String round,
    required CalendarWindow? current,
  }) async {
    final calendar = vmsOf(context).calendar;
    final now = DateTime.now();
    final rLabel = current?.roundLabel ?? roundLabel(round);
    final initialRange = current?.opensOn == null || current?.closesOn == null
        ? null
        : DateTimeRange(
            start: DateTime.parse(current!.opensOn!),
            end: DateTime.parse(current.closesOn!),
          );

    final result = await showBasaDateRangeDialog(
      context,
      title: 'Edit Schedule · ${instrument.label} $rLabel',
      subtitle: schoolId == null
          ? 'Region-wide default window · School year $year'
          : 'School schedule override · School year $year',
      initialDateRange: initialRange,
      firstDate: DateTime(now.year - 2, 1, 1),
      lastDate: DateTime(now.year + 2, 12, 31),
      extraActions: [
        if (schoolId != null)
          const BasaDateDialogAction(
            key: 'skip',
            label: 'Skip round at school',
            icon: Icons.event_busy_outlined,
          ),
        if (current != null)
          BasaDateDialogAction(
            key: 'clear',
            label: schoolId == null ? 'Remove region window' : 'Use region default',
            icon: Icons.restore_rounded,
            destructive: schoolId == null,
          ),
      ],
    );
    if (result == null || !context.mounted) return false;

    Object? done;
    if (result.action == 'save' && result.range != null) {
      done = await runAction(
        context,
        () => calendar.setWindow(
          schoolId,
          year,
          instrument,
          round,
          result.range!.start,
          result.range!.end,
        ),
        done: 'Window saved.',
        where: 'CalendarScreen',
      );
    } else if (result.action == 'skip') {
      done = await runAction(
        context,
        () => calendar.skipRound(schoolId!, year, instrument, round),
        done: 'Round skipped.',
        where: 'CalendarScreen',
      );
    } else if (result.action == 'clear') {
      done = await runAction(
        context,
        () => calendar.clearWindow(schoolId, year, instrument, round),
        done: 'Window cleared.',
        where: 'CalendarScreen',
      );
    }
    if (calendar.lastMirrorWarning != null && context.mounted) {
      showNote(context, calendar.lastMirrorWarning!);
    }
    return done != null;
  }
}
