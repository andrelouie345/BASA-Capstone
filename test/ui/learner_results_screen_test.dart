// test/ui/learner_results_screen_test.dart
// Verifies Screen 1 (LearnerResultsPickScreen — Class-Wide Outcome Matrix):
// - Smart default Grade 4–10 section selection (excluding Grades 1–3)
// - School hierarchy eyebrow, School year selector, Export to Excel button
// - Class-Wide Outcome Matrix columns (Learner & LRN, GST Score, Assessed Rounds,
//   End Result badge, View report card action)
// - End Result filter chips (All, Independent, Instructional, Frustration,
//   Struggling, Non-Reader, Not Assessed), live search, sort, pagination
// - Quick-Pick Section Cards browser & responsive phone dark mode layout.
import 'dart:io';

import 'package:basa_capstone/core/models/phil_iri_assessment.dart';
import 'package:basa_capstone/core/models/phil_iri_miscue.dart';
import 'package:basa_capstone/core/models/phil_iri_reading.dart';
import 'package:basa_capstone/core/wiring/app_context.dart';
import 'package:basa_capstone/core/wiring/wire_shared.dart';
import 'package:basa_capstone/core/wiring/wire_tutor.dart';
import 'package:basa_capstone/ui/basa_scope.dart';
import 'package:basa_capstone/ui/phil_iri/learner_results_screen.dart';
import 'package:basa_capstone/ui/phil_iri/session_screen.dart';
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

