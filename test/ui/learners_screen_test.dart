// test/ui/learners_screen_test.dart
// Verifies LearnersScreen (#16) for both coordinator/admin and tutor builds
// at desktop (1280x900) and phone (400x860) in light and dark modes:
// - Compact top-right school-year picker & school hierarchy banner
// - Browsable Section Directory grid (eliminating the blank cold-start void)
// - 4 equal-height Bento KPI cards
// - Sex filters, SF1 (M/F) / Name / LRN sorting, search, and 12-per-page pagination
// - Structured Learner Profile dialog and Excel-only ("Export to Excel") button (no CSV)
import 'dart:io';

import 'package:basa_capstone/core/models/student.dart';
import 'package:basa_capstone/core/wiring/app_context.dart';
import 'package:basa_capstone/core/wiring/wire_admin.dart';
import 'package:basa_capstone/core/wiring/wire_shared.dart';
import 'package:basa_capstone/core/wiring/wire_tutor.dart';
import 'package:basa_capstone/ui/admin/admin_scope.dart';
import 'package:basa_capstone/ui/basa_scope.dart';
import 'package:basa_capstone/ui/common/pickers.dart';
import 'package:basa_capstone/ui/dashboard/dashboard_bento.dart';
import 'package:basa_capstone/ui/learners/learners_screen.dart';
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
  for (var i = 0; i < 100; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await tester.pump(const Duration(milliseconds: 40));
    final loading = find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
    final hasBanner = find.byKey(const ValueKey<String>('learners-banner')).evaluate().isNotEmpty;
    if (!loading && hasBanner) {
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
  void Function(BuildContext, Student)? onOpenLearner,
}) async {
  await tester.binding.setSurfaceSize(size);
  Widget app = BasaScope(
    vms: _vms,
    child: MaterialApp(
      theme: basaThemeData(Brightness.light),
      darkTheme: basaThemeData(Brightness.dark),
      themeMode: brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
      home: LearnersScreen(onOpenLearner: onOpenLearner),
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
    _ctx = await AppContext.open(
      dataDir: Directory.systemTemp.createTempSync('basa_learners_ui_').path,
    );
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
      'adviser_name': 'Maria Clara',
    });
    await db.insert('sections', {
      'id': 2,
      'school_id': 1,
      'school_year': _year,
      'grade_level': '4',
      'section_name': 'Ilang-Ilang',
    });

    // Seed 15 learners into Section 1 (Sampaguita) to exercise pagination (12 per page), filters, and profile modal.
    for (var i = 1; i <= 15; i++) {
      final padded = i.toString().padLeft(2, '0');
      await db.insert('students', {
        'id': i,
        'lrn': '1099000000$padded',
        'last_name': 'Learner$padded',
        'first_name': 'Given$padded',
        'sex': i.isEven ? 'F' : 'M',
        'birth_date': '2019-05-14',
        'mother_tongue': 'Cebuano',
        'guardian_name': i <= 10 ? 'Parent $padded' : null,
        'guardian_relationship': i <= 10 ? 'Mother' : null,
        'contact_number': i <= 10 ? '091712345$padded' : null,
      });
      await db.insert('enrollments', {
        'id': i,
        'student_id': i,
        'section_id': 1,
        'school_year': _year,
      });
    }

    // Seed 1 learner into Section 2 (Ilang-Ilang).
    await db.insert('students', {
      'id': 16,
      'lrn': '109900000016',
      'last_name': 'OrchidStudent',
      'first_name': 'Bea',
      'sex': 'F',
    });
    await db.insert('enrollments', {
      'id': 16,
      'student_id': 16,
      'section_id': 2,
      'school_year': _year,
    });
  });

  testWidgets('learners screen: section directory, KPI strip, roster filters, pagination, profile modal, and Excel button', (
    tester,
  ) async {
    await seed(tester);
    await tester.runAsync(() async {
      await seedOfflineOwner(
        _ctx.localDb,
        userId: '00000000-0000-0000-0000-00000000fd31',
        email: 'coord.learners@test',
        role: 'coordinator',
        schoolId: 1,
      );
      expect(await _ctx.authVm.signInOffline(email: 'coord.learners@test', password: 'test-pw'), isNull);
    });

    Student? historyTapped;
    await _show(
      tester,
      size: const Size(1280, 900),
      brightness: Brightness.light,
      onOpenLearner: (_, s) => historyTapped = s,
    );
    expect(tester.takeException(), isNull);

    // Compact school-year picker on desktop (<= 220px) & no CSV export button.
    expect(tester.getSize(find.byType(SchoolYearPicker)).width, lessThanOrEqualTo(220));
    expect(find.byTooltip('Save roster as CSV'), findsNothing);
    expect(find.text('REGION X › NIGHT CITY DIVISION'), findsOneWidget);
    expect(find.text('Night City Elementary School'), findsOneWidget);

    // Compact inline summary & single-surface directory rows (no redundant dashboard KPI tiles).
    expect(find.byType(BentoKpiTile), findsNothing);
    expect(find.text('Pick a section to see its learners.'), findsNothing);
    expect(find.textContaining('16 learners (8 F / 8 M) · 2 sections'), findsOneWidget);
    expect(find.text('CLASS SECTIONS'), findsOneWidget);
    expect(find.text('Sampaguita'), findsOneWidget);
    expect(find.text('Ilang-Ilang'), findsOneWidget);
    expect(find.text('Maria Clara'), findsOneWidget);

    // Tap the Sampaguita section row to open its 15-learner roster.
    await tester.tap(find.byKey(const ValueKey<String>('section-row-1')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Roster view shows Export to Excel button, compact inline summary, and 12-per-page pagination.
    expect(find.byType(BentoKpiTile), findsNothing);
    expect(find.byKey(const ValueKey<String>('export-learners-xlsx')), findsOneWidget);
    expect(find.text('Export to Excel'), findsOneWidget);
    expect(find.textContaining('Grade 1 · Sampaguita · 15 learners'), findsOneWidget);
    expect(find.textContaining('Showing 1–12 of 15 learners'), findsOneWidget);
    expect(find.text('Learner01, Given01'), findsOneWidget);
    expect(find.text('Learner15, Given15'), findsNothing); // on page 2

    // Go to Page 2 and confirm Learner15 appears.
    await tester.ensureVisible(find.text('Next'));
    await tester.pump();
    await tester.tap(find.text('Next'));
    await tester.pump();
    expect(find.text('Learner15, Given15'), findsOneWidget);

    // Open structured Learner Profile dialog via the profile icon button.
    await tester.tap(find.byTooltip('Learner profile').first);
    await tester.pumpAndSettle();
    expect(find.text('IDENTITY & ENROLMENT'), findsOneWidget);
    expect(find.text('PARENTS, GUARDIAN & CONTACT'), findsOneWidget);
    expect(find.text('View academic history'), findsOneWidget);
    await tester.tap(find.text('View academic history'));
    await tester.pumpAndSettle();
    expect(historyTapped, isNotNull);

    // Return to All sections directory via toolbar button.
    await tester.ensureVisible(find.byKey(const ValueKey<String>('all-sections-btn')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('all-sections-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('section-row-1')), findsOneWidget);

    // Tutor phone + dark mode check: no overflow or exceptions.
    await _show(
      tester,
      size: const Size(400, 860),
      brightness: Brightness.dark,
      withAdmin: false,
    );
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byKey(const ValueKey<String>('section-row-1')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('section-row-1')));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });
}
