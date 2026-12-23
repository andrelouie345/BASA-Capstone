// test/ui/crla_section_screen_test.dart
// Verifies the redesigned CrlaSectionScreen: auto-selected latest-year
// Grade 1-3 section (zero blank landing screen), 1-click section & year
// switcher, Literacy Snapshot Ribbon with SegmentedBar & profile filter chips,
// compact 3-language attempt pills, pagination, Start dialog, and light/dark phone layouts.
import 'dart:io';

import 'package:basa_capstone/core/wiring/app_context.dart';
import 'package:basa_capstone/core/wiring/wire_shared.dart';
import 'package:basa_capstone/core/wiring/wire_tutor.dart';
import 'package:basa_capstone/ui/basa_scope.dart';
import 'package:basa_capstone/ui/common/screen_kit.dart';
import 'package:basa_capstone/ui/crla/crla_section_screen.dart';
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

Future<void> _show(
  WidgetTester tester,
  Size size, {
  Brightness brightness = Brightness.dark,
  Key? key,
}) async {
  await tester.binding.setSurfaceSize(size);
  await tester.pumpWidget(
    BasaScope(
      vms: _vms,
      child: MaterialApp(
        theme: basaThemeData(brightness),
        home: CrlaSectionScreen(key: key),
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
        final ctx = await AppContext.open(dataDir: Directory.systemTemp.createTempSync('basa_crla_section_ui_').path);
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
          'id': 2,
          'school_id': 1,
          'school_year': '2026-2027',
          'grade_level': '1',
          'section_name': 'Rosal',
          'adviser_name': 'Gemma T. Nacua',
        });
        await db.insert('sections', {
          'id': 1,
          'school_id': 1,
          'school_year': '2026-2027',
          'grade_level': '2',
          'section_name': 'Sampaguita',
          'adviser_name': 'Dennis V. Estrera',
        });
        // Older school year section to verify school-year switcher.
        await db.insert('sections', {
          'id': 4,
          'school_id': 1,
          'school_year': '2025-2026',
          'grade_level': '2',
          'section_name': 'Gumamela',
          'adviser_name': 'Noel D. Gica',
        });
        // Grade 5 must be excluded from CRLA Grades 1-3.
        await db.insert('sections', {
          'id': 3,
          'school_id': 1,
          'school_year': '2026-2027',
          'grade_level': '5',
          'section_name': 'Narra',
        });

        // Seed 17 learners in Sampaguita to verify pagination (default 15 per page).
        final roster = <(int, String, String, String)>[
          (1, 'Alvarez', 'Bea', 'F'),
          (2, 'Bautista', 'Marco', 'M'),
          (3, 'Cabahug', 'Liam', 'M'),
          (4, 'Daclan', 'Pauline', 'F'),
          (5, 'Estrera', 'Noah', 'M'),
          (6, 'Flores', 'Clara', 'F'),
          (7, 'Gica', 'Ethan', 'M'),
          (8, 'Hernandez', 'Mia', 'F'),
          (9, 'Ibarra', 'Lucas', 'M'),
          (10, 'Jimenez', 'Chloe', 'F'),
          (11, 'Lim', 'Owen', 'M'),
          (12, 'Mendoza', 'Sofia', 'F'),
          (13, 'Navarro', 'Kai', 'M'),
          (14, 'Ocampo', 'Nora', 'F'),
          (15, 'Perez', 'Leo', 'M'),
          (16, 'Reyes', 'Zoe', 'F'),
          (17, 'Santos', 'Ana', 'F'),
        ];
        for (final (id, last, first, sex) in roster) {
          await db.insert('students', {
            'id': id,
            'lrn': '1234567890${id.toString().padLeft(2, '0')}',
            'last_name': last,
            'first_name': first,
            'sex': sex,
            'school_id': 1,
          });
          await db.insert('enrollments', {
            'student_id': id,
            'section_id': 1,
            'school_year': '2026-2027',
            'status': 'active',
          });
        }

        // Alvarez, Bea has BOSY MT (Low Emerging) and MOSY Filipino (At Grade Level).
        // Bautista, Marco has BOSY English (Developing).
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
          'reading_profile': 'Low Emerging Reader',
        });
        await db.insert('crla_assessments', {
          'id': -2,
          'student_id': 1,
          'school_id': 1,
          'section_id': 1,
          'school_year': '2026-2027',
          'subject_variant': 'fil',
          'language': 'Tagalog',
          'round': 'mosy',
          'attempt_no': 1,
          'assessed_at': '2026-10-01T08:00:00Z',
          'reading_profile': 'Reading At Grade Level',
        });
        await db.insert('crla_assessments', {
          'id': -3,
          'student_id': 2,
          'school_id': 1,
          'section_id': 1,
          'school_year': '2026-2027',
          'subject_variant': 'eng',
          'language': 'English',
          'round': 'bosy',
          'attempt_no': 1,
          'assessed_at': '2026-07-02T08:00:00Z',
          'reading_profile': 'Developing Reader',
        });

        await seedOfflineOwner(
          db,
          userId: '00000000-0000-0000-0000-00000000ad21',
          email: 'tutor@test',
          role: 'tutor',
          schoolId: 1,
        );
        expect(await ctx.authVm.signInOffline(email: 'tutor@test', password: 'test-pw'), isNull);
      });

  testWidgets('desktop auto-selects latest-year Grade 1-3 section, switches sections, filters, paginates, and opens Start dialog',
      (tester) async {
    await seed(tester);
    await _show(tester, const Size(1280, 900));

    // Auto-opens directly into first Grade 1-3 section (G1 Rosal) with 1-click switcher to G2 Sampaguita; Grade 5 Narra excluded.
    expect(find.text('G1 Rosal'), findsOneWidget);
    expect(find.text('G2 Sampaguita'), findsOneWidget);
    expect(find.textContaining('Narra'), findsNothing);
    expect(find.text('Export to Excel'), findsOneWidget);

    // 1-click switch to G2 Sampaguita
    await tester.tap(find.text('G2 Sampaguita'));
    await _settle(tester);

    expect(find.text('2/17'), findsOneWidget);
    expect(find.byType(BasaDistributionSummaryCard), findsOneWidget);
    expect(find.text('MOTHER TONGUE · SINUGBUANONG BINISAYA'), findsOneWidget);
    expect(find.text('FILIPINO'), findsOneWidget);
    expect(find.text('ENGLISH'), findsOneWidget);
    expect(find.text('Alvarez, Bea'), findsOneWidget);
    expect(find.text('Low Emerging'), findsWidgets);
    expect(find.text('Showing 1–15 of 17 learners'), findsOneWidget);
    expect(find.text('Santos, Ana'), findsNothing); // on page 2

    // Go to page 2 -> shows Reyes, Zoe and Santos, Ana
    await tester.tap(find.text('Next'));
    await _settle(tester);
    expect(find.text('Showing 16–17 of 17 learners'), findsOneWidget);
    expect(find.text('Santos, Ana'), findsOneWidget);

    // Filter by Needs assessment -> 15 unassessed learners
    await tester.tap(find.text('Needs assessment'));
    await _settle(tester);
    expect(find.text('Cabahug, Liam'), findsOneWidget);
    expect(find.text('Alvarez, Bea'), findsNothing);

    // Filter by Emerging -> only Alvarez, Bea
    await tester.tap(find.text('Emerging'));
    await _settle(tester);
    expect(find.text('Alvarez, Bea'), findsOneWidget);
    expect(find.text('Bautista, Marco'), findsNothing);

    // Reset and tap "+ ENG" on Alvarez, Bea -> pre-fills Start dialog
    await tester.tap(find.text('Reset'));
    await _settle(tester);
    await tester.tap(find.text('ENG').first);
    await _settle(tester);
    expect(find.text('Start a CRLA attempt'), findsOneWidget);
    expect(find.text('TEST & LANGUAGE'), findsOneWidget);
    expect(find.text('ADMINISTRATION ROUND'), findsOneWidget);
    final engChip = tester.widget<ChoiceChip>(
      find.descendant(of: find.byType(AlertDialog), matching: find.widgetWithText(ChoiceChip, 'English')),
    );
    expect(engChip.selected, isTrue);
    await tester.tap(find.text('Cancel'));
    await _settle(tester);

    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('phone layout renders scoreboard, pagination, and start dialog without overflow in light and dark modes',
      (tester) async {
    await seed(tester);
    for (final b in [Brightness.light, Brightness.dark]) {
      await _show(tester, const Size(400, 860), brightness: b, key: ValueKey('crla-$b'));
      await tester.tap(find.text('G2 Sampaguita'));
      await _settle(tester);

      expect(find.text('Alvarez, Bea'), findsOneWidget);
      await tester.tap(find.text('Start an attempt'));
      await _settle(tester);
      expect(find.text('Start a CRLA attempt'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await _settle(tester);

      expect(tester.takeException(), isNull);
    }
    await tester.binding.setSurfaceSize(null);
  });
}
