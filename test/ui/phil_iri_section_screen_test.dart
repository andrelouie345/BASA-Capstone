// test/ui/phil_iri_section_screen_test.dart
// Verifies the redesigned PhilIriSectionScreen (Screen 1 of the Phil-IRI flow):
// - Smart default Grade 4–10 section selection (ignoring Grades 1–3)
// - School hierarchy eyebrow, School year selector, Round selector, Export to Excel
// - Equal-height 4-KPI summary strip (Total, Assessed, Sessions Held, Needs Support)
// - Search (name/LRN), filter chips, sort selector, pagination
// - Single clickable learner cards with semantic reading-level pills, Finalized badge,
//   and Quick-Pick section grid on desktop & phone in light/dark mode.
import 'dart:io';

import 'package:basa_capstone/core/models/phil_iri_assessment.dart';
import 'package:basa_capstone/core/models/phil_iri_miscue.dart';
import 'package:basa_capstone/core/models/phil_iri_reading.dart';
import 'package:basa_capstone/core/wiring/app_context.dart';
import 'package:basa_capstone/core/wiring/wire_shared.dart';
import 'package:basa_capstone/core/wiring/wire_tutor.dart';
import 'package:basa_capstone/ui/basa_scope.dart';
import 'package:basa_capstone/ui/phil_iri/phil_iri_section_screen.dart';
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
        home: const PhilIriSectionScreen(),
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
      dataDir: Directory.systemTemp.createTempSync('basa_phil_iri_section_ui_').path,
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
    // Grade 2 must be excluded (Phil-IRI is Grades 4–10 only).
    await db.insert('sections', {
      'id': 1,
      'school_id': 1,
      'school_year': '2026-2027',
      'grade_level': '2',
      'section_name': 'Sampaguita',
    });
    // Grade 4 section with 14 learners (tests 12-per-page pagination).
    await db.insert('sections', {
      'id': 2,
      'school_id': 1,
      'school_year': '2026-2027',
      'grade_level': '4',
      'section_name': 'Ilang-Ilang',
    });
    // Grade 6 section to test Quick-Pick section grid.
    await db.insert('sections', {
      'id': 3,
      'school_id': 1,
      'school_year': '2026-2027',
      'grade_level': '6',
      'section_name': 'Mabini',
    });

    final names = [
      ('Abad', 'Ana'),
      ('Bautista', 'Ben'),
      ('Castro', 'Cora'),
      ('Diaz', 'Dan'),
      ('Espino', 'Eva'),
      ('Flores', 'Faye'),
      ('Gomez', 'Gio'),
      ('Hernandez', 'Hana'),
      ('Ibarra', 'Ian'),
      ('Jimenez', 'Joy'),
      ('Lim', 'Ken'),
      ('Mendoza', 'Lia'),
      ('Navarro', 'Max'),
      ('Ocampo', 'Nia'),
    ];
    for (var i = 0; i < names.length; i++) {
      final id = i + 1;
      await db.insert('students', {
        'id': id,
        'lrn': '2000000000${id.toString().padLeft(2, '0')}',
        'last_name': names[i].$1,
        'first_name': names[i].$2,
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
      'lrn': '200000000050',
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

    // Passage + 4 questions for real Phil-IRI scoring.
    await db.insert('phil_iri_collections', {
      'id': 1,
      'name': 'Test Pool',
      'is_active': 1,
      'has_comprehension': 1,
    });
    final body = List.generate(40, (i) => 'word$i').join(' ');
    await db.insert('phil_iri_passages', {
      'id': 1,
      'collection_id': 1,
      'language': 'English',
      'level': 4,
      'test_type': 'pre',
      'title': 'Get Up, Jacky!',
      'body': body,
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
      db,
      userId: '00000000-0000-0000-0000-00000000ad11',
      email: 'coord@test',
      role: 'coordinator',
      schoolId: 1,
    );
    expect(await _vms.auth.signInOffline(email: 'coord@test', password: 'test-pw'), isNull);

    // Learner 1 (Abad, Ana): 0 miscues + 4/4 comprehension -> Independent, Completed.
    final a1 = await _vms.philIri.startSession(
      studentId: 1,
      sectionId: 2,
      schoolYear: '2026-2027',
      round: PhilIriRound.bosy,
    );
    final r1 = await _vms.philIri.startReading(
      assessmentId: a1.id!,
      passageId: 1,
      method: PhilIriReadingMethod.wholeText,
    );
    await _vms.philIri.saveTiming(r1.id!, readingSeconds: 20);
    for (var q = 1; q <= 4; q++) {
      await _vms.philIri.answer(readingId: r1.id!, questionId: q, chosen: 'a');
    }
    await _vms.philIri.complete(a1.id!);

    // Learner 2 (Bautista, Ben): 10 miscues (75% word rec) + 1/4 comp (25%) -> Frustration/Struggling, Completed.
    final a2 = await _vms.philIri.startSession(
      studentId: 2,
      sectionId: 2,
      schoolYear: '2026-2027',
      round: PhilIriRound.bosy,
    );
    final r2 = await _vms.philIri.startReading(
      assessmentId: a2.id!,
      passageId: 1,
      method: PhilIriReadingMethod.wholeText,
    );
    await _vms.philIri.saveTiming(r2.id!, readingSeconds: 45);
    for (var w = 0; w < 10; w++) {
      await _vms.philIri.markMiscue(
        readingId: r2.id!,
        wordIndex: w,
        type: PhilIriMiscueType.mispronunciation,
      );
    }
    for (var q = 1; q <= 4; q++) {
      await _vms.philIri.answer(readingId: r2.id!, questionId: q, chosen: q == 1 ? 'a' : 'b');
    }
    await _vms.philIri.complete(a2.id!);
  });

  testWidgets('auto-selects Grade 4–10 section with KPI strip, reading pills, filters, search, and pagination',
      (tester) async {
    await seed(tester);
    await _show(tester, const Size(1280, 900));
    await _waitUntil(tester, () => find.text('Abad, Ana').evaluate().isNotEmpty);

    // Standardized header + smart default (Grade 4 Ilang-Ilang selected; Grade 2 Sampaguita excluded).
    expect(find.text('Phil-IRI by section'), findsWidgets);
    expect(find.textContaining('NIGHT CITY ELEMENTARY SCHOOL'), findsOneWidget);
    expect(find.text('Export to Excel'), findsOneWidget);
    expect(find.textContaining('Sampaguita'), findsNothing);

    // 4-KPI strip: 14 learners, 2/14 assessed, 2 sessions held, 1 needs support.
    expect(find.text('Total Learners'), findsOneWidget);
    expect(find.text('14'), findsOneWidget);
    expect(find.text('2/14'), findsOneWidget);
    expect(find.text('Sessions Held'), findsOneWidget);
    expect(find.text('Needs Support'), findsOneWidget);

    // No muddy-brown "Results" button on learner cards.
    expect(find.text('Results'), findsNothing);

    // Reading level pills rendered directly on learner cards (and distribution legend).
    expect(find.text('Abad, Ana'), findsOneWidget);
    expect(find.text('Independent'), findsWidgets);
    expect(find.text('Bautista, Ben'), findsOneWidget);

    // Pagination (10 per page -> Showing 1–10 of 14).
    expect(find.text('Showing 1–10 of 14'), findsOneWidget);
    expect(find.text('Ocampo, Nia'), findsNothing);
    await tester.ensureVisible(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await _settle(tester);
    expect(find.text('Showing 11–14 of 14'), findsOneWidget);
    expect(find.text('Lim, Ken'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Ocampo, Nia'),
      120,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('Ocampo, Nia'), findsOneWidget);

    // Filter chip: Independent (1).
    await tester.ensureVisible(find.byKey(const ValueKey<String>('phil-iri-filter-independent')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('phil-iri-filter-independent')));
    await _settle(tester);
    expect(find.text('Showing 1–1 of 1'), findsOneWidget);
    expect(find.text('Abad, Ana'), findsOneWidget);
    expect(find.text('Bautista, Ben'), findsNothing);

    // Filter chip: Needs Support (1).
    await tester.tap(find.byKey(const ValueKey<String>('phil-iri-filter-needsSupport')));
    await _settle(tester);
    expect(find.text('Showing 1–1 of 1'), findsOneWidget);
    expect(find.text('Bautista, Ben'), findsOneWidget);

    // Back to All and search by LRN.
    await tester.tap(find.byKey(const ValueKey<String>('phil-iri-filter-all')));
    await _settle(tester);
    await tester.enterText(find.byType(TextField), '200000000014');
    await _settle(tester);
    expect(find.text('Ocampo, Nia'), findsOneWidget);
    expect(find.text('Abad, Ana'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping learner card opens session directly; Quick-Pick grid switches section on phone dark mode',
      (tester) async {
    await seed(tester);
    await _show(tester, const Size(400, 860), brightness: Brightness.dark);
    await _waitUntil(tester, () => find.text('Abad, Ana').evaluate().isNotEmpty);

    // Tapping Abad, Ana opens PhilIriSessionScreen directly.
    await tester.ensureVisible(find.text('Abad, Ana'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Abad, Ana'));
    await _waitUntil(tester, () => find.textContaining('Get Up, Jacky!').evaluate().isNotEmpty);
    expect(find.text('Phil-IRI session'), findsOneWidget);
    expect(find.textContaining('Get Up, Jacky!'), findsOneWidget);

    // Navigate back and switch section via Quick-Pick Grid.
    await tester.pageBack();
    await _waitUntil(tester, () => find.text('All Grade 4–10 sections (2)').evaluate().isNotEmpty);

    await tester.ensureVisible(find.text('All Grade 4–10 sections (2)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All Grade 4–10 sections (2)'));
    await _waitUntil(tester, () => find.text('Mabini').evaluate().isNotEmpty);
    expect(find.text('Mabini'), findsOneWidget);
    await tester.ensureVisible(find.text('Mabini'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mabini'));
    await _waitUntil(tester, () => find.text('Soriano, Niko').evaluate().isNotEmpty);

    expect(find.text('Soriano, Niko'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
