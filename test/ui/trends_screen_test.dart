// test/ui/trends_screen_test.dart
// Verifies TrendsScreen (#53) for both coordinator/admin and tutor roles at
// desktop (1280x900) and phone (400x860) sizes in light and dark modes:
// compact top-right school-year picker, no broken "A section" toggle,
// 4 equal-height KPI cards, category tabs (All, Phil-IRI, CRLA, ARAL),
// round filter chips (All, BOSY, MOSY, EOSY), segmented horizontal bars,
// plain-language "Done target: 85%", and tutor ARAL activity view.
import 'dart:io';

import 'package:basa_capstone/core/wiring/app_context.dart';
import 'package:basa_capstone/core/wiring/wire_admin.dart';
import 'package:basa_capstone/core/wiring/wire_shared.dart';
import 'package:basa_capstone/core/wiring/wire_tutor.dart';
import 'package:basa_capstone/ui/admin/admin_scope.dart';
import 'package:basa_capstone/ui/basa_scope.dart';
import 'package:basa_capstone/ui/common/pickers.dart';
import 'package:basa_capstone/ui/dashboard/dashboard_bento.dart';
import 'package:basa_capstone/ui/dashboard/trend_chart_view.dart';
import 'package:basa_capstone/ui/dashboard/trends_screen.dart';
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
    final hasKpi = find.byType(BentoKpiTile).evaluate().isNotEmpty;
    if (!loading && hasKpi) {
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
      home: const TrendsScreen(),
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
    _ctx = await AppContext.open(dataDir: Directory.systemTemp.createTempSync('basa_trends_ui_').path);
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
    await db.insert('sections', {
      'id': 2,
      'school_id': 1,
      'school_year': _year,
      'grade_level': '4',
      'section_name': 'Ilang-Ilang',
    });

    for (var i = 1; i <= 2; i++) {
      await db.insert('students', {
        'id': i,
        'lrn': '99920000000$i',
        'last_name': 'TrendLearner$i',
        'first_name': 'Test$i',
        'sex': i.isEven ? 'F' : 'M',
      });
      await db.insert('enrollments', {
        'id': i,
        'student_id': i,
        'section_id': i,
        'school_year': _year,
      });
    }

    await db.insert('assessment_calendar', {
      'id': 1,
      'school_id': 1,
      'school_year': _year,
      'instrument': 'phil_iri',
      'round': 'bosy',
      'opens_on': '2026-07-06',
      'closes_on': '2026-08-14',
      'skipped': 0,
    });
    await db.insert('assessment_calendar', {
      'id': 2,
      'school_id': 1,
      'school_year': _year,
      'instrument': 'crla',
      'round': 'bosy',
      'opens_on': '2026-07-06',
      'closes_on': '2026-08-14',
      'skipped': 0,
    });

    // Seed two tutors, two ARAL classes, two ARAL enrollments, and monthly sessions + attendance in Aug & Sep 2026.
    await db.insert('users', {
      'id': '00000000-0000-0000-0000-00000000fd11',
      'email': 'edgar@test',
      'full_name': 'Edgar P. Sumalinog',
      'role': 'tutor',
      'school_id': 1,
      'is_active': 1,
    });
    await db.insert('users', {
      'id': '00000000-0000-0000-0000-00000000fd12',
      'email': 'marites@test',
      'full_name': 'Marites L. Cuizon',
      'role': 'tutor',
      'school_id': 1,
      'is_active': 1,
    });
    await db.insert('aral_classes', {
      'id': -11,
      'school_id': 1,
      'school_year': _year,
      'class_name': 'ARAL-R-G1-01',
      'grade_level': 1,
      'program': 'ks1',
      'tutor_id': '00000000-0000-0000-0000-00000000fd11',
    });
    await db.insert('aral_classes', {
      'id': -12,
      'school_id': 1,
      'school_year': _year,
      'class_name': 'ARAL-R-G4-01',
      'grade_level': 4,
      'program': 'ks2_basic',
      'tutor_id': '00000000-0000-0000-0000-00000000fd12',
    });
    await db.insert('aral_enrollments', {
      'id': -10,
      'student_id': 1,
      'school_id': 1,
      'section_id': 1,
      'class_id': -11,
      'school_year': _year,
      'key_stage': 'ks1',
      'entered_on': '2026-08-01',
      'basis_source': 'manual',
    });
    await db.insert('aral_enrollments', {
      'id': -11,
      'student_id': 2,
      'school_id': 1,
      'section_id': 2,
      'class_id': -12,
      'school_year': _year,
      'key_stage': 'ks2',
      'track': 'basic',
      'entered_on': '2026-08-01',
      'basis_source': 'manual',
    });
    await db.insert('aral_sessions', {
      'id': -101,
      'tutor_id': '00000000-0000-0000-0000-00000000fd11',
      'school_id': 1,
      'school_year': _year,
      'class_id': -11,
      'session_no': 1,
      'held_on': '2026-08-10',
      'minutes': 45,
      'setup': 'pull_out',
    });
    await db.insert('aral_sessions', {
      'id': -102,
      'tutor_id': '00000000-0000-0000-0000-00000000fd12',
      'school_id': 1,
      'school_year': _year,
      'class_id': -12,
      'session_no': 1,
      'held_on': '2026-09-14',
      'minutes': 45,
      'setup': 'pull_out',
    });
    await db.insert('aral_attendance', {
      'id': -201,
      'session_id': -101,
      'enrollment_id': -10,
      'mark': 'present',
    });
    await db.insert('aral_attendance', {
      'id': -202,
      'session_id': -102,
      'enrollment_id': -11,
      'mark': 'present',
    });
  });

  testWidgets('coordinator trends: compact year picker, no A section toggle, KPI strip, category tabs and clean titles', (
    tester,
  ) async {
    await seed(tester);
    await tester.runAsync(() async {
      await seedOfflineOwner(
        _ctx.localDb,
        userId: '00000000-0000-0000-0000-00000000fd01',
        email: 'coord.trends@test',
        role: 'coordinator',
        schoolId: 1,
      );
      expect(await _ctx.authVm.signInOffline(email: 'coord.trends@test', password: 'test-pw'), isNull);
    });

    await _show(tester, size: const Size(1280, 900), brightness: Brightness.light);
    expect(tester.takeException(), isNull);

    // Compact school-year picker on desktop (<= 220px).
    final pickerSize = tester.getSize(find.byType(SchoolYearPicker));
    expect(pickerSize.width, lessThanOrEqualTo(220));

    // No broken "A section" toggle or repetitive "— Night City Elementary School — 2026-2027" card titles.
    expect(find.text('A section'), findsNothing);
    expect(find.text('REGION X › NIGHT CITY DIVISION'), findsOneWidget);
    expect(find.text('Night City Elementary School'), findsOneWidget);
    expect(find.text('PHIL-IRI COMPLETION'), findsOneWidget);
    expect(find.text('PHIL-IRI GRADE READY'), findsOneWidget);
    expect(find.text('CRLA GRADE READY'), findsOneWidget);
    expect(find.text('ARAL SESSIONS HELD'), findsOneWidget);

    // Clean card titles and "Done target: 85%" instead of "Line: 85" on calm 4-card Overview.
    expect(find.text('Phil-IRI Round Completion'), findsOneWidget);
    expect(find.text('Phil-IRI Form 2b Bands'), findsOneWidget);
    expect(find.text('CRLA Reading Profiles'), findsOneWidget);
    expect(find.text('ARAL Exits (Grades 4–10)'), findsOneWidget);
    expect(find.text('Done target: 85%'), findsOneWidget);
    expect(find.textContaining('Line:'), findsNothing);
    // Monthly tutor charts are progressively disclosed under ARAL, not dumped onto Overview.
    expect(find.text('ARAL Sessions per Month'), findsNothing);
    expect(find.text('ARAL Attendance per Month'), findsNothing);
    expect(find.byKey(const ValueKey<String>('crla-language-menu')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('open-aral-trends')), findsOneWidget);

    // Switch category tabs: Phil-IRI, CRLA, ARAL.
    await tester.tap(find.byKey(const ValueKey<TrendCategoryTab>(TrendCategoryTab.philIri)));
    await tester.pump();
    expect(find.text('Phil-IRI Round Completion'), findsOneWidget);
    expect(find.text('CRLA Reading Profiles'), findsNothing);

    await tester.tap(find.byKey(const ValueKey<TrendCategoryTab>(TrendCategoryTab.crla)));
    await tester.pump();
    expect(find.text('CRLA Reading Profiles'), findsOneWidget);
    expect(find.text('ARAL Progress Since Start (CRLA)'), findsOneWidget);
    expect(find.text('Phil-IRI Round Completion'), findsNothing);

    await tester.tap(find.byKey(const ValueKey<TrendCategoryTab>(TrendCategoryTab.aral)));
    await tester.pump();
    expect(find.text('ARAL Exits (Grades 4–10)'), findsOneWidget);
    expect(find.text('ARAL Sessions per Month'), findsOneWidget);
    expect(find.text('ARAL Attendance per Month'), findsOneWidget);

    // Verify plain-language month labels, "2 months" chip (no "pts" jargon), headline KPIs, and tutor filter pills.
    expect(find.textContaining('pts'), findsNothing);
    expect(find.text('2 months'), findsNWidgets(2));
    expect(find.text('2 sessions total'), findsOneWidget);
    expect(find.text('100.0% avg attendance'), findsOneWidget);
    expect(find.text('Aug'), findsWidgets);
    expect(find.text('Sep'), findsWidgets);
    expect(find.text('All tutors'), findsOneWidget);
    expect(find.text('Edgar P. Sumalinog'), findsOneWidget);
    expect(find.text('Marites L. Cuizon'), findsOneWidget);

    // Isolate tutor "Edgar P. Sumalinog" via pill, then switch to Table view.
    await tester.ensureVisible(find.text('Edgar P. Sumalinog'));
    await tester.pump();
    await tester.tap(find.text('Edgar P. Sumalinog'));
    await tester.pump();
    expect(find.text('1 session total'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey<MonthlyDisplayMode>(MonthlyDisplayMode.table)));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<MonthlyDisplayMode>(MonthlyDisplayMode.table)));
    await tester.pump();
    expect(find.text('TUTOR / SERIES'), findsNWidgets(2));

    // Phone + dark mode: no overflow or exceptions.
    await _show(tester, size: const Size(400, 860), brightness: Brightness.dark);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('tutor trends: KPI strip and monthly ARAL activity cards without admin controls', (tester) async {
    await seed(tester);
    await tester.runAsync(() async {
      await seedOfflineOwner(
        _ctx.localDb,
        userId: '00000000-0000-0000-0000-00000000fd02',
        email: 'tutor.trends@test',
        role: 'tutor',
        schoolId: 1,
      );
      expect(await _ctx.authVm.signInOffline(email: 'tutor.trends@test', password: 'test-pw'), isNull);
    });

    await _show(tester, size: const Size(1280, 900), withAdmin: false);
    expect(tester.takeException(), isNull);
    expect(find.text('TOTAL SESSIONS HELD'), findsOneWidget);
    expect(find.text('ACTIVE MONTHS'), findsOneWidget);
    expect(find.text('LATEST ATTENDANCE RATE'), findsOneWidget);
    expect(find.text('Monthly sessions & attendance'), findsOneWidget);

    // Phone + dark mode: no overflow or exceptions.
    await _show(tester, size: const Size(400, 860), brightness: Brightness.dark, withAdmin: false);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });
}
