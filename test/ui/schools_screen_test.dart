// test/ui/schools_screen_test.dart
// Verifies SchoolsScreen single-school profile and multi-school Bento directory
// layouts at desktop and phone sizes, search, region filtering, and detail modal.
import 'dart:io';

import 'package:basa_capstone/core/wiring/app_context.dart';
import 'package:basa_capstone/core/wiring/wire_shared.dart';
import 'package:basa_capstone/core/wiring/wire_tutor.dart';
import 'package:basa_capstone/ui/admin/school_editing.dart';
import 'package:basa_capstone/ui/basa_scope.dart';
import 'package:basa_capstone/ui/learners/schools_screen.dart';
import 'package:basa_capstone/ui/theme/basa_theme.dart';
import 'package:basa_capstone/viewmodels/app_viewmodels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers/offline_owner.dart';

AppContext? _ctx;
late AppViewModels _vms;

Future<void> _ensureContext() async {
  if (_ctx != null) return;
  final ctx = await AppContext.open(dataDir: Directory.systemTemp.createTempSync('basa_schools_ui_').path);
  final shared = wireShared(ctx);
  _vms = appViewModels(ctx, shared, wireTutor(ctx, shared));
  _ctx = ctx;
}

Future<void> _clearSchoolsData() async {
  final db = _ctx!.localDb;
  await db.delete('enrollments');
  await db.delete('students');
  await db.delete('sections');
  await db.delete('schools');
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _show(
  WidgetTester tester,
  Size size, {
  SchoolsEditor? editor,
}) async {
  await tester.binding.setSurfaceSize(size);
  await tester.pumpWidget(
    BasaScope(
      vms: _vms,
      child: MaterialApp(
        theme: basaThemeData(Brightness.dark),
        home: SchoolsScreen(editor: editor),
      ),
    ),
  );
  await _settle(tester);
}

Future<void> _seedSingleSchoolEnv() async {
  await _ensureContext();
  await _clearSchoolsData();
  final db = _ctx!.localDb;

  await db.insert('schools', {
    'id': 1,
    'school_id': 'NCES-DEMO',
    'school_name': 'Night City Elementary School',
    'division': 'Night City Division',
    'region_id': 13,
  });
  await db.insert('sections', {
    'id': 1,
    'school_id': 1,
    'school_year': '2026-2027',
    'grade_level': '1',
    'section_name': 'Sampaguita',
  });
  await db.insert('students', {
    'id': 1,
    'lrn': '123456789001',
    'last_name': 'Santos',
    'first_name': 'Ana',
    'sex': 'F',
    'school_id': 1,
  });
  await db.insert('enrollments', {
    'student_id': 1,
    'section_id': 1,
    'school_year': '2026-2027',
    'status': 'active',
  });

  await seedOfflineOwner(
    db,
    userId: '00000000-0000-0000-0000-00000000ad11',
    email: 'coord@test',
    role: 'coordinator',
    schoolId: 1,
  );
  expect(await _ctx!.authVm.signInOffline(email: 'coord@test', password: 'test-pw'), isNull);
}

Future<void> _seedMultiSchoolEnv() async {
  await _ensureContext();
  await _clearSchoolsData();
  final db = _ctx!.localDb;

  await db.insert('schools', {
    'id': 1,
    'school_id': 'NCES-01',
    'school_name': 'Night City Elementary School',
    'division': 'Night City Division',
    'region_id': 13,
  });
  await db.insert('schools', {
    'id': 2,
    'school_id': 'MNL-02',
    'school_name': 'Manila Central School',
    'division': 'Manila Division',
    'region_id': 7,
  });
  await db.insert('schools', {
    'id': 3,
    'school_id': 'CDO-03',
    'school_name': 'Cagayan Pilot School',
    'division': 'Cagayan de Oro',
    'region_id': 13,
  });
  await db.insert('sections', {
    'id': 10,
    'school_id': 1,
    'school_year': '2026-2027',
    'grade_level': '2',
    'section_name': 'Narra',
  });

  await seedOfflineOwner(
    db,
    userId: '00000000-0000-0000-0000-00000000ad12',
    email: 'super@test',
    role: 'admin',
    schoolId: null,
  );
  expect(await _ctx!.authVm.signInOffline(email: 'super@test', password: 'test-pw'), isNull);
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  testWidgets('single school renders profile view without search bar on desktop and phone', (tester) async {
    await tester.runAsync(_seedSingleSchoolEnv);

    for (final size in const [Size(1280, 820), Size(400, 860)]) {
      await _show(tester, size);
      expect(find.text('Night City Elementary School'), findsWidgets);
      expect(find.text('SCHOOL PROFILE'), findsOneWidget);
      expect(find.text('NCES-DEMO'), findsWidgets);
      expect(find.text('Region X — Northern Mindanao'), findsOneWidget);
      expect(find.text('Night City Division'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(tester.takeException(), isNull);
    }
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('multi-school directory supports search, region filter, reset, and details modal', (tester) async {
    await tester.runAsync(_seedMultiSchoolEnv);

    await _show(tester, const Size(1280, 820), editor: const AdminSchoolsEditor());

    expect(find.text('Registered Schools'), findsOneWidget);
    expect(find.text('Add school'), findsOneWidget);
    expect(find.text('Night City Elementary School'), findsOneWidget);
    expect(find.text('Manila Central School'), findsOneWidget);
    expect(find.text('Cagayan Pilot School'), findsOneWidget);

    // Filter by region chip (NCR = Region 7)
    await tester.tap(find.widgetWithText(ChoiceChip, 'NCR'));
    await _settle(tester);
    expect(find.text('Manila Central School'), findsOneWidget);
    expect(find.text('Night City Elementary School'), findsNothing);

    // Reset filters
    await tester.tap(find.text('Reset'));
    await _settle(tester);
    expect(find.text('Night City Elementary School'), findsOneWidget);

    // Search by DepEd ID
    await tester.enterText(find.byType(TextField), 'CDO-03');
    await _settle(tester);
    expect(find.text('Cagayan Pilot School'), findsOneWidget);
    expect(find.text('Manila Central School'), findsNothing);

    // Clear search and tap row to open details dialog
    await tester.tap(find.byTooltip('Clear search'));
    await _settle(tester);
    await tester.tap(find.text('Manila Central School'));
    await _settle(tester);
    expect(find.text('SCHOOL DETAILS'), findsOneWidget);
    expect(find.text('NCR — National Capital Region'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await _settle(tester);

    // Phone size renders cleanly
    await _show(tester, const Size(400, 860), editor: const AdminSchoolsEditor());
    expect(find.text('Manila Central School'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });
}