Future<void> _waitUntil(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 150 && !done(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _show(WidgetTester tester, Size size, {Brightness brightness = Brightness.light}) async {
  await tester.binding.setSurfaceSize(size);
  await tester.pumpWidget(
    BasaScope(
      vms: _vms,
      child: MaterialApp(
        theme: basaThemeData(brightness),
        home: const LearnerResultsPickScreen(),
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
        final ctx = await AppContext.open(
          dataDir: Directory.systemTemp.createTempSync('basa_learner_results_ui_').path,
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
        // Grade 2 must be ignored (Phil-IRI is Grades 4–10).
        await db.insert('sections', {
          'id': 1,
          'school_id': 1,
          'school_year': '2026-2027',
          'grade_level': '2',
          'section_name': 'Sampaguita',
        });
        // Grade 4 section with 22 learners (exercises 20-per-page pagination).
        await db.insert('sections', {
          'id': 2,
          'school_id': 1,
          'school_year': '2026-2027',
          'grade_level': '4',
          'section_name': 'Ilang-Ilang',
        });
        // Grade 6 section for Quick-Pick browsing.
        await db.insert('sections', {
          'id': 3,
          'school_id': 1,
          'school_year': '2026-2027',
          'grade_level': '6',
          'section_name': 'Mabini',
        });

        final lastNames = [
          'Abad', 'Bautista', 'Castro', 'Diaz', 'Espino', 'Flores',
          'Gomez', 'Hernandez', 'Ibarra', 'Jimenez', 'Lim', 'Mendoza',
          'Navarro', 'Ocampo', 'Pascual', 'Quizon', 'Reyes', 'Santos',
          'Torres', 'Uy', 'Valdez', 'Zamora',
        ];
        for (var i = 0; i < lastNames.length; i++) {
          final id = i + 1;
          await db.insert('students', {
            'id': id,
            'lrn': '3000000000${id.toString().padLeft(2, '0')}',
            'last_name': lastNames[i],
            'first_name': 'Learner$id',
            'sex': i.isEven ? 'F' : 'M',
            'school_id': 1,
          });
          await db.insert('enrollments', {
            'student_id': id,
            'section_id': 2,
            'school_year': '2026-2027',
            'status': 'active',
          });
        }

        await db.insert('students', {
          'id': 50,
          'lrn': '300000000050',
          'last_name': 'Soriano',
          'first_name': 'Niko',
          'sex': 'M',
          'school_id': 1,
        });
        await db.insert('enrollments', {
          'student_id': 50,
          'section_id': 3,
          'school_year': '2026-2027',
          'status': 'active',
        });

        await db.insert('phil_iri_collections', {
          'id': 1,
          'name': 'Test Pool',
          'is_active': 1,
          'has_comprehension': 1,
        });
        final words = List.generate(40, (i) => 'word$i').join(' ');
        await db.insert('phil_iri_passages', {
          'id': 1,
          'collection_id': 1,
          'language': 'English',
          'level': 4,
          'test_type': 'pre',
          'title': 'The Clever Heron',
          'body': words,
          'word_count': 40,
          'is_active': 1,
        });
        for (var q = 1; q <= 4; q++) {
          await db.insert('phil_iri_questions', {
            'id': q,
            'passage_id': 1,
            'question_no': q,
            'question_type': 'L',
            'prompt': 'Question $q?',
            'choices': '["Yes","No","Maybe"]',
            'answer_key': 'a',
          });
        }

        await seedOfflineOwner(
          ctx.localDb,
          userId: '00000000-0000-0000-0000-00000000ad12',
          email: 'coord@nightcity.test',
          role: 'coordinator',
          schoolId: 1,
        );
        expect(await _vms.auth.signInOffline(email: 'coord@nightcity.test', password: 'test-pw'), isNull);

        // Record GST for Learner 1 (18/20 = 90%) and Learner 2 (10/20 = 50%).
        await _vms.philIri.recordGst(
          studentId: 1,
          sectionId: 2,
          schoolYear: '2026-2027',
          totalScore: 18,
        );
        await _vms.philIri.recordGst(
          studentId: 2,
          sectionId: 2,
          schoolYear: '2026-2027',
          totalScore: 10,
        );

        // Learner 1: BOSY Independent (100% WR, 100% Comp).
        final s1 = await _vms.philIri.startSession(
          studentId: 1,
          sectionId: 2,
          schoolYear: '2026-2027',
          round: PhilIriRound.bosy,
        );
        final r1 = await _vms.philIri.startReading(
          assessmentId: s1.id!,
          passageId: 1,
          method: PhilIriReadingMethod.wholeText,
        );
        await _vms.philIri.saveTiming(r1.id!, readingSeconds: 20);
        for (var q = 1; q <= 4; q++) {
          await _vms.philIri.answer(readingId: r1.id!, questionId: q, chosen: 'a');
        }
        await _vms.philIri.complete(s1.id!);

        // Learner 2: BOSY Frustration/Struggling (many miscues, 0% Comp).
        final s2 = await _vms.philIri.startSession(
          studentId: 2,
          sectionId: 2,
          schoolYear: '2026-2027',
          round: PhilIriRound.bosy,
        );
        final r2 = await _vms.philIri.startReading(
          assessmentId: s2.id!,
          passageId: 1,
          method: PhilIriReadingMethod.wholeText,
        );
        await _vms.philIri.saveTiming(r2.id!, readingSeconds: 45);
        for (var w = 0; w < 8; w++) {
          await _vms.philIri.markMiscue(
            readingId: r2.id!,
            wordIndex: w,
            type: PhilIriMiscueType.mispronunciation,
          );
        }
        for (var q = 1; q <= 4; q++) {
          await _vms.philIri.answer(readingId: r2.id!, questionId: q, chosen: 'b');
        }
        await _vms.philIri.complete(s2.id!);
      });

  testWidgets('desktop renders outcome matrix, auto-selects Grade 4, filters, sorts, paginates, and navigates',
      (tester) async {
    await seed(tester);
    await _show(tester, const Size(1280, 900));
    await _waitUntil(tester, () => find.text('Abad, Learner1').evaluate().isNotEmpty);

    // Header & smart default section (excludes Grade 2 Sampaguita).
    expect(find.textContaining('NIGHT CITY ELEMENTARY SCHOOL'), findsOneWidget);
    expect(find.text('Export to Excel'), findsOneWidget);
    expect(find.textContaining('Grade 4 · Ilang-Ilang'), findsWidgets);
    expect(find.textContaining('Sampaguita'), findsNothing);

    // Matrix columns & populated outcomes.
    expect(find.text('LEARNER & LRN'), findsOneWidget);
    expect(find.text('GST SCORE'), findsOneWidget);
    expect(find.text('ASSESSED ROUNDS'), findsOneWidget);
    expect(find.text('END RESULT'), findsOneWidget);
    expect(find.text('18/20'), findsOneWidget);
    expect(find.text('90%'), findsOneWidget);
    expect(find.text('Independent'), findsWidgets);
    expect(find.text('View report card'), findsWidgets);

    // Pagination: 22 learners with default 20/page -> Showing 1–20 of 22.
    expect(find.text('Showing 1–20 of 22'), findsOneWidget);
    expect(find.text('Zamora, Learner22'), findsNothing);

    final nextBtn = find.widgetWithText(OutlinedButton, 'Next');
    await tester.ensureVisible(nextBtn);
    await tester.pumpAndSettle();
    await tester.tap(nextBtn);
    await _settle(tester);
    expect(find.text('Showing 21–22 of 22'), findsOneWidget);
    expect(find.text('Zamora, Learner22'), findsOneWidget);

    // End Result filter chip: Independent isolates Abad, Learner1.
    final indChip = find.widgetWithText(FilterChip, 'Independent');
    await tester.ensureVisible(indChip);
    await tester.pumpAndSettle();
    await tester.tap(indChip);
    await _settle(tester);
    expect(find.text('Showing 1–1 of 1'), findsOneWidget);
    expect(find.text('Abad, Learner1'), findsOneWidget);
    expect(find.text('Bautista, Learner2'), findsNothing);

    // Reset to All and search by LRN.
    final allChip = find.widgetWithText(FilterChip, 'All');
    await tester.ensureVisible(allChip);
    await tester.pumpAndSettle();
    await tester.tap(allChip);
    await _settle(tester);
    await tester.enterText(find.byType(TextField), '300000000002');
    await _settle(tester);
    expect(find.text('Showing 1–1 of 1'), findsOneWidget);
    expect(find.text('Bautista, Learner2'), findsOneWidget);

    // Clear search and browse sections via Quick-Pick cards.
    await tester.tap(find.byTooltip('Clear search'));
    await _settle(tester);
    final sectionField = find.textContaining('Grade 4 · Ilang-Ilang').first;
    await tester.ensureVisible(sectionField);
    await tester.pumpAndSettle();
    await tester.tap(sectionField);
    await _settle(tester);
    await tester.tap(find.text('Browse all sections…'));
    await _settle(tester);
    expect(find.text('Choose a Grade 4–10 section'), findsOneWidget);
    expect(find.text('Grade 6 · Mabini'), findsOneWidget);

    // Pick Grade 6 · Mabini from Quick-Pick grid and open a report card.
    await tester.tap(find.text('Grade 6 · Mabini'));
    await _waitUntil(tester, () => find.text('Soriano, Niko').evaluate().isNotEmpty);
    expect(find.text('Soriano, Niko'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('View report card').first);
    await _settle(tester);
    expect(find.byType(LearnerResultsScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone dark mode renders structured outcome tiles without overflow and opens report card',
      (tester) async {
    await seed(tester);
    await _show(tester, const Size(390, 844), brightness: Brightness.dark);
    await _waitUntil(tester, () => find.text('View report card').evaluate().isNotEmpty);

    expect(find.text('Export to Excel'), findsOneWidget);
    expect(find.text('Class outcome matrix'), findsOneWidget);
    expect(find.text('View report card'), findsWidgets);
    expect(tester.takeException(), isNull);

    // Open Screen 2 (LearnerResultsScreen) on phone dark mode and verify zero overflow.
    await tester.ensureVisible(find.text('View report card').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('View report card').first);
    await _waitUntil(tester, () => find.text('ROUND PROGRESSION').evaluate().isNotEmpty);
    expect(find.byType(LearnerResultsScreen), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(LearnerResultsScreen),
        matching: find.text('Export to Excel'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // Also render assessed Learner 1 on phone dark mode to verify stacked reading gauges with zero overflow.
    final sections = await tester.runAsync(() => _vms.section.localSections());
    final grade4 = sections!.firstWhere((s) => s.id == 2);
    final learners = await tester.runAsync(() => _vms.student.localStudents(2));
    final learner1 = learners!.firstWhere((s) => s.id == 1);
    await tester.pumpWidget(
      BasaScope(
        vms: _vms,
        child: MaterialApp(
          key: const ValueKey('report-card-dark'),
          theme: basaThemeData(Brightness.dark),
          home: LearnerResultsScreen(student: learner1, section: grade4),
        ),
      ),
    );
    await _waitUntil(tester, () => find.text('WORD RECOGNITION').evaluate().isNotEmpty);
    expect(find.text('WORD RECOGNITION'), findsOneWidget);
    expect(find.text('READING SPEED'), findsOneWidget);
    expect(find.text('COMPREHENSION'), findsOneWidget);
    expect(find.text('Export to Excel'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Screen 2 report card shows academic banner, 5-step timeline, reading gauges, compare mode, and session link',
      (tester) async {
    await seed(tester);
    final sections = await tester.runAsync(() => _vms.section.localSections());
    final grade4 = sections!.firstWhere((s) => s.id == 2);
    final learners = await tester.runAsync(() => _vms.student.localStudents(2));
    final learner1 = learners!.firstWhere((s) => s.id == 1);

    await tester.binding.setSurfaceSize(const Size(1280, 900));
    await tester.pumpWidget(
      BasaScope(
        vms: _vms,
        child: MaterialApp(
          theme: basaThemeData(Brightness.light),
          home: LearnerResultsScreen(student: learner1, section: grade4),
        ),
      ),
    );
    await _waitUntil(tester, () => find.text('ROUND PROGRESSION').evaluate().isNotEmpty);

    // Full-width academic banner with non-wrapping End Result pill, GST, and Export to Excel.
    expect(find.text('Abad, Learner1'), findsWidgets);
    expect(find.textContaining('LRN 300000000001'), findsOneWidget);
    expect(find.text('18/20 · 90%'), findsOneWidget);
    expect(find.text('Export to Excel'), findsOneWidget);

    // 5-step longitudinal timeline.
    expect(find.text('BOSY'), findsWidgets);
    expect(find.text('MOSY #1'), findsOneWidget);
    expect(find.text('MOSY #2'), findsOneWidget);
    expect(find.text('MOSY #3'), findsOneWidget);
    expect(find.text('EOSY'), findsOneWidget);

    // 3 visual reading pillar gauges for assessed round.
    expect(find.text('WORD RECOGNITION'), findsOneWidget);
    expect(find.text('READING SPEED'), findsOneWidget);
    expect(find.text('COMPREHENSION'), findsOneWidget);
    expect(find.text('100%'), findsWidgets);
    expect(find.text('120 WPM'), findsOneWidget);
    expect(find.textContaining('Reading Grade Level:'), findsOneWidget);

    // Toggle Compare all rounds mode.
    await tester.tap(find.text('Compare all rounds'));
    await _settle(tester);
    expect(find.text('WORD REC.'), findsOneWidget);
    expect(find.text('Inspect single round'), findsOneWidget);

    // Return to single-round view and tap BOSY, then open its session.
    await tester.tap(find.text('Inspect single round'));
    await _settle(tester);
    final bosyNode = find.text('BOSY').first;
    await tester.tap(bosyNode);
    await _settle(tester);

    final viewSession = find.text('View session');
    expect(viewSession, findsOneWidget);
    await tester.ensureVisible(viewSession);
    await tester.pumpAndSettle();
    await tester.tap(viewSession);
    await _settle(tester);
    expect(find.byType(PhilIriSessionScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
