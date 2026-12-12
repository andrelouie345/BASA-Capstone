// test/ui/crla_export_screen_test.dart
// Verifies the redesigned CrlaExportScreen Split-Pane Export Workbench:
// desktop split-pane & phone vertical layouts, live Export Summary updates,
// section/round/teacher/template state, error prevention, and light/dark modes.
import 'dart:io';

import 'package:basa_capstone/core/wiring/app_context.dart';
import 'package:basa_capstone/core/wiring/wire_shared.dart';
import 'package:basa_capstone/core/wiring/wire_tutor.dart';
import 'package:basa_capstone/ui/basa_scope.dart';
import 'package:basa_capstone/ui/crla/crla_export_screen.dart';
import 'package:basa_capstone/ui/theme/basa_theme.dart';
import 'package:basa_capstone/viewmodels/app_viewmodels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers/offline_owner.dart';

late AppViewModels _vms;
late Directory _tempDir;

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _show(
  WidgetTester tester,
  Size size, {
  Brightness brightness = Brightness.dark,
}) async {
  await tester.binding.setSurfaceSize(size);
  await tester.pumpWidget(
    BasaScope(
      vms: _vms,
      child: MaterialApp(
        theme: basaThemeData(brightness),
        home: const CrlaExportScreen(),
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
    _tempDir = Directory.systemTemp.createTempSync('basa_crla_export_ui_');
    final ctx = await AppContext.open(dataDir: _tempDir.path);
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
    await db.insert('sections', {
      'id': 1,
      'school_id': 1,
      'school_year': '2026-2027',
      'grade_level': '2',
      'section_name': 'Sampaguita',
    });
    // Grade 5 must be excluded from Grade 1-3 export section list.
    await db.insert('sections', {
      'id': 2,
      'school_id': 1,
      'school_year': '2026-2027',
      'grade_level': '5',
      'section_name': 'Narra',
    });

    await db.insert('students', {
      'id': 1,
      'lrn': '123456789001',
      'last_name': 'Santos',
      'first_name': 'Ana',
      'sex': 'F',
      'school_id': 1,
    });
    await db.insert('students', {
      'id': 2,
      'lrn': '123456789002',
      'last_name': 'Reyes',
      'first_name': 'Marco',
      'sex': 'M',
      'school_id': 1,
    });
    for (final id in [1, 2]) {
      await db.insert('enrollments', {
        'student_id': id,
        'section_id': 1,
        'school_year': '2026-2027',
        'status': 'active',
      });
    }

    await db.insert('crla_assessments', {
      'id': -1,
      'student_id': 1,
      'school_id': 1,
      'section_id': 1,
      'school_year': '2026-2027',
      'subject_variant': 'mt',
      'language': 'Sinugbuanong Binisaya',
      'round': 'bosy',
      'attempt_no': 1,
      'assessed_at': '2026-07-01T08:00:00Z',
    });
    await db.insert('crla_assessments', {
      'id': -2,
      'student_id': 2,
      'school_id': 1,
      'section_id': 1,
      'school_year': '2026-2027',
      'subject_variant': 'fil',
      'language': 'Tagalog',
      'round': 'mosy',
      'attempt_no': 1,
      'assessed_at': '2026-10-01T08:00:00Z',
    });

    await seedOfflineOwner(
      db,
      userId: '00000000-0000-0000-0000-00000000ad31',
      email: 'tutor@test',
      role: 'tutor',
      schoolId: 1,
    );
    expect(await ctx.authVm.signInOffline(email: 'tutor@test', password: 'test-pw'), isNull);
  });

  testWidgets('desktop split-pane updates live summary, validates template path, and gates export button',
      (tester) async {
    await seed(tester);
    await _show(tester, const Size(1280, 860));

    // Initial state: export disabled until section + valid .xlsx template are provided.
    expect(find.text('Export Summary'), findsOneWidget);
    expect(find.text('.XLSX'), findsOneWidget);
    expect(find.text('Select a Grade 1–3 section to enable export.'), findsOneWidget);
    expect(find.text('Waiting for path'), findsOneWidget);

    final exportButtonFinder = find.widgetWithText(FilledButton, 'Export Scoresheet (.xlsx)');
    expect(tester.widget<FilledButton>(exportButtonFinder).onPressed, isNull);

    // Pick Grade 2 · Sampaguita (and confirm Grade 5 Narra is excluded)
    await tester.tap(find.text('Section'));
    await _settle(tester);
    expect(find.textContaining('Narra'), findsNothing);
    await tester.tap(find.text('Grade 2 · Sampaguita (2026-2027)').last);
    await _settle(tester);

    expect(find.text('Night City Elementary School (Region X › Night City)'), findsOneWidget);
    expect(find.text('Grade 2 · Sampaguita'), findsOneWidget);
    expect(find.text('2 active learners'), findsOneWidget);
    expect(find.text('MT: 1 · FIL: 0 · ENG: 0'), findsOneWidget);
    expect(find.text('Provide the blank DepEd CRLA2 .xlsx template path to enable export.'), findsOneWidget);

    // Switch round to MOSY -> counts update dynamically
    await tester.tap(find.text('MOSY'));
    await _settle(tester);
    expect(find.text('MOSY (Middle of School Year)'), findsOneWidget);
    expect(find.text('MT: 0 · FIL: 1 · ENG: 0'), findsOneWidget);

    // Type Teacher header -> updates summary live
    final textFields = find.byType(TextField);
    await tester.enterText(textFields.at(0), 'Teacher Maria');
    await _settle(tester);
    expect(find.text('Teacher Maria'), findsWidgets);

    // Missing template file -> File not found, export still disabled
    final missingPath = '${_tempDir.path}${Platform.pathSeparator}missing_template.xlsx';
    await tester.enterText(textFields.at(1), missingPath);
    await _settle(tester);
    expect(find.text('File not found'), findsOneWidget);
    expect(find.text('Template file was not found at that path.'), findsOneWidget);
    expect(tester.widget<FilledButton>(exportButtonFinder).onPressed, isNull);

    // Existing .xlsx file -> Ready pill + export button enabled
    final validFile = File('${_tempDir.path}${Platform.pathSeparator}CRLA2_Grade2.xlsx');
    await tester.runAsync(() => validFile.writeAsBytes([1, 2, 3]));
    await tester.enterText(textFields.at(1), validFile.path);
    await _settle(tester);
    expect(find.text('Ready'), findsOneWidget);
    expect(find.text('CRLA2_Grade2.xlsx'), findsWidgets);
    expect(tester.widget<FilledButton>(exportButtonFinder).onPressed, isNotNull);

    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('phone layout renders cleanly in light and dark modes without overflow', (tester) async {
    await seed(tester);
    for (final b in [Brightness.light, Brightness.dark]) {
      await _show(tester, const Size(400, 860), brightness: b);
      expect(find.text('Export Summary'), findsOneWidget);
      expect(find.text('1. Target Class & Assessment Round'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester.binding.setSurfaceSize(null);
  });
}
