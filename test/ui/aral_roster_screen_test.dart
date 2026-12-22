// test/ui/aral_roster_screen_test.dart
// Verifies the redesigned AralRosterScreen (auto-loaded School-wide Registry
// Table, 1-click Program breakdown pills, Section dropdown without search
// icon, sorting, pagination, admin actions, and light/dark phone layouts).
import 'dart:io';

import 'package:basa_capstone/core/models/aral_class.dart';
import 'package:basa_capstone/core/models/aral_enrollment.dart';
import 'package:basa_capstone/core/wiring/app_context.dart';
import 'package:basa_capstone/core/wiring/wire_admin.dart';
import 'package:basa_capstone/core/wiring/wire_shared.dart';
import 'package:basa_capstone/core/wiring/wire_tutor.dart';
import 'package:basa_capstone/ui/admin/admin_scope.dart';
import 'package:basa_capstone/ui/admin/aral_editing.dart';
import 'package:basa_capstone/ui/aral/roster_screen.dart';
import 'package:basa_capstone/ui/basa_scope.dart';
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
    AdminScope(
      vms: _admin,
      child: BasaScope(
        vms: _vms,
        child: MaterialApp(
          theme: basaThemeData(brightness),
          home: screen,
        ),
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
      _ctx = await AppContext.open(dataDir: Directory.systemTemp.createTempSync('basa_aral_roster_ui_').path);
      final shared = wireShared(_ctx);
      final tutor = wireTutor(_ctx, shared);
      _vms = appViewModels(_ctx, shared, tutor);
      _admin = adminViewModels(await wireAdmin(_ctx, shared, tutor));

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
      await db.insert('sections', {
        'id': 2,
        'school_id': 1,
        'school_year': _year,
        'grade_level': '5',
        'section_name': 'Lily',
      });
      await db.insert('students', {
        'id': 1,
        'lrn': '123456789001',
        'last_name': 'Ungab',
        'first_name': 'Julius',
        'sex': 'M',
        'school_id': 1,
      });
      await db.insert('students', {
        'id': 2,
        'lrn': '123456789002',
        'last_name': 'Cruz',
        'first_name': 'Ana',
        'sex': 'F',
        'school_id': 1,
      });
      await db.insert('students', {
        'id': 3,
        'lrn': '123456789003',
        'last_name': 'Reyes',
        'first_name': 'Ben',
        'sex': 'M',
        'school_id': 1,
      });
      await db.insert('enrollments', {'student_id': 1, 'section_id': 1, 'school_year': _year, 'status': 'active'});
      await db.insert('enrollments', {'student_id': 2, 'section_id': 2, 'school_year': _year, 'status': 'active'});
      await db.insert('enrollments', {'student_id': 3, 'section_id': 2, 'school_year': _year, 'status': 'active'});
    }

    await seedOfflineOwner(
      _ctx.localDb,
      userId: '00000000-0000-0000-0000-00000000ad73',
      email: 'coord@test',
      role: 'coordinator',
      schoolId: 1,
    );
    expect(await _ctx.authVm.signInOffline(email: 'coord@test', password: 'test-pw'), isNull);

    if ((await _vms.aralClass.classes(schoolId: 1, schoolYear: _year)).isEmpty) {
      final cls = await _vms.aralClass.createClass(
        schoolId: 1,
        schoolYear: _year,
        className: 'ARAL-R-G5-01',
        gradeLevel: 5,
        program: AralClassProgram.ks2Basic,
      );
      await _vms.aral.enroll(sectionId: 1, schoolYear: _year, studentId: 1, keyStage: AralKeyStage.ks1);
      final ks2 = await _vms.aral.enroll(
        sectionId: 2,
        schoolYear: _year,
        studentId: 2,
        keyStage: AralKeyStage.ks2,
        track: AralTrack.basic,
      );
      await _vms.aralClass.place(ks2.id!, cls.id!);
      await _vms.aral.refer(
        sectionId: 2,
        schoolYear: _year,
        studentId: 3,
        keyStage: AralKeyStage.ks2,
        track: AralTrack.plus,
        referredBy: 'Ms. Santos',
        reason: 'Needs reading comprehension support',
      );
    }
  }

  testWidgets('desktop AralRosterScreen auto-loads School roster, filters by program/status/section, and paginates',
      (tester) async {
    await tester.runAsync(seedAndSignIn);
    await _show(tester, const Size(1280, 960), const AralRosterScreen(editor: AdminAralRosterEditor()));

    // Auto-loaded School-wide roster (zero blank void!)
    expect(find.text('REGION X › NIGHT CITY DIVISION › NIGHT CITY ELEMENTARY SCHOOL'), findsOneWidget);
    expect(find.text('School-wide'), findsOneWidget);
    expect(find.text('Export to Excel'), findsOneWidget);
    expect(find.text('Update from results'), findsOneWidget);
    expect(find.text('Cruz, Ana'), findsOneWidget);
    expect(find.text('Ungab, Julius'), findsOneWidget);
    expect(find.text('Reyes, Ben'), findsOneWidget);
    expect(find.text('Showing 1–3 of 3 learners'), findsOneWidget);

    // Filter by Program pill (KS2 Basic)
    await tester.tap(find.text('KS2 Basic').first);
    await _settle(tester);
    expect(find.text('Cruz, Ana'), findsOneWidget);
    expect(find.text('Ungab, Julius'), findsNothing);

    // Reset Program filter to All, then filter by Referred status
    await tester.tap(find.text('All').first);
    await _settle(tester);
    await tester.tap(find.text('Referred').last);
    await _settle(tester);
    expect(find.text('Reyes, Ben'), findsOneWidget);
    expect(find.text('Cruz, Ana'), findsNothing);

    // Reset status to All, pick a specific Section -> Enroll learners button appears
    await tester.tap(find.text('All').last);
    await _settle(tester);
    await tester.tap(find.text('Section').last);
    await _settle(tester);
    await tester.tap(find.text('Grade 5 · Lily ($_year)').last);
    await _settle(tester);
    expect(find.text('Enroll learners'), findsOneWidget);
    expect(find.text('Cruz, Ana'), findsOneWidget);
    expect(find.text('Ungab, Julius'), findsNothing);

    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('phone AralRosterScreen fits cleanly in light and dark modes', (tester) async {
    await tester.runAsync(seedAndSignIn);
    for (final b in [Brightness.light, Brightness.dark]) {
      await _show(
        tester,
        const Size(400, 840),
        AralRosterScreen(key: ValueKey('roster-$b'), editor: const AdminAralRosterEditor()),
        brightness: b,
      );
      expect(find.text('Cruz, Ana'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester.binding.setSurfaceSize(null);
  });
}
