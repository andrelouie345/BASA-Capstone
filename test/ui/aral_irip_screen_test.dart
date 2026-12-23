// test/ui/aral_irip_screen_test.dart
// Verifies the redesigned IripHubScreen (eligible KS2-KS3 default filter,
// KS1 hidden toggle, 31% learner strip + 69% 8-week strand roadmap & 1-tap
// inline coaching card, Cycle 1 start, inline rating, and next week addition)
// and light/dark phone layouts.
import 'dart:io';

import 'package:basa_capstone/core/models/aral_class.dart';
import 'package:basa_capstone/core/models/aral_enrollment.dart';
import 'package:basa_capstone/core/wiring/app_context.dart';
import 'package:basa_capstone/core/wiring/wire_shared.dart';
import 'package:basa_capstone/core/wiring/wire_tutor.dart';
import 'package:basa_capstone/ui/aral/irip_view.dart';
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
late int _ks2EnrollmentId;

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
      _ctx = await AppContext.open(dataDir: Directory.systemTemp.createTempSync('basa_aral_irip_ui_').path);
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

      // Seed KS2-3 Basic IRIP targets (Filipino & English strands)
      await db.insert('aral_irip_targets', {
        'id': 1,
        'program': 'basic_ks23',
        'strand': 'filipino',
        'seq': 1,
        'focus': 'Pagkilala sa Tunog',
        'letter_focus': 'Mm, Aa, Ss',
        'sight_words': 'ang, mga, sa',
        'is_active': 1,
      });
      await db.insert('aral_irip_targets', {
        'id': 2,
        'program': 'basic_ks23',
        'strand': 'filipino',
        'seq': 2,
        'focus': 'Pagpapantig',
        'letter_focus': 'Ii, Oo, Bb',
        'sight_words': 'ito, siya, sila',
        'is_active': 1,
      });
      await db.insert('aral_irip_targets', {
        'id': 3,
        'program': 'basic_ks23',
        'strand': 'english',
        'seq': 1,
        'focus': 'Initial Sounds',
        'letter_focus': 'm, a, s',
        'sight_words': 'the, and, is',
        'is_active': 1,
      });
      await db.insert('aral_irip_targets', {
        'id': 4,
        'program': 'basic_ks23',
        'strand': 'english',
        'seq': 2,
        'focus': 'Short Vowels',
        'letter_focus': 'e, i, o, u',
        'sight_words': 'you, are, we',
        'is_active': 1,
      });

    }

    await seedOfflineOwner(
      _ctx.localDb,
      userId: '00000000-0000-0000-0000-00000000ad72',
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
      _ks2EnrollmentId = ks2.id!;
    }
  }

  testWidgets('desktop IripHubScreen hides KS1 by default, starts Cycle 1, rates inline, and adds Week 2',
      (tester) async {
    await tester.runAsync(seedAndSignIn);
    await _show(tester, const Size(1280, 960), const IripHubScreen());

    // Eligible KS2 Basic learner shown; KS1 learner hidden by default
    expect(find.text('Cruz, Ana'), findsWidgets);
    expect(find.text('Ungab, Julius'), findsNothing);
    expect(find.text('1 KS1 / Foundational hidden'), findsOneWidget);

    // Toggle KS1 visibility on & back off
    await tester.tap(find.text('1 KS1 / Foundational hidden'));
    await _settle(tester);
    expect(find.text('Ungab, Julius'), findsWidgets);

    await tester.tap(find.text('Showing +1 KS1 / Foundational'));
    await _settle(tester);
    expect(find.text('Ungab, Julius'), findsNothing);

    // Start Cycle 1 from the canvas welcome card
    expect(find.text('Start Cycle 1'), findsOneWidget);
    await tester.tap(find.text('Start Cycle 1'));
    await _settle(tester);

    // Both Filipino and English strands should appear with W1..W8 roadmap
    expect(find.text('FILIPINO'), findsOneWidget);
    expect(find.text('ENGLISH'), findsOneWidget);
    expect(find.text('W1'), findsNWidgets(2));
    expect(find.text('W8'), findsNWidgets(2));

    // Curriculum details & 1-tap inline rating pills appear
    expect(find.text('Observed'), findsOneWidget);
    expect(find.text('Partial'), findsOneWidget);
    expect(find.text('Not observed'), findsOneWidget);

    // 1-tap rate Observed -> unlocks suggested next target and Add Week 2 button
    await tester.ensureVisible(find.text('Observed'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Observed'));
    await _settle(tester);

    expect(find.text('Add Week 2'), findsOneWidget);
    await tester.ensureVisible(find.text('Add Week 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Week 2'));
    await _settle(tester);

    expect(find.text('Week 2 of 8'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('phone IripHubScreen and embedded IripView fit cleanly in light and dark modes', (tester) async {
    await tester.runAsync(seedAndSignIn);
    for (final b in [Brightness.light, Brightness.dark]) {
      await _show(tester, const Size(400, 840), IripHubScreen(key: ValueKey('hub-$b')), brightness: b);
      expect(find.text('Cruz, Ana'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _show(
        tester,
        const Size(400, 840),
        Scaffold(body: IripView(key: ValueKey('view-$b'), enrollmentId: _ks2EnrollmentId)),
        brightness: b,
      );
      expect(find.text('FILIPINO'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester.binding.setSurfaceSize(null);
  });
}
