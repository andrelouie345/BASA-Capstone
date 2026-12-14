// test/ui/crla_import_screen_test.dart
// Verifies the Google Classroom-style CrlaImportScreen flow:
// single-class auto-selection, browse/drop workbook attachment, invalid-extension
// guard, automatic check/preview, optional import options drawer, filtering,
// real end-to-end import + "Import another file" reset, and light/dark layouts.
import 'dart:io';
import 'dart:typed_data';

import 'package:basa_capstone/core/models/crla_assessment.dart';
import 'package:basa_capstone/core/services/xlsx_writer.dart';
import 'package:basa_capstone/core/wiring/app_context.dart';
import 'package:basa_capstone/core/wiring/wire_admin.dart';
import 'package:basa_capstone/core/wiring/wire_shared.dart';
import 'package:basa_capstone/core/wiring/wire_tutor.dart';
import 'package:basa_capstone/ui/admin/admin_scope.dart';
import 'package:basa_capstone/ui/admin/crla_import_screen.dart';
import 'package:basa_capstone/ui/basa_scope.dart';
import 'package:basa_capstone/ui/theme/basa_theme.dart';
import 'package:basa_capstone/viewmodels/admin_viewmodels.dart';
import 'package:basa_capstone/viewmodels/app_viewmodels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers/offline_owner.dart';

late AppViewModels _vms;
late AdminViewModels _admin;
late Uint8List _xlsxBytes;

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 60; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 50));
    if (i >= 6 &&
        find.byType(CircularProgressIndicator).evaluate().isEmpty &&
        find.byType(LinearProgressIndicator).evaluate().isEmpty) {
      break;
    }
  }
}

Future<void> _show(
  WidgetTester tester,
  Size size, {
  Brightness brightness = Brightness.dark,
  WorkbookPickerCallback? pickWorkbook,
}) async {
  await tester.binding.setSurfaceSize(size);
  await tester.pumpWidget(
    AdminScope(
      vms: _admin,
      child: BasaScope(
        vms: _vms,
        child: MaterialApp(
          theme: basaThemeData(brightness),
          home: CrlaImportScreen(pickWorkbook: pickWorkbook),
        ),
      ),
    ),
  );
  await _settle(tester);
}

