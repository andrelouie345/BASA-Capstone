// test/ui/aral_checkins_screen_test.dart
// Verifies the redesigned CheckinsHubScreen (eligible KS2-KS3 default filter,
// KS1 hidden toggle, 2-checkpoint milestone matrix, right Checkpoint Journey
// inspector, upgraded CheckinScreen scoring console) and light/dark phone layouts.
import 'dart:io';

import 'package:basa_capstone/core/models/aral_class.dart';
import 'package:basa_capstone/core/models/aral_enrollment.dart';
import 'package:basa_capstone/core/wiring/app_context.dart';
import 'package:basa_capstone/core/wiring/wire_shared.dart';
import 'package:basa_capstone/core/wiring/wire_tutor.dart';
import 'package:basa_capstone/ui/aral/checkin_view.dart';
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
  Future<void> seedAndSignIn() async {
    if (!seeded) {
      seeded = true;
      _ctx = await AppContext.open(dataDir: Directory.systemTemp.createTempSync('basa_aral_chk_ui_').path);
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
      await db.insert('enrollments', {
        'student_id': 1,
        'section_id': 1,
        'school_year': _year,
        'status': 'active',
      });
      await db.insert('enrollments', {
        'student_id': 2,
        'section_id': 2,
        'school_year': _year,
        'status': 'active',
      });
      await db.insert('aral_checkin_tools', {
        'id': 10,
        'key_stage': 'ks2',
        'track': 'basic',
        'checkpoint': 16,
        'language': 'english',
        'title': 'KS2 Basic Check-in 1',
      });
      await db.insert('aral_checkin_items', {
        'id': 101,
        'tool_id': 10,
        'item_no': 1,
        'label': '1',
        'section': 'Part I',
        'prompt': 'Pick the correct vowel sound.',
        'kind': 'choice',
        'answer_key': 'A',
      });
      await db.insert('aral_checkin_items', {
        'id': 102,
        'tool_id': 10,
        'item_no': 2,
        'label': '2',
        'section': 'Part I',
        'prompt': 'Read the word aloud.',
        'kind': 'open',
      });
    }

    await seedOfflineOwner(
      _ctx.localDb,
      userId: '00000000-0000-0000-0000-00000000ad71',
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
      final e2 = await _vms.aral.enroll(
        sectionId: 2,
        schoolYear: _year,
        studentId: 2,
        keyStage: AralKeyStage.ks2,
        track: AralTrack.basic,
      );
      await _vms.aralClass.place(e2.id!, cls.id!);
    }
  }

  testWidgets('desktop CheckinsHubScreen filters to KS2-3 by default, toggles KS1, and opens scoring console',
      (tester) async {
    await tester.runAsync(seedAndSignIn);
    await _show(tester, const Size(1280, 960), const CheckinsHubScreen());

    // Header + hierarchy + eligible KS2 learner shown + KS1 hidden by default
    expect(find.text('REGION X › NIGHT CITY DIVISION › NIGHT CITY ELEMENTARY SCHOOL'), findsOneWidget);
    expect(find.text('Pass cut-off 75% · S16 & S32'), findsOneWidget);
    expect(find.text('1 KS1 / Foundational hidden'), findsOneWidget);
    expect(find.text('Export to Excel'), findsOneWidget);
    expect(find.text('Cruz, Ana'), findsWidgets);
    expect(find.text('Ungab, Julius'), findsNothing);
    expect(find.text('KS2 Basic Check-in 1'), findsOneWidget);

    // Toggle KS1 visibility -> Ungab, Julius appears with No form
    await tester.tap(find.text('1 KS1 / Foundational hidden'));
    await _settle(tester);
    expect(find.text('Ungab, Julius'), findsOneWidget);
    expect(find.text('No form'), findsWidgets);

    // Hide KS1 again and Start Check-in 1 for Cruz, Ana
    await tester.tap(find.text('Showing 1 KS1 / Foundational'));
    await _settle(tester);
    await tester.tap(find.text('Start'));
    await _settle(tester);

    // Upgraded CheckinScreen scoring console opens
    expect(find.text('Check-in scoring'), findsOneWidget);
    expect(find.text('Pick the correct vowel sound.'), findsOneWidget);
    await tester.tap(find.text('A'));
    await _settle(tester);
    expect(find.text('1/2 (50%)'), findsOneWidget);

    await tester.tap(find.text('Correct'));
    await _settle(tester);
    expect(find.text('2/2 (100%)'), findsOneWidget);
    expect(find.text('Met'), findsOneWidget);

    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('phone CheckinsHubScreen fits cleanly in light and dark modes', (tester) async {
    await tester.runAsync(seedAndSignIn);
    for (final b in [Brightness.light, Brightness.dark]) {
      await _show(tester, const Size(400, 860), CheckinsHubScreen(key: ValueKey(b)), brightness: b);
      expect(find.text('Cruz, Ana'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester.binding.setSurfaceSize(null);
  });
}
