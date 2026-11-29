// test/ui/calendar_screen_test.dart
// Verifies CalendarScreen (#51) and showBasaDateRangeDialog at desktop
// (1280x900) and phone (400x860) sizes in light and dark modes for both
// coordinator/admin (with AdminCalendarEditor) and tutor (read-only) roles.
import 'dart:io';

import 'package:basa_capstone/core/wiring/app_context.dart';
import 'package:basa_capstone/core/wiring/wire_admin.dart';
import 'package:basa_capstone/core/wiring/wire_shared.dart';
import 'package:basa_capstone/core/wiring/wire_tutor.dart';
import 'package:basa_capstone/ui/admin/admin_scope.dart';
import 'package:basa_capstone/ui/admin/calendar_editing.dart';
import 'package:basa_capstone/ui/basa_scope.dart';
import 'package:basa_capstone/ui/common/pickers.dart';
import 'package:basa_capstone/ui/dashboard/calendar_screen.dart';
import 'package:basa_capstone/ui/theme/basa_theme.dart';
import 'package:basa_capstone/viewmodels/admin_viewmodels.dart';
import 'package:basa_capstone/viewmodels/app_viewmodels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers/offline_owner.dart';

const _year = '2026-2027';

late AppContext _ctx;
late AppViewModels _vms;
late AdminViewModels _admin;

