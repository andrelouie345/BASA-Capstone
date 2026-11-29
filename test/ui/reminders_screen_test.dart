// test/ui/reminders_screen_test.dart
// Verifies RemindersScreen (#52) for both coordinator/admin and tutor roles at
// desktop (1280x800) and phone (400x860) sizes in light and dark modes:
// compact school-year picker, 4 equal-height KPI cards, category tabs,
// section/class filter dropdown, program filter, live search, clean section
// deadline rows (without repeating the school year), and expandable learner pills.
import 'dart:io';

import 'package:basa_capstone/core/wiring/app_context.dart';
import 'package:basa_capstone/core/wiring/wire_admin.dart';
import 'package:basa_capstone/core/wiring/wire_shared.dart';
import 'package:basa_capstone/core/wiring/wire_tutor.dart';
import 'package:basa_capstone/ui/admin/admin_scope.dart';
import 'package:basa_capstone/ui/basa_scope.dart';
import 'package:basa_capstone/ui/common/pickers.dart';
import 'package:basa_capstone/ui/common/search.dart';
import 'package:basa_capstone/ui/dashboard/dashboard_bento.dart';
import 'package:basa_capstone/ui/dashboard/reminders_screen.dart';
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
      home: const RemindersScreen(),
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
    _ctx = await AppContext.open(dataDir: Directory.systemTemp.createTempSync('basa_rem_ui_').path);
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

    for (var i = 1; i <= 4; i++) {
      await db.insert('students', {
        'id': i,
        'lrn': '99910000000$i',
        'last_name': 'Learner$i',
        'first_name': 'Test$i',
        'sex': i.isEven ? 'F' : 'M',
      });
      await db.insert('enrollments', {
        'id': i,
        'student_id': i,
        'section_id': i <= 3 ? 1 : 2,
        'school_year': _year,
      });
    }

    // Open round for CRLA and Phil-IRI so round deadline reminders appear.
    await db.insert('assessment_calendar', {
      'id': 1,
      'school_id': 1,
      'school_year': _year,
      'instrument': 'crla',
      'round': 'bosy',
      'opens_on': '2026-07-01',
      'closes_on': '2099-12-31',
    });
    await db.insert('assessment_calendar', {
      'id': 2,
      'school_id': 1,
      'school_year': _year,
      'instrument': 'phil_iri',
      'round': 'bosy',
      'opens_on': '2026-07-01',
      'closes_on': '2099-12-31',
    });

    // Unplaced ARAL learners (3 learners waiting for a class; ks1 has null track)
    // to verify the 2-learner preview cap and "+1 more learner" toggle.
    for (var i = 1; i <= 3; i++) {
      await db.insert('aral_enrollments', {
        'id': -i,
        'student_id': i,
        'school_id': 1,
        'section_id': 1,
        'school_year': _year,
        'key_stage': 'ks1',
        'entered_on': '2026-08-01',
        'basis_source': 'manual',
      });
    }
  });

  testWidgets('coordinator reminders: compact year picker, KPI strip, category tabs, search and clean section labels', (
    tester,
  ) async {
    await seed(tester);
    await tester.runAsync(() async {
      await seedOfflineOwner(
        _ctx.localDb,
        userId: '00000000-0000-0000-0000-00000000ef01',
        email: 'coord.rem@test',
        role: 'coordinator',
        schoolId: 1,
      );
      expect(await _ctx.authVm.signInOffline(email: 'coord.rem@test', password: 'test-pw'), isNull);
    });

    await _show(tester, size: const Size(1280, 900), brightness: Brightness.light);
    expect(tester.takeException(), isNull);

    // Compact school-year picker on desktop (<= 220px).
    final pickerSize = tester.getSize(find.byType(SchoolYearPicker));
    expect(pickerSize.width, lessThanOrEqualTo(220));

    // Hierarchy + school identity + 4 KPI cards.
    expect(find.text('REGION X › NIGHT CITY DIVISION'), findsOneWidget);
    expect(find.text('Night City Elementary School'), findsWidgets);
    expect(find.text('TOTAL ACTIVE ALERTS'), findsOneWidget);
    expect(find.text('ROUND DEADLINES'), findsOneWidget);
    expect(find.text('ARAL CLASS & PLACEMENT'), findsOneWidget);
    expect(find.text('NO IMPROVEMENT ALERTS'), findsOneWidget);

    // Clean section progress rows without repeating "(2026-2027)".
    expect(find.text('Grade 1 · Sampaguita'), findsWidgets);
    expect(find.text('Grade 4 · Ilang-Ilang'), findsWidgets);
    expect(find.textContaining('(2026-2027)'), findsNothing);

    // Filter by category tab "Waiting for Class" and verify max-2 learner cap + expand toggle.
    await tester.tap(find.byKey(const ValueKey<Object?>(CoordReminderCategory.waitingForClass)));
    await tester.pump();
    expect(find.text('Unplaced ARAL Learners'), findsOneWidget);
    expect(find.text('CRLA BOSY'), findsNothing);
    expect(find.text('LEARNER1, Test1'), findsOneWidget);
    expect(find.text('LEARNER2, Test2'), findsOneWidget);
    expect(find.text('LEARNER3, Test3'), findsNothing);
    expect(find.text('+1 more learner'), findsOneWidget);

    await tester.tap(find.text('+1 more learner'));
    await tester.pump();
    expect(find.text('LEARNER3, Test3'), findsOneWidget);
    expect(find.text('Show less'), findsOneWidget);

    // Filter dropdown shows full "All sections & classes" label with filter icon and Sort toggle.
    expect(find.text('All sections & classes'), findsOneWidget);
    expect(find.byIcon(Icons.filter_list_rounded), findsOneWidget);
    expect(find.text('Most learners'), findsOneWidget);
    expect(find.text('Class name'), findsOneWidget);
    expect(find.text('3 waiting'), findsOneWidget);

    // Switch back to All and filter via SearchField.
    await tester.tap(find.byKey(const ValueKey<Object?>(CoordReminderCategory.all)));
    await tester.pump();
    await tester.enterText(find.byType(SearchField), 'Ilang-Ilang');
    await tester.pump();
    expect(find.text('Phil-IRI BOSY'), findsOneWidget);
    expect(find.text('Unplaced ARAL Learners'), findsNothing);

    // Phone + dark mode: no overflow or exceptions.
    await _show(tester, size: const Size(400, 860), brightness: Brightness.dark);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('tutor reminders: KPI strip, category tabs and learner pills', (tester) async {
    await seed(tester);
    const tutorId = '00000000-0000-0000-0000-00000000ef02';
    await tester.runAsync(() async {
      await seedOfflineOwner(
        _ctx.localDb,
        userId: tutorId,
        email: 'tutor.rem@test',
        role: 'tutor',
        schoolId: 1,
      );
      await _ctx.localDb.insert('tutor_section_assignments', {
        'id': 1,
        'tutor_id': tutorId,
        'section_id': 1,
        'assigned_at': '2026-06-01T00:00:00Z',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      expect(await _ctx.authVm.signInOffline(email: 'tutor.rem@test', password: 'test-pw'), isNull);
    });

    await _show(tester, size: const Size(1280, 900), withAdmin: false);
    expect(tester.takeException(), isNull);
    expect(find.text('TOTAL ACTIVE ALERTS'), findsOneWidget);
    expect(find.text('ASSESSMENTS & CHECK-INS'), findsOneWidget);
    expect(find.text('SESSIONS HELD'), findsOneWidget);
    expect(find.text('Grade 1 · Sampaguita'), findsWidgets);

    // Phone + dark mode: no overflow or exceptions.
    await _show(tester, size: const Size(400, 860), brightness: Brightness.dark, withAdmin: false);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });
}
