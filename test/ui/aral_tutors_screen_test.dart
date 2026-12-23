// test/ui/aral_tutors_screen_test.dart
// Verifies the redesigned AralTutorsScreen (Tutor Workload & Assignment Directory):
// - Standardized school hierarchy header, school year selector, Export to Excel
// - Consistent BasaDistributionSummaryCard (Teaching vs No class)
// - Static desktop Master-Detail split (directory search/filter/sort + live
//   workload dossier with session stats, assigned classes, and Open navigation)
// - Phone vertical scroll + bottom-sheet dossier in dark mode.
import 'dart:io';

import 'package:basa_capstone/core/wiring/app_context.dart';
import 'package:basa_capstone/core/wiring/wire_shared.dart';
import 'package:basa_capstone/core/wiring/wire_tutor.dart';
import 'package:basa_capstone/ui/aral/classes_screen.dart' show AralTutorsScreen;
import 'package:basa_capstone/ui/basa_scope.dart';
import 'package:basa_capstone/ui/theme/basa_theme.dart';
import 'package:basa_capstone/viewmodels/app_viewmodels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers/offline_owner.dart';

late AppViewModels _vms;

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _waitUntil(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 120 && !done(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _show(WidgetTester tester, Size size, {Brightness brightness = Brightness.light}) async {
  await tester.binding.setSurfaceSize(size);
  await tester.pumpWidget(
    BasaScope(
      vms: _vms,
      child: MaterialApp(
        theme: basaThemeData(brightness),
        home: const AralTutorsScreen(),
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
  Future<void> seed(WidgetTester tester) => tester.runAsync(() async {
    if (seeded) return;
    seeded = true;
    final ctx = await AppContext.open(
      dataDir: Directory.systemTemp.createTempSync('basa_aral_tutors_ui_').path,
    );
    final shared = wireShared(ctx);
    _vms = appViewModels(ctx, shared, wireTutor(ctx, shared));
    final db = ctx.localDb;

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
      'school_year': '2026-2027',
      'grade_level': '5',
      'section_name': 'Orchid',
    });

    const now = '2026-07-01T08:00:00Z';
    await db.insert('users', {
      'id': '00000000-0000-0000-0000-00000000t001',
      'email': 'edgar@nces.edu.ph',
      'full_name': 'Edgar P. Sumalinog',
      'role': 'tutor',
      'school_id': 1,
      'is_active': 1,
      'tutor_type': 'internal',
      'created_at': now,
    });
    await db.insert('users', {
      'id': '00000000-0000-0000-0000-00000000t002',
      'email': 'marites@nces.edu.ph',
      'full_name': 'Marites L. Cuizon',
      'role': 'tutor',
      'school_id': 1,
      'is_active': 1,
      'tutor_type': 'external',
      'created_at': now,
    });
    await db.insert('users', {
      'id': '00000000-0000-0000-0000-00000000t003',
      'email': 'noel@nces.edu.ph',
      'full_name': 'Noel D. Gica',
      'role': 'tutor',
      'school_id': 1,
      'is_active': 1,
      'created_at': now,
    });

    await db.insert('aral_classes', {
      'id': 10,
      'row_version': 1,
      'school_id': 1,
      'school_year': '2026-2027',
      'class_name': 'ARAL-R-G5-01',
      'grade_level': 5,
      'program': 'ks2_basic',
      'tutor_id': '00000000-0000-0000-0000-00000000t001',
      'session_type': 'pull_out',
      'room': '104',
    });
    await db.insert('aral_classes', {
      'id': 11,
      'row_version': 1,
      'school_id': 1,
      'school_year': '2026-2027',
      'class_name': 'ARAL-R-G5-02',
      'grade_level': 5,
      'program': 'ks2_plus',
      'tutor_id': '00000000-0000-0000-0000-00000000t002',
      'session_type': 'before_after',
    });

    for (var i = 1; i <= 3; i++) {
      await db.insert('students', {
        'id': i,
        'lrn': '30000000000$i',
        'last_name': 'Learner$i',
        'first_name': 'Ana',
        'sex': 'F',
        'school_id': 1,
      });
      await db.insert('enrollments', {
        'student_id': i,
        'section_id': 1,
        'school_year': '2026-2027',
        'status': 'active',
      });
      await db.insert('aral_enrollments', {
        'id': 100 + i,
        'row_version': 1,
        'student_id': i,
        'school_id': 1,
        'section_id': 1,
        'school_year': '2026-2027',
        'key_stage': 'ks2',
        'track': i <= 2 ? 'basic' : 'plus',
        'status': 'active',
        'class_id': i <= 2 ? 10 : 11,
        'basis_source': 'phil_iri',
        'basis_round': 'bosy',
        'basis_level': 'frustration',
        'entered_on': '2026-07-02',
      });
    }

    // Seed one ARAL session + attendance for Edgar's class.
    await db.insert('aral_sessions', {
      'id': 201,
      'row_version': 1,
      'school_id': 1,
      'class_id': 10,
      'tutor_id': '00000000-0000-0000-0000-00000000t001',
      'school_year': '2026-2027',
      'session_no': 1,
      'held_on': '2026-07-10',
      'minutes': 45,
      'setup': 'pull_out',
    });
    await db.insert('aral_attendance', {
      'id': 301,
      'row_version': 1,
      'session_id': 201,
      'enrollment_id': 101,
      'mark': 'present',
    });
    await db.insert('aral_attendance', {
      'id': 302,
      'row_version': 1,
      'session_id': 201,
      'enrollment_id': 102,
      'mark': 'present',
    });

    await seedOfflineOwner(
      db,
      userId: '00000000-0000-0000-0000-00000000ad22',
      email: 'coord@nces.edu.ph',
      role: 'coordinator',
      schoolId: 1,
    );
    expect(await _vms.auth.signInOffline(email: 'coord@nces.edu.ph', password: 'test-pw'), isNull);
  });

  testWidgets('desktop renders Master-Detail tutor workload directory with distribution card, filters, and search',
      (tester) async {
    await seed(tester);
    await _show(tester, const Size(1280, 860));
    await _waitUntil(tester, () => find.text('Edgar P. Sumalinog').evaluate().isNotEmpty);

    // Header + hierarchy + consistent BasaDistributionSummaryCard.
    expect(find.text('ARAL Tutors'), findsOneWidget);
    expect(find.textContaining('NIGHT CITY ELEMENTARY SCHOOL'), findsOneWidget);
    expect(find.text('Export to Excel'), findsOneWidget);
    expect(find.text('TUTOR ASSIGNMENT DISTRIBUTION'), findsOneWidget);
    expect(find.text('2/3'), findsOneWidget);
    expect(find.text('67% teaching'), findsOneWidget);

    // First tutor auto-selected in right workload dossier with real session metrics + assigned class.
    expect(find.text('Edgar P. Sumalinog'), findsWidgets);
    expect(find.text('ARAL-R-G5-01'), findsOneWidget);
    expect(find.text('45m'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);

    // Clicking Noel D. Gica switches right dossier to his unassigned view.
    await tester.tap(find.text('Noel D. Gica'));
    await _settle(tester);
    expect(find.text('No ARAL classes assigned for SY 2026-2027 yet.'), findsOneWidget);

    // Filter to Teaching (2) hides Noel.
    await tester.tap(find.byKey(const ValueKey<String>('tutor-filter-teaching')));
    await _settle(tester);
    expect(find.text('Noel D. Gica'), findsNothing);
    expect(find.text('Edgar P. Sumalinog'), findsWidgets);

    // Filter to No class (1) shows only Noel.
    await tester.tap(find.byKey(const ValueKey<String>('tutor-filter-noClass')));
    await _settle(tester);
    expect(find.text('Noel D. Gica'), findsWidgets);
    expect(find.text('Edgar P. Sumalinog'), findsNothing);

    // Back to All and search by email.
    await tester.tap(find.byKey(const ValueKey<String>('tutor-filter-all')));
    await _settle(tester);
    await tester.enterText(find.byType(TextField), 'marites@');
    await _settle(tester);
    expect(find.text('Marites L. Cuizon'), findsWidgets);
    expect(find.text('ARAL-R-G5-02'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone dark mode opens tutor workload dossier sheet on tap without overflow', (tester) async {
    await seed(tester);
    await _show(tester, const Size(400, 860), brightness: Brightness.dark);
    await _waitUntil(tester, () => find.text('Edgar P. Sumalinog').evaluate().isNotEmpty);

    await tester.ensureVisible(find.text('Edgar P. Sumalinog'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edgar P. Sumalinog'));
    await _settle(tester);

    expect(find.text('ASSIGNED ARAL CLASSES (1)'), findsOneWidget);
    expect(find.text('ARAL-R-G5-01'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