Future<void> _settle(WidgetTester tester) async {
  var idleStreak = 0;
  for (var i = 0; i < 120; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await tester.pump(const Duration(milliseconds: 40));
    final loading = find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
    final hasTimeline = find.textContaining('ACADEMIC YEAR TIMELINE').evaluate().isNotEmpty;
    if (!loading && hasTimeline) {
      idleStreak++;
      if (idleStreak >= 3) break;
    } else {
      idleStreak = 0;
    }
  }
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _show(
  WidgetTester tester, {
  required Size size,
  Brightness brightness = Brightness.light,
  bool withAdmin = true,
}) async {
  await tester.binding.setSurfaceSize(size);
  Widget app = BasaScope(
    vms: _vms,
    child: MaterialApp(
      theme: basaThemeData(Brightness.light),
      darkTheme: basaThemeData(Brightness.dark),
      themeMode: brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
      home: CalendarScreen(editor: withAdmin ? const AdminCalendarEditor() : null),
    ),
  );
  if (withAdmin) app = AdminScope(vms: _admin, child: app);
  await tester.pumpWidget(app);
  await _settle(tester);
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  var seeded = false;
  Future<void> seed(WidgetTester tester) => tester.runAsync(() async {
    if (seeded) return;
    seeded = true;
    _ctx = await AppContext.open(dataDir: Directory.systemTemp.createTempSync('basa_cal_ui_').path);
    final shared = wireShared(_ctx);
    final tutor = wireTutor(_ctx, shared);
    _admin = adminViewModels(await wireAdmin(_ctx, shared, tutor));
    _vms = appViewModels(_ctx, shared, tutor);
    final db = _ctx.localDb;

    await db.insert('schools', {
      'id': 1,
      'school_id': 'NCES01',
      'school_name': 'Night City Elementary School',
      'region_id': 13,
      'division': 'Night City Division',
    });

    await db.insert('sections', {
      'id': 1,
      'school_id': 1,
      'school_year': _year,
      'grade_level': '1',
      'section_name': 'Sampaguita',
    });

    // Region windows for BOSY (closed), MOSY / MOSY #1 (open), EOSY (upcoming),
    // and school skipped overrides for MOSY #2 and MOSY #3.
    await db.insert('assessment_calendar', {
      'id': 1,
      'school_id': null,
      'school_year': _year,
      'instrument': 'crla',
      'round': 'bosy',
      'opens_on': '2026-07-06',
      'closes_on': '2026-08-14',
      'skipped': 0,
    });
    await db.insert('assessment_calendar', {
      'id': 2,
      'school_id': null,
      'school_year': _year,
      'instrument': 'phil_iri',
      'round': 'bosy',
      'opens_on': '2026-07-06',
      'closes_on': '2026-08-14',
      'skipped': 0,
    });
    await db.insert('assessment_calendar', {
      'id': 3,
      'school_id': 1,
      'school_year': _year,
      'instrument': 'crla',
      'round': 'mosy',
      'opens_on': '2026-11-02',
      'closes_on': '2099-12-11',
      'skipped': 0,
    });
    await db.insert('assessment_calendar', {
      'id': 4,
      'school_id': null,
      'school_year': _year,
      'instrument': 'phil_iri',
      'round': 'mosy1',
      'opens_on': '2026-11-02',
      'closes_on': '2099-12-11',
      'skipped': 0,
    });
    await db.insert('assessment_calendar', {
      'id': 5,
      'school_id': 1,
      'school_year': _year,
      'instrument': 'phil_iri',
      'round': 'mosy2',
      'opens_on': null,
      'closes_on': null,
      'skipped': 1,
    });
    await db.insert('assessment_calendar', {
      'id': 6,
      'school_id': 1,
      'school_year': _year,
      'instrument': 'phil_iri',
      'round': 'mosy3',
      'opens_on': null,
      'closes_on': null,
      'skipped': 1,
    });
    await db.insert('assessment_calendar', {
      'id': 7,
      'school_id': null,
      'school_year': _year,
      'instrument': 'crla',
      'round': 'eosy',
      'opens_on': '2099-02-15',
      'closes_on': '2099-03-26',
      'skipped': 0,
    });
    await db.insert('assessment_calendar', {
      'id': 8,
      'school_id': null,
      'school_year': _year,
      'instrument': 'phil_iri',
      'round': 'eosy',
      'opens_on': '2099-02-15',
      'closes_on': '2099-03-26',
      'skipped': 0,
    });
  });

  testWidgets('coordinator calendar: compact year picker, clickable KPIs, timeline, period grouping, filters and date dialog', (
    tester,
  ) async {
    await seed(tester);
    await tester.runAsync(() async {
      await seedOfflineOwner(
        _ctx.localDb,
        userId: '00000000-0000-0000-0000-00000000ca01',
        email: 'coord.cal@test',
        role: 'coordinator',
        schoolId: 1,
      );
      expect(await _ctx.authVm.signInOffline(email: 'coord.cal@test', password: 'test-pw'), isNull);
    });

    await _show(tester, size: const Size(1280, 900), brightness: Brightness.light);
    expect(tester.takeException(), isNull);

    // Compact school-year picker on desktop (<= 220px).
    final pickerSize = tester.getSize(find.byType(SchoolYearPicker));
    expect(pickerSize.width, lessThanOrEqualTo(220));

    // Hierarchy, 4 KPI cards, timeline, and accordion period focus (MOSY has OPEN rounds, so MOSY is auto-expanded while BOSY/EOSY start collapsed).
    expect(find.text('REGION X › NIGHT CITY DIVISION'), findsOneWidget);
    expect(find.text('Night City Elementary School'), findsOneWidget);
    expect(find.text('OPEN NOW'), findsOneWidget);
    expect(find.text('UPCOMING'), findsWidgets);
    expect(find.text('CLOSED'), findsWidgets);
    expect(find.text('SKIPPED / UNSET'), findsOneWidget);
    expect(find.textContaining('ACADEMIC YEAR TIMELINE'), findsOneWidget);
    expect(find.text('2 OPEN'), findsOneWidget);
    expect(find.text('2 UPCOMING'), findsOneWidget);
    expect(find.text('2 CLOSED'), findsOneWidget);
    expect(find.text('2 scheduled · 2 skipped'), findsOneWidget);
    expect(find.text('2 scheduled'), findsNWidgets(2));
    expect(find.text('School dates'), findsOneWidget);
    expect(find.text('Region dates'), findsWidgets);
    expect(find.text('SKIPPED'), findsNWidgets(2));
    expect(find.text('No schedule set'), findsNWidgets(2));
    expect(find.text('Edit dates'), findsNWidgets(2));
    expect(find.text('Set dates'), findsNWidgets(2));
    // BOSY dates are collapsed initially in single-period focus mode.
    expect(find.text('Jul 6 – Aug 14, 2026'), findsNothing);

    // Click BOSY accordion header to switch focus from MOSY to BOSY.
    await tester.ensureVisible(find.byKey(const ValueKey<String>('period-header-bosy')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('period-header-bosy')));
    await tester.pump();
    expect(find.text('Jul 6 – Aug 14, 2026'), findsNWidgets(2));
    expect(find.text('MOSY #2'), findsNothing);

    // Click MOSY accordion header to focus MOSY again, then toggle "Hide skipped".
    await tester.ensureVisible(find.byKey(const ValueKey<String>('period-header-mosy')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('period-header-mosy')));
    await tester.pump();
    expect(find.text('MOSY #2'), findsOneWidget);
    await tester.ensureVisible(find.text('Hide skipped'));
    await tester.pump();
    await tester.tap(find.text('Hide skipped'));
    await tester.pump();
    expect(find.text('MOSY #2'), findsNothing);
    expect(find.text('MOSY #3'), findsNothing);

    // Un-toggle "Hide skipped" and open the Electric Calm Date Range Dialog.
    await tester.tap(find.text('Hide skipped'));
    await tester.pump();
    await tester.ensureVisible(find.text('Edit dates').first);
    await tester.pump();
    await tester.tap(find.text('Edit dates').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Edit Schedule ·'), findsOneWidget);
    expect(find.text('OPENS ON'), findsOneWidget);
    expect(find.text('CLOSES ON'), findsOneWidget);
    expect(find.text('+4 weeks'), findsOneWidget);
    expect(find.text('Skip round at school'), findsOneWidget);
    expect(find.text('Save dates'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    // Phone + dark mode: no overflow or exceptions.
    await _show(tester, size: const Size(400, 860), brightness: Brightness.dark);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('tutor calendar: read-only view with no Edit dates buttons', (tester) async {
    await seed(tester);
    await tester.runAsync(() async {
      await seedOfflineOwner(
        _ctx.localDb,
        userId: '00000000-0000-0000-0000-00000000ca02',
        email: 'tutor.cal@test',
        role: 'tutor',
        schoolId: 1,
      );
      expect(await _ctx.authVm.signInOffline(email: 'tutor.cal@test', password: 'test-pw'), isNull);
    });

    await _show(tester, size: const Size(1280, 900), withAdmin: false);
    expect(tester.takeException(), isNull);
    expect(find.text('Edit dates'), findsNothing);
    expect(find.text('Set dates'), findsNothing);
    expect(find.text('MOSY #1'), findsWidgets);

    // Phone + dark mode: no overflow or exceptions.
    await _show(tester, size: const Size(400, 860), brightness: Brightness.dark, withAdmin: false);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });
}
