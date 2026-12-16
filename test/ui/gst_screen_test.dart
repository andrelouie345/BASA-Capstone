// test/ui/gst_screen_test.dart
// Verifies the redesigned GstScreen (Group Screening Test workspace):
// - Smart default section selection (Grades 4–10 only, ignoring Grades 1–3)
// - School hierarchy eyebrow, School year selector, and Export to Excel action
// - Compact 4-metric screening summary strip
// - Live search (name & LRN), status filter chips, sortable columns, pagination
// - 1-click inline Record / Retake / Remove (unsent latest only) flow
// - Grade 4–10 Quick-Pick section browser and responsive phone/light/dark modes
import 'dart:io';

import 'package:basa_capstone/core/wiring/app_context.dart';
import 'package:basa_capstone/core/wiring/wire_shared.dart';
import 'package:basa_capstone/core/wiring/wire_tutor.dart';
import 'package:basa_capstone/ui/basa_scope.dart';
import 'package:basa_capstone/ui/phil_iri/gst_screen.dart';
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

Future<void> _show(WidgetTester tester, Size size, {Brightness brightness = Brightness.light}) async {
  await tester.binding.setSurfaceSize(size);
  await tester.pumpWidget(
    BasaScope(
      vms: _vms,
      child: MaterialApp(
        theme: basaThemeData(brightness),
        home: const GstScreen(),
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
    final ctx = await AppContext.open(dataDir: Directory.systemTemp.createTempSync('basa_gst_ui_').path);
    final shared = wireShared(ctx);
    _vms = appViewModels(ctx, shared, wireTutor(ctx, shared));
    final db = ctx.localDb;

    await db.insert('schools', {
      'id': 1,
      'school_id': 'NCES',
      'school_name': 'Night City Elementary School',
      'division': 'Night City',
      'region_id': 13,
    });
    // Grade 2 section must NOT appear in GST (Grades 4–10 only).
    await db.insert('sections', {
      'id': 1,
      'school_id': 1,
      'school_year': '2026-2027',
      'grade_level': '2',
      'section_name': 'Sampaguita',
    });
    // Grade 4 section with 12 learners (tests pagination > 10 rows per page).
    await db.insert('sections', {
      'id': 2,
      'school_id': 1,
      'school_year': '2026-2027',
      'grade_level': '4',
      'section_name': 'Ilang-Ilang',
    });
    // Grade 7 section (40-item scale) to test Quick-Pick section switching.
    await db.insert('sections', {
      'id': 3,
      'school_id': 1,
      'school_year': '2026-2027',
      'grade_level': '7',
      'section_name': 'Rizal',
    });

    final names = [
      ('Alvarez', 'Bea'),
      ('Bautista', 'Carlo'),
      ('Cruz', 'Dina'),
      ('Dela Cruz', 'Eli'),
      ('Estrada', 'Faye'),
      ('Flores', 'Gio'),
      ('Garcia', 'Hana'),
      ('Hernandez', 'Ian'),
      ('Ilagan', 'Joy'),
      ('Javier', 'Ken'),
      ('Lim', 'Lia'),
      ('Mendoza', 'Max'),
    ];
    for (var i = 0; i < names.length; i++) {
      final id = i + 1;
      await db.insert('students', {
        'id': id,
        'lrn': '1000000000${id.toString().padLeft(2, '0')}',
        'last_name': names[i].$1,
        'first_name': names[i].$2,
        'sex': i.isEven ? 'F' : 'M',
        'school_id': 1,
      });
      await db.insert('enrollments', {
        'student_id': id,
        'section_id': 2,
        'school_year': '2026-2027',
        'status': 'active',
      });
    }

    // One learner in Grade 7 Rizal.
    await db.insert('students', {
      'id': 50,
      'lrn': '100000000050',
      'last_name': 'Soriano',
      'first_name': 'Niko',
      'sex': 'M',
      'school_id': 1,
    });
    await db.insert('enrollments', {
      'student_id': 50,
      'section_id': 3,
      'school_year': '2026-2027',
      'status': 'active',
    });

    // Seed two server-synced GST results in Grade 4 Ilang-Ilang:
    // Learner 1 (Alvarez, Bea): 16/20 -> Passed (default elementary cut-off is 14/20).
    // Learner 2 (Bautista, Carlo): 10/20 -> Needs Oral Reading.
    await db.insert('phil_iri_gst_results', {
      'id': 101,
      'row_version': 1,
      'student_id': 1,
      'school_id': 1,
      'section_id': 2,
      'school_year': '2026-2027',
      'attempt_no': 1,
      'max_score': 20,
      'total_score': 16,
      'literal_correct': 6,
      'inferential_correct': 5,
      'critical_correct': 5,
      'taken_at': '2026-09-10',
    });
    await db.insert('phil_iri_gst_results', {
      'id': 102,
      'row_version': 1,
      'student_id': 2,
      'school_id': 1,
      'section_id': 2,
      'school_year': '2026-2027',
      'attempt_no': 1,
      'max_score': 20,
      'total_score': 10,
      'taken_at': '2026-09-11',
    });

    await seedOfflineOwner(
      db,
      userId: '00000000-0000-0000-0000-00000000ad09',
      email: 'tutor@test',
      role: 'tutor',
      schoolId: 1,
    );
    expect(await _vms.auth.signInOffline(email: 'tutor@test', password: 'test-pw'), isNull);
  });

  testWidgets('auto-selects first Grade 4–10 section with summary strip, search, filter, sort, and pagination',
      (tester) async {
    await seed(tester);
    await _show(tester, const Size(1280, 860));

    // Header + hierarchy + smart default (Grade 4 Ilang-Ilang auto-selected, no blank void).
    expect(find.text('Group Screening Test'), findsWidgets);
    expect(find.textContaining('NIGHT CITY ELEMENTARY SCHOOL'), findsOneWidget);
    expect(find.text('Export to Excel'), findsOneWidget);
    expect(find.text('20-item scale (Grades 4–6)'), findsOneWidget);
    expect(find.textContaining('Sampaguita'), findsNothing);

    // Summary strip metrics: 12 total, 2/12 screened, 1 passed, 1 needs oral, 10 not screened.
    expect(find.text('Total Learners'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(find.text('2 / 12'), findsOneWidget);
    expect(find.text('Passed (Exempt)'), findsOneWidget);
    expect(find.text('Needs Oral Reading'), findsWidgets);

    // Pagination defaults to 10 rows per page (12 learners -> Showing 1–10 of 12).
    expect(find.text('Showing 1–10 of 12'), findsOneWidget);
    expect(find.text('Alvarez, Bea'), findsOneWidget);
    expect(find.text('Mendoza, Max'), findsNothing);

    // Next page shows learners 11–12.
    await tester.ensureVisible(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await _settle(tester);
    expect(find.text('Showing 11–12 of 12'), findsOneWidget);
    expect(find.text('Mendoza, Max'), findsOneWidget);

    // Filter chip: Passed (1).
    await tester.ensureVisible(find.byKey(const ValueKey<String>('gst-filter-passed')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('gst-filter-passed')));
    await _settle(tester);
    expect(find.text('Showing 1–1 of 1'), findsOneWidget);
    expect(find.text('Alvarez, Bea'), findsOneWidget);
    expect(find.text('Bautista, Carlo'), findsNothing);

    // Filter chip: Needs Oral Reading (1).
    await tester.tap(find.byKey(const ValueKey<String>('gst-filter-needsOral')));
    await _settle(tester);
    expect(find.text('Showing 1–1 of 1'), findsOneWidget);
    expect(find.text('Bautista, Carlo'), findsOneWidget);

    // Back to All and search by LRN.
    await tester.tap(find.byKey(const ValueKey<String>('gst-filter-all')));
    await _settle(tester);
    await tester.enterText(find.byType(TextField), '100000000012');
    await _settle(tester);
    expect(find.text('Mendoza, Max'), findsOneWidget);
    expect(find.text('Alvarez, Bea'), findsNothing);

    // Clear search and test sorting by GST Score.
    await tester.tap(find.byTooltip('Clear search'));
    await _settle(tester);
    await tester.tap(find.text('GST Score'));
    await _settle(tester);
    expect(find.text('16/20 · 80%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('inline Record saves score and unsent Remove deletes it cleanly', (tester) async {
    await seed(tester);
    await _show(tester, const Size(1280, 860));

    // Filter to Not Screened so Cruz, Dina is first with a direct Record button.
    await tester.tap(find.byKey(const ValueKey<String>('gst-filter-notScreened')));
    await _settle(tester);
    expect(find.text('Cruz, Dina'), findsOneWidget);

    await tester.tap(find.text('Record').first);
    await _settle(tester);
    expect(find.text('Record GST score'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey<String>('gst-total-field')), '15');
    await tester.tap(find.text('Save score'));
    await _settle(tester);

    // Now 3 / 12 screened, and Cruz, Dina appears under Passed with Remove tooltip (unsent id < 0).
    expect(find.text('3 / 12'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('gst-filter-passed')));
    await _settle(tester);
    expect(find.text('Cruz, Dina'), findsOneWidget);
    expect(find.byTooltip('Remove unsent score'), findsOneWidget);

    // Remove the unsent score via confirm dialog.
    await tester.tap(find.byTooltip('Remove unsent score'));
    await _settle(tester);
    expect(find.text('Remove this GST score?'), findsOneWidget);
    await tester.tap(find.text('Remove'));
    await _settle(tester);

    expect(find.text('2 / 12'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Quick-Pick section grid switches to Grade 7 (40-item scale) and phone/dark mode renders cleanly',
      (tester) async {
    await seed(tester);
    await _show(tester, const Size(400, 860), brightness: Brightness.dark);

    expect(find.text('All Grade 4–10 sections (2)'), findsOneWidget);
    await tester.tap(find.text('All Grade 4–10 sections (2)'));
    await _settle(tester);

    expect(find.text('Rizal'), findsOneWidget);
    expect(find.text('1 learner · 40-item GST'), findsOneWidget);
    await tester.tap(find.text('Rizal'));
    await _settle(tester);

    expect(find.text('40-item scale (Grades 7–10)'), findsOneWidget);
    expect(find.text('Soriano, Niko'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
