// test/ui/aral_classes_screen_test.dart
// Verifies the redesigned ARAL Classes board (Cards & Table views, tutor
// display, seat capacity bars, filters, pagination, unified single-step New
// Class dialog with DepEd auto-code), 3-tab ARAL Class detail view (Roster |
// Progress | Needs Attention), and light/dark phone layouts without overflow.
import 'dart:io';

import 'package:basa_capstone/core/models/aral_class.dart';
import 'package:basa_capstone/core/models/aral_enrollment.dart';
import 'package:basa_capstone/core/wiring/app_context.dart';
import 'package:basa_capstone/core/wiring/wire_shared.dart';
import 'package:basa_capstone/core/wiring/wire_tutor.dart';
import 'package:basa_capstone/ui/admin/aral_editing.dart';
import 'package:basa_capstone/ui/aral/classes_screen.dart';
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
late int _class1Id;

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
  Future<void> seedAndSignIn(String role, String userId, String email) async {
    if (!seeded) {
      seeded = true;
      _ctx = await AppContext.open(dataDir: Directory.systemTemp.createTempSync('basa_aral_cls_ui_').path);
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
      // Seed an active tutor in users table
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
      userId: userId,
      email: email,
      role: role,
      schoolId: 1,
    );
    expect(await _ctx.authVm.signInOffline(email: email, password: 'test-pw'), isNull);

    // Seed two classes once signed in as coordinator
    if (role == 'coordinator' && (await _vms.aralClass.classes(schoolId: 1, schoolYear: _year)).isEmpty) {
      final c1 = await _vms.aralClass.createClass(
        schoolId: 1,
        schoolYear: _year,
        className: 'ARAL-R-G2-01',
        gradeLevel: 2,
        program: AralClassProgram.ks1,
        tutorId: '00000000-0000-0000-0000-0000000000t1',
        room: 'Reading Room 1',
        schedule: 'Mon, Wed, Fri 1:00–2:00 PM',
        sessionType: AralSessionType.pullOut,
      );
      _class1Id = c1.id!;
      await _vms.aralClass.createClass(
        schoolId: 1,
        schoolYear: _year,
        className: 'ARAL-R-G3-01',
        gradeLevel: 3,
        program: AralClassProgram.ks1,
        tutorId: null,
        room: 'Reading Room 2',
        schedule: 'Tue, Thu 2:00–3:00 PM',
        sessionType: AralSessionType.beforeAfter,
      );
      final e = await _vms.aral.enroll(
        sectionId: 1,
        schoolYear: _year,
        studentId: 1,
        keyStage: AralKeyStage.ks1,
      );
      await _vms.aralClass.place(e.id!, _class1Id);
    }
  }

  testWidgets('desktop ARAL classes board supports Cards/Table switch, filters, unified New Class modal, and 3-tab detail',
      (tester) async {
    await tester.runAsync(() => seedAndSignIn('coordinator', '00000000-0000-0000-0000-00000000ad51', 'coord@test'));
    await _show(tester, const Size(1280, 960), const AralClassesScreen(editor: AdminAralClassEditor()));

    // SchoolYearPicker auto-selects the only available year (2026-2027)
    // Header + hierarchy + Master-Detail Split Workspace
    expect(find.text('REGION X › NIGHT CITY DIVISION › NIGHT CITY ELEMENTARY SCHOOL'), findsOneWidget);
    expect(find.text('ARAL Classes'), findsOneWidget);
    expect(find.text('Export to Excel'), findsOneWidget);
    expect(find.text('New class'), findsOneWidget);
    expect(find.text('GRADE 2'), findsOneWidget);
    expect(find.text('GRADE 3'), findsOneWidget);
    expect(find.text('ARAL-R-G2-01'), findsWidgets);
    expect(find.text('ARAL-R-G3-01'), findsOneWidget);
    expect(find.text('Maria Reyes'), findsWidgets);
    expect(find.text('Unassigned tutor'), findsOneWidget);
    // Right spotlight shows selected class's enrolled learner live
    expect(find.text('1 / 15 seats'), findsOneWidget);
    expect(find.textContaining('Santos'), findsOneWidget);

    // Click ARAL-R-G3-01 in left navigator -> right spotlight updates live
    await tester.tap(find.text('ARAL-R-G3-01'));
    await _settle(tester);
    expect(find.text('0 / 15 seats'), findsOneWidget);
    expect(find.text('No learners placed in ARAL-R-G3-01 yet.'), findsOneWidget);

    // Switch Workspace -> Table and back
    await tester.tap(find.text('Table'));
    await _settle(tester);
    expect(find.text('CLASS & PROGRAM'), findsOneWidget);
    expect(find.text('Maria Reyes'), findsOneWidget);

    await tester.tap(find.text('Workspace'));
    await _settle(tester);
    expect(find.text('Classes (2)'), findsOneWidget);

    // Open wide 2-column New Class dialog
    await tester.tap(find.text('New class'));
    await _settle(tester);
    final dialog = find.byType(Dialog);
    expect(dialog, findsOneWidget);
    expect(find.text('New ARAL Class'), findsOneWidget);

    // Pick Grade G5 -> auto-suggests ARAL-R-G5-01 + tap schedule preset chip
    await tester.tap(find.descendant(of: dialog, matching: find.text('G5')));
    await _settle(tester);
    expect(find.descendant(of: dialog, matching: find.text('ARAL-R-G5-01')), findsWidgets);
    await tester.tap(find.descendant(of: dialog, matching: find.text('MWF 1:00–2:00 PM')));
    await _settle(tester);

    // Select Pull-out and Create class in ONE step
    await tester.tap(find.descendant(of: dialog, matching: find.text('Pull-out')));
    await _settle(tester);
    await tester.tap(find.text('Create class'));
    await _settle(tester);

    expect(find.text('ARAL-R-G5-01'), findsWidgets);

    // Open class detail and switch across Roster | Progress | Needs Attention tabs
    await _show(tester, const Size(1280, 960), AralClassScreen(classId: _class1Id, editor: const AdminAralClassEditor()));
    expect(find.text('ARAL-R-G2-01'), findsWidgets);
    expect(find.textContaining('Santos'), findsOneWidget);
    expect(find.text('Roster (1)'), findsOneWidget);

    await tester.tap(find.text('Progress (1)'));
    await _settle(tester);
    expect(find.textContaining('SANTOS'), findsOneWidget);

    await tester.tap(find.text('Needs Attention (0)'));
    await _settle(tester);
    expect(find.text('No learner needs attention'), findsOneWidget);

    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('tutor read-only phone view fits cleanly in light and dark modes', (tester) async {
    await tester.runAsync(
      () => seedAndSignIn('tutor', '00000000-0000-0000-0000-0000000000t1', 'tutor1@test'),
    );
    for (final b in [Brightness.light, Brightness.dark]) {
      await _show(
        tester,
        const Size(400, 860),
        AralClassesScreen(key: ValueKey(b), editor: null),
        brightness: b,
      );

      expect(find.text('New class'), findsNothing);
      expect(find.text('ARAL-R-G2-01'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester.binding.setSurfaceSize(null);
  });
}
