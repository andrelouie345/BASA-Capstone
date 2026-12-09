// test/ui/sections_screen_test.dart
// Verifies the SectionsScreen desktop/phone layouts, Bento KPI summary,
// school year / grade / adviser filtering, search by adviser, and details modal.
import 'dart:io';

import 'package:basa_capstone/core/wiring/app_context.dart';
import 'package:basa_capstone/core/wiring/wire_shared.dart';
import 'package:basa_capstone/core/wiring/wire_tutor.dart';
import 'package:basa_capstone/ui/basa_scope.dart';
import 'package:basa_capstone/ui/learners/sections_screen.dart';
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

Future<void> _show(WidgetTester tester, Size size) async {
  await tester.binding.setSurfaceSize(size);
  await tester.pumpWidget(
    BasaScope(
      vms: _vms,
      child: MaterialApp(
        theme: basaThemeData(Brightness.dark),
        home: const SectionsScreen(),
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
    final ctx = await AppContext.open(dataDir: Directory.systemTemp.createTempSync('basa_sections_ui_').path);
    final shared = wireShared(ctx);
    final tutor = wireTutor(ctx, shared);
    _vms = appViewModels(ctx, shared, tutor);
    final db = ctx.localDb;

    await db.insert('schools', {
      'id': 1,
      'school_id': 'NCES',
      'school_name': 'Night City Elementary School',
      'division': 'Night City',
      'region_id': 7,
    });
    await db.insert('sections', {
      'id': 1,
      'school_id': 1,
      'school_year': '2026-2027',
      'grade_level': '1',
      'section_name': 'Sampaguita',
      'adviser_name': 'Dennis V. Estrera',
      'adviser_user_id': '00000000-0000-0000-0000-00000000aa01',
    });
    await db.insert('sections', {
      'id': 2,
      'school_id': 1,
      'school_year': '2026-2027',
      'grade_level': '2',
      'section_name': 'Gumamela',
      'adviser_name': 'Gemma T. Nacua',
    });
    await db.insert('sections', {
      'id': 3,
      'school_id': 1,
      'school_year': '2025-2026',
      'grade_level': '1',
      'section_name': 'Rosal',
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
    await db.insert('students', {
      'id': 2,
      'lrn': '123456789002',
      'last_name': 'Reyes',
      'first_name': 'Marco',
      'sex': 'M',
      'school_id': 1,
    });
    await db.insert('enrollments', {
      'student_id': 2,
      'section_id': 1,
      'school_year': '2026-2027',
      'status': 'active',
    });

    await seedOfflineOwner(
      db,
      userId: '00000000-0000-0000-0000-00000000ad09',
      email: 'coord@test',
      role: 'coordinator',
      schoolId: 1,
    );
    expect(await ctx.authVm.signInOffline(email: 'coord@test', password: 'test-pw'), isNull);
  });

  testWidgets('desktop layout renders banner, KPI summary, column headers, and filters', (tester) async {
    await seed(tester);
    await _show(tester, const Size(1280, 820));

    expect(find.text('Night City Elementary School'), findsOneWidget);
    expect(find.text('ENROLLED LEARNERS'), findsOneWidget);
    expect(find.text('ADVISER COVERAGE'), findsOneWidget);
    expect(find.text('2 / 3'), findsOneWidget);
    expect(find.text('Account linked'), findsOneWidget);
    expect(find.text('Name only'), findsOneWidget);
    expect(find.text('Unassigned'), findsOneWidget);
    expect(find.text('2 sections'), findsOneWidget);
    expect(find.text('1 section'), findsOneWidget);

    // Filter by School year
    await tester.tap(find.text('2025-2026'));
    await _settle(tester);
    expect(find.text('Rosal'), findsOneWidget);
    expect(find.text('Sampaguita'), findsNothing);

    // Reset filters
    await tester.tap(find.text('Reset'));
    await _settle(tester);
    expect(find.text('Sampaguita'), findsOneWidget);

    // Filter by Needs adviser
    await tester.tap(find.text('Needs adviser (1)'));
    await _settle(tester);
    expect(find.text('Rosal'), findsOneWidget);
    expect(find.text('Gumamela'), findsNothing);

    // Reset and search by adviser name
    await tester.tap(find.text('Reset'));
    await _settle(tester);
    await tester.enterText(find.byType(TextField), 'Nacua');
    await _settle(tester);
    expect(find.text('Gumamela'), findsOneWidget);
    expect(find.text('Sampaguita'), findsNothing);

    // Clear search and tap a section row to open the details dialog
    await tester.tap(find.byTooltip('Clear search'));
    await _settle(tester);
    await tester.tap(find.text('Sampaguita'));
    await _settle(tester);
    expect(find.text('SECTION DETAILS'), findsOneWidget);
    expect(find.text('Linked to BASA user account'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await _settle(tester);

    expect(tester.takeException(), isNull);
  });

  testWidgets('phone layout renders cleanly without overflow', (tester) async {
    await seed(tester);
    await _show(tester, const Size(400, 860));

    expect(find.text('Sampaguita'), findsOneWidget);
    expect(find.text('Gumamela'), findsOneWidget);
    expect(find.text('Rosal'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
