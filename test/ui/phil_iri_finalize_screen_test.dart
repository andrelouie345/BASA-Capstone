// test/ui/phil_iri_finalize_screen_test.dart
// Verifies the redesigned Finalize Phil-IRI Round Sign-Off & Closure Ledger:
// - Auto-selects the first Grade 4–10 section (no empty blank screen)
// - Previews live readiness counts (ready to lock, in progress, locked, not started)
// - Bulk Finalize round flow updates counts and shows closure receipt
// - Renders cleanly on desktop dark mode and 390px phone light mode without overflow.
import 'dart:io';

import 'package:basa_capstone/core/wiring/app_context.dart';
import 'package:basa_capstone/core/wiring/wire_shared.dart';
import 'package:basa_capstone/core/wiring/wire_tutor.dart';
import 'package:basa_capstone/ui/admin/phil_iri_finalize_screen.dart';
import 'package:basa_capstone/ui/basa_scope.dart';
import 'package:basa_capstone/ui/theme/basa_theme.dart';
import 'package:basa_capstone/viewmodels/app_viewmodels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers/offline_owner.dart';

late AppViewModels _vms;

Future<void> _waitUntil(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 120 && !done(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 50));
  }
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
        final ctx = await AppContext.open(
          dataDir: Directory.systemTemp.createTempSync('basa_finalize_ui_').path,
        );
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
          'id': 10,
          'school_id': 1,
          'grade_level': '4',
          'section_name': 'Ilang-Ilang',
          'school_year': '2026-2027',
        });
        for (final st in const [
          (101, '100000000101', 'Ana', 'Cruz', 'F'),
          (102, '100000000102', 'Ben', 'Diaz', 'M'),
          (103, '100000000103', 'Cara', 'Reyes', 'F'),
        ]) {
          await db.insert('students', {
            'id': st.$1,
            'school_id': 1,
            'lrn': st.$2,
            'first_name': st.$3,
            'last_name': st.$4,
            'sex': st.$5,
          });
          await db.insert('enrollments', {
            'student_id': st.$1,
            'section_id': 10,
            'school_year': '2026-2027',
            'status': 'active',
          });
        }

        await seedOfflineOwner(
          db,
          userId: '00000000-0000-0000-0000-00000000ad21',
          email: 'coord@nightcity.test',
          role: 'coordinator',
          schoolId: 1,
        );
        expect(await _vms.auth.signInOffline(email: 'coord@nightcity.test', password: 'test-pw'), isNull);

        // Seed 1 completed session (Ana), 1 in-progress session (Ben), and 1 finalized (Cara).
        // Local SQLite trigger requires every new session to start 'in_progress'.
        for (final row in const [
          (-1, 101, '2026-07-12'),
          (-2, 102, '2026-07-13'),
          (-3, 103, '2026-07-11'),
        ]) {
          await db.insert('phil_iri_assessments', {
            'id': row.$1,
            'school_id': 1,
            'section_id': 10,
            'student_id': row.$2,
            'school_year': '2026-2027',
            'round': 'bosy',
            'attempt_no': 1,
            'assessed_at': row.$3,
            'status': 'in_progress',
          });
        }
        await db.update('phil_iri_assessments', {'status': 'completed'}, where: 'id = ?', whereArgs: [-1]);
        await db.update('phil_iri_assessments', {'status': 'completed'}, where: 'id = ?', whereArgs: [-3]);
        await _vms.philIri.finalize(-3);
      });

  testWidgets('desktop dark mode shows live readiness ledger and finalizes completed sessions', (tester) async {
    await seed(tester);
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    await tester.pumpWidget(
      BasaScope(
        vms: _vms,
        child: MaterialApp(
          theme: basaThemeData(Brightness.dark),
          home: const PhilIriFinalizeScreen(),
        ),
      ),
    );
    await _waitUntil(tester, () => find.text('Cruz, Ana').evaluate().isNotEmpty);
    await tester.pumpAndSettle();

    // Auto-selected Grade 4 · Ilang-Ilang and rendered live readiness ledger + dossier.
    expect(find.text('Finalize Phil-IRI Round'), findsOneWidget);
    expect(find.text('Grade 4 · Ilang-Ilang'), findsOneWidget);
    expect(find.text('BOSY Sign-Off Dossier'), findsOneWidget);
    expect(find.text('1 session ready to lock'), findsOneWidget);
    expect(find.text('1 session stays open'), findsOneWidget);
    expect(find.text('1 already finalized'), findsOneWidget);
    expect(find.text('Cruz, Ana'), findsOneWidget);
    expect(find.text('Diaz, Ben'), findsOneWidget);
    expect(find.text('Reyes, Cara'), findsOneWidget);

    // Finalize the 1 completed session via dossier CTA.
    await tester.tap(find.text('Finalize 1 session'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Finalize BOSY for Grade 4 · Ilang-Ilang?'), findsOneWidget);
    await tester.tap(find.text('Finalize 1'));
    await _waitUntil(
      tester,
      () =>
          find.text('Round closure recorded').evaluate().isNotEmpty &&
          find.text('0 sessions ready to lock').evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();

    expect(find.text('Round closure recorded'), findsOneWidget);
    expect(find.textContaining('Finalized now: 1'), findsOneWidget);
    expect(find.text('0 sessions ready to lock'), findsOneWidget);
    expect(find.text('2 already finalized'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone light mode renders finalize sign-off workspace without overflow', (tester) async {
    await seed(tester);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpWidget(
      BasaScope(
        vms: _vms,
        child: MaterialApp(
          theme: basaThemeData(Brightness.light),
          home: const PhilIriFinalizeScreen(),
        ),
      ),
    );
    await _waitUntil(tester, () => find.text('BOSY Sign-Off Dossier').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
