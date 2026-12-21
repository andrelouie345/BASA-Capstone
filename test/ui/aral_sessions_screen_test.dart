// test/ui/aral_sessions_screen_test.dart
// Verifies the redesigned AralSessionsScreen Session Logbook & Live Attendance
// Roll Call: auto-selects school year + first class, static desktop split
// containers, live Present/Absent/Excused marking, wide 2-column Log Session
// dialog with presets, and light/dark phone layouts without overflow.
import 'dart:io';

import 'package:basa_capstone/core/models/aral_class.dart';
import 'package:basa_capstone/core/models/aral_enrollment.dart';
import 'package:basa_capstone/core/models/aral_session.dart';
import 'package:basa_capstone/core/wiring/app_context.dart';
import 'package:basa_capstone/core/wiring/wire_shared.dart';
import 'package:basa_capstone/core/wiring/wire_tutor.dart';
import 'package:basa_capstone/ui/aral/sessions_screen.dart';
import 'package:basa_capstone/ui/basa_scope.dart';
import 'package:basa_capstone/ui/theme/basa_theme.dart';
import 'package:basa_capstone/viewmodels/app_viewmodels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers/offline_owner.dart';

const _year = '2026-2027';

late AppContext _ctx;
late AppViewModels _vms;

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _show(
  WidgetTester tester,
  Size size,
  Widget screen, {
  Brightness brightness = Brightness.dark,
}) async {
  await tester.binding.setSurfaceSize(size);
  await tester.pumpWidget(
    BasaScope(
      vms: _vms,
      child: MaterialApp(
        theme: basaThemeData(brightness),
        home: screen,
      ),
    ),
  );
  await _settle(tester);
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  var seeded = false;
  Future<void> seedAndSignIn() async {
    if (!seeded) {
      seeded = true;
      _ctx = await AppContext.open(dataDir: Directory.systemTemp.createTempSync('basa_aral_sess_ui_').path);
      final shared = wireShared(_ctx);
      _vms = appViewModels(_ctx, shared, wireTutor(_ctx, shared));
      final db = _ctx.localDb;
      await db.insert('schools', {
        'id': 1,
        'school_id': 'NCES',
        'school_name': 'Night City Elementary School',
        'division': 'Night City Division',
        'region_id': 13,
      });
      await db.insert('sections', {
        'id': 1,
        'school_id': 1,
        'school_year': _year,
        'grade_level': '2',
        'section_name': 'Rose',
      });
      await db.insert('students', {
        'id': 1,
        'lrn': '123456789012',
        'last_name': 'Santos',
        'first_name': 'Ana',
        'sex': 'F',
        'school_id': 1,
      });
      await db.insert('enrollments', {
        'student_id': 1,
        'section_id': 1,
        'school_year': _year,
        'status': 'active',
      });
      await db.insert('users', {
        'id': '00000000-0000-0000-0000-0000000000t1',
        'email': 'tutor1@test',
        'full_name': 'Maria Reyes',
        'role': 'tutor',
        'school_id': 1,
        'is_active': 1,
      });
    }

    await seedOfflineOwner(
      _ctx.localDb,
      userId: '00000000-0000-0000-0000-00000000ad61',
      email: 'coord@test',
      role: 'coordinator',
      schoolId: 1,
    );
    expect(await _ctx.authVm.signInOffline(email: 'coord@test', password: 'test-pw'), isNull);

    if ((await _vms.aralClass.classes(schoolId: 1, schoolYear: _year)).isEmpty) {
      final cls = await _vms.aralClass.createClass(
        schoolId: 1,
        schoolYear: _year,
        className: 'ARAL-R-G2-01',
        gradeLevel: 2,
        program: AralClassProgram.ks1,
        tutorId: '00000000-0000-0000-0000-0000000000t1',
      );
      final e = await _vms.aral.enroll(
        sectionId: 1,
        schoolYear: _year,
        studentId: 1,
        keyStage: AralKeyStage.ks1,
      );
      await _ctx.localDb.update('aral_enrollments', {'entered_on': '2026-09-01'}, where: 'id = ?', whereArgs: [e.id]);
      await _vms.aralClass.place(e.id!, cls.id!);
      await _vms.aralSession.logSession(
        classId: cls.id!,
        heldOn: DateTime(2026, 9, 25),
        minutes: 60,
        setup: AralSetup.pullOut,
        lesson: 'Vowel Blends',
      );
      await _vms.aralSession.logSession(
        classId: cls.id!,
        heldOn: DateTime(2026, 10, 2),
        minutes: 45,
        setup: AralSetup.afterClass,
        lesson: 'Fluency Practice',
      );
    }
  }

  testWidgets('desktop auto-selects class, shows logbook + live roll call, marks attendance, and logs session',
      (tester) async {
    await tester.runAsync(seedAndSignIn);
    await _show(tester, const Size(1280, 960), const AralSessionsScreen());

    // Header + hierarchy + auto-selected class (no dead-end void)
    expect(find.text('REGION X › NIGHT CITY DIVISION › NIGHT CITY ELEMENTARY SCHOOL'), findsOneWidget);
    expect(find.text('Sessions & Attendance'), findsOneWidget);
    expect(find.text('ARAL-R-G2-01 · G2'), findsOneWidget);
    expect(find.text('Export to Excel'), findsOneWidget);
    expect(find.text('Log session'), findsOneWidget);

    // Month-grouped logbook on left + latest session (#2) live roll call on right
    expect(find.text('OCTOBER 2026'), findsOneWidget);
    expect(find.text('SEPTEMBER 2026'), findsOneWidget);
    expect(find.text('Session Logbook (2)'), findsOneWidget);
    expect(find.textContaining('Santos'), findsOneWidget);
    expect(find.text('1 Unmarked'), findsOneWidget);

    // Tap Present in right roll-call pane -> tally updates live
    await tester.tap(find.text('Present'));
    await _settle(tester);
    expect(find.text('1 Present'), findsOneWidget);
    expect(find.text('0 Unmarked'), findsOneWidget);

    // Switch to session #1 in left logbook -> right roll-call updates live
    await tester.tap(find.text('Vowel Blends'));
    await _settle(tester);
    expect(find.text('1 Unmarked'), findsOneWidget);

    // Open wide 2-column Log Session dialog
    await tester.tap(find.text('Log session'));
    await _settle(tester);
    final dialog = find.byType(Dialog);
    expect(dialog, findsOneWidget);
    expect(find.text('Log ARAL Session'), findsOneWidget);
    await tester.tap(find.descendant(of: dialog, matching: find.text('45m')));
    await _settle(tester);
    await tester.tap(find.text('Cancel'));
    await _settle(tester);

    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('phone layout fits cleanly in light and dark modes and opens standalone AttendanceSheetScreen',
      (tester) async {
    await tester.runAsync(seedAndSignIn);
    for (final b in [Brightness.light, Brightness.dark]) {
      await _show(tester, const Size(400, 860), AralSessionsScreen(key: ValueKey(b)), brightness: b);
      expect(find.text('Sessions & Attendance'), findsOneWidget);
      expect(find.text('OCTOBER 2026'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }

    // Scroll to and tap a session row to open AttendanceSheetScreen
    await tester.ensureVisible(find.text('Fluency Practice'));
    await _settle(tester);
    await tester.tap(find.text('Fluency Practice'));
    await _settle(tester);
    expect(find.textContaining('Santos'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.binding.setSurfaceSize(null);
  });
}