List<int> _buildScoresheetBytes() => writeXlsx([
      XlsxSheetSpec(
        name: 'G2 MT Reading Scoresheet',
        cells: {
          'C3': 'BoSY',
          'C8': 'Sampaguita',
          'C9': 'Sinugbuanong Binisaya',
          'D9': 80,
          // Row 11: Santos, Ana (active, unassessed -> Ready)
          'B11': '123456789001',
          'C11': 'Santos, Ana',
          'D11': 'Female',
          'E11': '2026-07-10',
          'F11': 8,
          'H11': 9,
          'K11': 1,
          'L11': 2,
          'M11': 78,
          'N11': 1,
          'O11': 10,
          'R11': 5,
          // Row 12: Reyes, Marco (active, already has BOSY MT -> Already scored unless toggle ON)
          'B12': '123456789002',
          'C12': 'Reyes, Marco',
          'D12': 'Male',
          'E12': '2026-07-10',
          'F12': 5,
          'G12': 6,
          // Row 13: Unknown LRN -> Needs attention
          'B13': '999999999999',
          'C13': 'Ghost, Learner',
          'D13': 'Male',
          'E13': '2026-07-10',
          'F13': 6,
          'G13': 5,
        },
      ),
    ]);

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  var seeded = false;
  Future<void> seed(WidgetTester tester) => tester.runAsync(() async {
    if (seeded) return;
    seeded = true;
    final tempDir = Directory.systemTemp.createTempSync('basa_crla_import_ui_');
    final ctx = await AppContext.open(dataDir: tempDir.path);
    final shared = wireShared(ctx);
    final tutor = wireTutor(ctx, shared);
    _admin = adminViewModels(await wireAdmin(ctx, shared, tutor));
    _vms = appViewModels(ctx, shared, tutor);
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

    await seedOfflineOwner(
      db,
      userId: '00000000-0000-0000-0000-00000000ad51',
      email: 'coord@test',
      role: 'coordinator',
      schoolId: 1,
    );
    expect(await ctx.authVm.signInOffline(email: 'coord@test', password: 'test-pw'), isNull);

    // Marco already has a BOSY MT assessment
    await _vms.crla.startAssessment(
      studentId: 2,
      sectionId: 1,
      schoolYear: '2026-2027',
      subjectVariant: 'mt',
      language: 'Sinugbuanong Binisaya',
      round: CrlaRound.bosy,
    );

    _xlsxBytes = Uint8List.fromList(_buildScoresheetBytes());
  });

  testWidgets('Google Classroom flow auto-selects single class, browses, auto-checks, filters, and imports',
      (tester) async {
    await seed(tester);
    var returnInvalidFirst = true;

    await _show(
      tester,
      const Size(1280, 920),
      pickWorkbook: () async {
        if (returnInvalidFirst) {
          return PickedWorkbook(name: 'notes.pdf', bytes: Uint8List.fromList([1, 2, 3]));
        }
        return PickedWorkbook(name: 'crla2_g2_filled.xlsx', bytes: _xlsxBytes);
      },
    );

    // Single Grade 1-3 section is auto-selected; Grade 5 Narra is excluded
    expect(find.text('Grade 2 · Sampaguita (2026-2027)'), findsOneWidget);
    expect(find.textContaining('Narra'), findsNothing);
    expect(find.text('Drag your scoresheet here'), findsOneWidget);
    expect(find.text('3. Review & import'), findsNothing);

    // Non-.xlsx file is rejected with a friendly message
    await tester.tap(find.text('Browse files'));
    await _settle(tester);
    expect(find.textContaining('is not an Excel (.xlsx) file'), findsOneWidget);
    expect(find.text('Drag your scoresheet here'), findsOneWidget);

    // Pick valid .xlsx -> attaches card & auto-checks without extra button click
    returnInvalidFirst = false;
    await tester.tap(find.text('Browse files'));
    await _settle(tester);

    expect(find.text('crla2_g2_filled.xlsx'), findsOneWidget);
    expect(find.text('3. Review & import'), findsOneWidget);
    expect(find.text('1 learner ready to import'), findsOneWidget);
    expect(find.text('Santos, Ana'), findsOneWidget);
    expect(find.text('Reyes, Marco'), findsOneWidget);
    expect(find.text('Ghost, Learner'), findsOneWidget);
    expect(find.textContaining('LRN 999999999999 is not an active learner'), findsOneWidget);

    // Filter to Needs attention (1)
    await tester.tap(find.widgetWithText(ChoiceChip, 'Needs attention (1)'));
    await _settle(tester);
    expect(find.text('Ghost, Learner'), findsOneWidget);
    expect(find.text('Santos, Ana'), findsNothing);

    // Open optional import options -> toggle retake ON -> automatically re-checks to 2 ready
    await tester.ensureVisible(find.text('Import options (optional)'));
    await _settle(tester);
    await tester.tap(find.text('Import options (optional)'));
    await _settle(tester);

    await tester.ensureVisible(find.text('Allow a new attempt if learner already has a score'));
    await _settle(tester);
    await tester.tap(find.text('Allow a new attempt if learner already has a score'));
    await _settle(tester);

    expect(find.widgetWithText(ChoiceChip, 'Ready (2)'), findsOneWidget);
    expect(find.text('Import 2 scores'), findsOneWidget);

    // Toggle back OFF -> auto re-checks back to 1 ready, then run Import
    await tester.ensureVisible(find.text('Allow a new attempt if learner already has a score'));
    await _settle(tester);
    await tester.tap(find.text('Allow a new attempt if learner already has a score'));
    await _settle(tester);

    final importBtn = find.widgetWithText(FilledButton, 'Import 1 score');
    await tester.ensureVisible(importBtn);
    await _settle(tester);
    await tester.tap(importBtn);
    await _settle(tester);

    expect(find.text('Scores imported'), findsOneWidget);
    final failedTexts = find.byType(SelectableText).evaluate().where(
          (e) => ((e.widget as SelectableText).data ?? '').contains('Failed:'),
        );
    if (failedTexts.isNotEmpty) {
      fail('Import had failures: ${(failedTexts.first.widget as SelectableText).data}');
    }
    expect(find.textContaining('Saved 1 assessment'), findsOneWidget);

    // Clicking "Import another file" clears attachment and returns cleanly to the dropzone
    await tester.ensureVisible(find.text('Import another file'));
    await _settle(tester);
    await tester.tap(find.text('Import another file'));
    await _settle(tester);
    expect(find.text('Drag your scoresheet here'), findsOneWidget);
    expect(find.text('3. Review & import'), findsNothing);

    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('phone layout renders cleanly in light and dark modes without overflow', (tester) async {
    await seed(tester);
    for (final b in [Brightness.light, Brightness.dark]) {
      await _show(tester, const Size(400, 860), brightness: b);
      expect(find.text('Choose your class'), findsOneWidget);
      expect(find.text('Upload your scoresheet'), findsOneWidget);
      expect(find.text('Drag your scoresheet here'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester.binding.setSurfaceSize(null);
  });
}
