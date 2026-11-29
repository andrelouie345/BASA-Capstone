// test/ui/dashboard_screen_test.dart
// Verifies Dashboard home (#50, M1-06 & M1-13) across all three roles
// (school coordinator, superadmin, tutor) at phone (400x860) and desktop
// (1280x800) sizes in light and dark mode: compact year picker, CRLA +
// Phil-IRI + ARAL bento cards & visual charts, and superadmin school search.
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
import 'package:basa_capstone/ui/dashboard/dashboard_screen.dart';
import 'package:basa_capstone/ui/theme/basa_colors.dart';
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

Future<void> _settle(WidgetTester tester, {Finder? waitFor}) async {
  var idleStreak = 0;
  for (var i = 0; i < 120; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await tester.pump(const Duration(milliseconds: 40));
    final loading = find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
    final hasKpi = find.byType(BentoKpiTile).evaluate().isNotEmpty;
    final found = waitFor == null || waitFor.evaluate().isNotEmpty;
    if (!loading && hasKpi && found) {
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
  Finder? waitFor,
}) async {
  await tester.binding.setSurfaceSize(size);
  Widget app = BasaScope(
    vms: _vms,
    child: MaterialApp(
      theme: basaThemeData(Brightness.light),
      darkTheme: basaThemeData(Brightness.dark),
      themeMode: brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
      home: const DashboardScreen(),
    ),
  );
  if (withAdmin) app = AdminScope(vms: _admin, child: app);
  await tester.pumpWidget(app);
  await _settle(tester, waitFor: waitFor);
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
    _ctx = await AppContext.open(dataDir: Directory.systemTemp.createTempSync('basa_dash_ui_').path);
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
    await db.insert('schools', {
      'id': 2,
      'school_id': 'NCHS02',
      'school_name': 'Night City High School',
      'region_id': 13,
      'division': 'South Division',
    });
    await db.insert('sections', {
      'id': 1,
      'school_id': 1,
      'school_year': _year,
      'grade_level': '2',
      'section_name': 'Rose',
    });
    await db.insert('sections', {
      'id': 2,
      'school_id': 1,
      'school_year': _year,
      'grade_level': '5',
      'section_name': 'Lily',
    });
    await db.insert('sections', {
      'id': 3,
      'school_id': 2,
      'school_year': _year,
      'grade_level': '7',
      'section_name': 'Rizal',
    });

    for (final (id, school, section, last) in [
      (1, 1, 1, 'Santos'),
      (2, 1, 1, 'Reyes'),
      (3, 1, 2, 'Cruz'),
      (4, 1, 2, 'Bautista'),
      (5, 2, 3, 'Dela Cruz'),
    ]) {
      await db.insert('students', {
        'id': id,
        'lrn': '99900000000$id',
        'last_name': last,
        'first_name': 'Ana',
        'sex': 'F',
        'school_id': school,
      });
      await db.insert('enrollments', {
        'student_id': id,
        'section_id': section,
        'school_year': _year,
        'status': 'active',
      });
    }

    await db.insert('assessment_calendar', {
      'id': 1,
      'school_id': 1,
      'school_year': _year,
      'instrument': 'crla',
      'round': 'bosy',
      'opens_on': '2026-06-01',
      'closes_on': '2027-05-31',
      'skipped': 0,
    });
    await db.insert('assessment_calendar', {
      'id': 2,
      'school_id': 1,
      'school_year': _year,
      'instrument': 'phil_iri',
      'round': 'bosy',
      'opens_on': '2026-06-01',
      'closes_on': '2027-05-31',
      'skipped': 0,
    });

    Future<int> localId() async => -(await db.rawInsert("INSERT INTO local_ids (made_at) VALUES (datetime('now'))"));
    final classId = await localId();
    await db.insert('aral_classes', {
      'id': classId,
      'school_id': 1,
      'school_year': _year,
      'class_name': 'ARAL-R-G5-01',
      'grade_level': 5,
      'session_type': 'pull_out',
    });
    final enroll1 = await localId();
    await db.insert('aral_enrollments', {
      'id': enroll1,
      'student_id': 3,
      'school_id': 1,
      'section_id': 2,
      'school_year': _year,
      'key_stage': 'ks2',
      'track': 'basic',
      'entered_on': '2026-08-01',
      'basis_source': 'manual',
      'class_id': classId,
    });
    final enroll2 = await localId();
    await db.insert('aral_enrollments', {
      'id': enroll2,
      'student_id': 4,
      'school_id': 1,
      'section_id': 2,
      'school_year': _year,
      'key_stage': 'ks2',
      'track': 'basic',
      'entered_on': '2026-08-01',
      'basis_source': 'manual',
      'class_id': classId,
    });
    await db.update(
      'aral_enrollments',
      {'status': 'exited', 'exited_on': '2026-10-01', 'exit_reason': 'grade_level_ready'},
      where: 'id = ?',
      whereArgs: [enroll2],
    );
  });

  testWidgets('coordinator dashboard: compact year picker, hierarchy, CRLA/Phil-IRI/ARAL cards and charts', (
    tester,
  ) async {
    await seed(tester);
    await tester.runAsync(() async {
      await seedOfflineOwner(
        _ctx.localDb,
        userId: '00000000-0000-0000-0000-00000000da01',
        email: 'coord.dash@test',
        role: 'coordinator',
        schoolId: 1,
      );
      expect(await _ctx.authVm.signInOffline(email: 'coord.dash@test', password: 'test-pw'), isNull);
    });

    await _show(tester, size: const Size(1280, 800), brightness: Brightness.light);
    expect(tester.takeException(), isNull);
    // M1-06: compact school-year picker on desktop (not full-width 1100px).
    final pickerSize = tester.getSize(find.byType(SchoolYearPicker));
    expect(pickerSize.width, lessThanOrEqualTo(220));
    // M1-08 hierarchy + M1-06 4 top KPI cards & Overview tab.
    expect(find.text('REGION X › NIGHT CITY DIVISION'), findsOneWidget);
    expect(find.text('Night City Elementary School'), findsOneWidget);
    expect(find.text('CRLA · GRADES 1–3'), findsWidgets);
    expect(find.text('PHIL-IRI · GRADES 4–10'), findsWidgets);
    expect(find.text('ARAL & SRP'), findsOneWidget);
    expect(find.textContaining('Reminders & ARAL notices'), findsOneWidget);

    // Switch through CRLA, Phil-IRI, and ARAL & Notices tabs; verify segmented bars render > 0px.
    await tester.tap(find.byKey(const ValueKey(DashboardCategory.crla)));
    await _settle(tester);
    expect(find.text('CRLA reading profiles'), findsOneWidget);
    expect(find.text('ARAL progress since start (CRLA)'), findsOneWidget);
    for (final bar in find.byType(SegmentedBar).evaluate()) {
      expect(bar.size!.height, greaterThan(0));
    }

    await tester.tap(find.byKey(const ValueKey(DashboardCategory.philIri)));
    await _settle(tester);
    expect(find.text('Phil-IRI Form 2b bands'), findsOneWidget);
    expect(find.text('ARAL progress since start (Phil-IRI)'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey(DashboardCategory.aralNotices)));
    await _settle(tester);
    expect(find.text('ARAL progress since start (CRLA)'), findsOneWidget);
    expect(find.text('ARAL progress since start (Phil-IRI)'), findsOneWidget);
    expect(find.textContaining('Reminders & ARAL notices'), findsOneWidget);

    // Semantic colour mapping check: Grade Level Ready is green (tertiary), never red (error).
    for (final b in [Brightness.light, Brightness.dark]) {
      final scheme = basaColorScheme(b, const {});
      expect(seriesColorFor(scheme, 'Grade Level Ready'), equals(scheme.tertiary));
      expect(seriesColorFor(scheme, 'Reading At Grade Level'), equals(scheme.tertiary));
      expect(seriesColorFor(scheme, 'Low Emerging Reader'), equals(scheme.error));
      expect(seriesColorFor(scheme, '3-LD Frustration'), equals(scheme.error));
      expect(seriesColorFor(scheme, '3-LD Instructional'), isNot(equals(scheme.outline)));
    }

    // Phone + dark mode: no overflow or exceptions.
    await _show(tester, size: const Size(400, 860), brightness: Brightness.dark);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('superadmin dashboard: searchable schools list filters live', (tester) async {
    await seed(tester);
    await tester.runAsync(() async {
      await seedOfflineOwner(
        _ctx.localDb,
        userId: '00000000-0000-0000-0000-00000000da02',
        email: 'super.dash@test',
        role: 'admin',
        schoolId: null,
      );
      expect(await _ctx.authVm.signInOffline(email: 'super.dash@test', password: 'test-pw'), isNull);
    });

    await _show(tester, size: const Size(1280, 800));
    expect(tester.takeException(), isNull);
    expect(find.text('Regional Overview'), findsOneWidget);

    // Scroll to the searchable schools directory.
    await tester.scrollUntilVisible(find.byType(SearchField), 300, scrollable: find.byType(Scrollable).first);
    await _settle(tester);
    expect(find.text('Night City Elementary School'), findsOneWidget);
    expect(find.text('Night City High School'), findsOneWidget);

    await tester.enterText(find.byType(SearchField), 'High');
    await tester.pump();
    expect(find.text('Night City High School'), findsOneWidget);
    expect(find.text('Night City Elementary School'), findsNothing);
    expect(find.text('1 of 2'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _show(tester, size: const Size(400, 860));
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('tutor dashboard: clean section labels, ARAL activity and alerts', (tester) async {
    await seed(tester);
    const tutorId = '00000000-0000-0000-0000-00000000da03';
    await tester.runAsync(() async {
      await seedOfflineOwner(
        _ctx.localDb,
        userId: tutorId,
        email: 'tutor.dash@test',
        role: 'tutor',
        schoolId: 1,
      );
      await _ctx.localDb.insert('tutor_section_assignments', {
        'id': 1,
        'tutor_id': tutorId,
        'section_id': 1,
        'assigned_at': '2026-06-01T00:00:00Z',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await _ctx.localDb.insert('tutor_section_assignments', {
        'id': 2,
        'tutor_id': tutorId,
        'section_id': 2,
        'assigned_at': '2026-06-01T00:00:00Z',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      expect(await _ctx.authVm.signInOffline(email: 'tutor.dash@test', password: 'test-pw'), isNull);
    });

    await _show(tester, size: const Size(1280, 800), withAdmin: false);
    expect(tester.takeException(), isNull);
    expect(find.text('Grade 2 · Rose'), findsOneWidget);
    expect(find.text('Grade 5 · Lily'), findsOneWidget);
    expect(find.text('Monthly sessions & attendance'), findsOneWidget);
    expect(find.text('Reminders & alerts'), findsOneWidget);
    // Plain wording: no awkward "learner(s)".
    expect(find.textContaining('learner(s)'), findsNothing);

    await _show(tester, size: const Size(400, 860), brightness: Brightness.dark, withAdmin: false);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });
}
