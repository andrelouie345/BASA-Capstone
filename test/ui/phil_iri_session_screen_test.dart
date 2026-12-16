// test/ui/phil_iri_session_screen_test.dart
// Verifies the redesigned PhilIriSessionScreen (Screen 2 of the Phil-IRI flow):
// - Restored learner & section context header (Name, LRN, Section, Round, Date)
// - Contextual lifecycle actions (+ Add passage reading / Complete / Reopen hidden when finalized)
// - Full-width 4-tile Session Summary Strip
// - Expanded Passage Reading Cards with WPM/accuracy, miscues, comprehension, timing,
//   semantic Reading Level badge, and Open reading action on desktop & phone in light/dark mode.
import 'dart:io';

import 'package:basa_capstone/core/models/phil_iri_assessment.dart';
import 'package:basa_capstone/core/models/phil_iri_miscue.dart';
import 'package:basa_capstone/core/models/phil_iri_reading.dart';
import 'package:basa_capstone/core/wiring/app_context.dart';
import 'package:basa_capstone/core/wiring/wire_shared.dart';
import 'package:basa_capstone/core/wiring/wire_tutor.dart';
import 'package:basa_capstone/ui/basa_scope.dart';
import 'package:basa_capstone/ui/phil_iri/session_screen.dart';
import 'package:basa_capstone/ui/theme/basa_theme.dart';
import 'package:basa_capstone/viewmodels/app_viewmodels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers/offline_owner.dart';

late AppViewModels _vms;
late int _openSessionId;
late int _finalizedSessionId;

Future<void> _waitUntil(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 150 && !done(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _show(WidgetTester tester, int assessmentId, Size size, {Brightness brightness = Brightness.light}) async {
  await tester.binding.setSurfaceSize(size);
  await tester.pumpWidget(
    BasaScope(
      vms: _vms,
      child: MaterialApp(
        theme: basaThemeData(brightness),
        home: PhilIriSessionScreen(assessmentId: assessmentId),
      ),
    ),
  );
  await _waitUntil(tester, () => find.text('Passage Readings (1)').evaluate().isNotEmpty);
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
      dataDir: Directory.systemTemp.createTempSync('basa_phil_iri_session_ui_').path,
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
      'id': 2,
      'school_id': 1,
      'school_year': '2026-2027',
      'grade_level': '4',
      'section_name': 'Ilang-Ilang',
    });
    await db.insert('students', {
      'id': 1,
      'lrn': '300000000001',
      'last_name': 'Abad',
      'first_name': 'Sofia',
      'sex': 'F',
      'school_id': 1,
    });
    await db.insert('enrollments', {
      'student_id': 1,
      'section_id': 2,
      'school_year': '2026-2027',
      'status': 'active',
    });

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
      'set_code': 'A',
      'title': 'Get Up, Jacky!',
      'body': body,
      'word_count': 40,
      'is_active': 1,
    });
    await db.insert('phil_iri_passages', {
      'id': 2,
      'collection_id': 1,
      'language': 'English',
      'level': 4,
      'test_type': 'mosy',
      'set_code': 'B',
      'title': 'Anansi\'s Web',
      'body': List.generate(40, (i) => 'story$i').join(' '),
      'word_count': 40,
      'is_active': 1,
    });
    for (final pid in [1, 2]) {
      for (var q = 1; q <= 4; q++) {
        await db.insert('phil_iri_questions', {
          'id': pid * 10 + q,
          'passage_id': pid,
          'question_no': q,
          'question_type': 'L',
          'prompt': 'Question $q?',
          'choices': '["Yes","No","Maybe"]',
          'answer_key': 'a',
        });
      }
    }

    await seedOfflineOwner(
      db,
      userId: '00000000-0000-0000-0000-00000000ad12',
      email: 'coord@test',
      role: 'coordinator',
      schoolId: 1,
    );
    expect(await _vms.auth.signInOffline(email: 'coord@test', password: 'test-pw'), isNull);

    // 1. Open session (inProgress) with a timed reading + 1 miscue + 4/4 comprehension.
    final openA = await _vms.philIri.startSession(
      studentId: 1,
      sectionId: 2,
      schoolYear: '2026-2027',
      round: PhilIriRound.bosy,
    );
    _openSessionId = openA.id!;
    final r1 = await _vms.philIri.startReading(
      assessmentId: _openSessionId,
      passageId: 1,
      method: PhilIriReadingMethod.wholeText,
    );
    await _vms.philIri.saveTiming(r1.id!, readingSeconds: 20);
    await _vms.philIri.markMiscue(
      readingId: r1.id!,
      wordIndex: 2,
      type: PhilIriMiscueType.mispronunciation,
    );
    for (var q = 1; q <= 4; q++) {
      await _vms.philIri.answer(readingId: r1.id!, questionId: 10 + q, chosen: 'a');
    }

    // 2. Finalized session (MOSY #1) to verify locked state hides add/complete buttons.
    final finA = await _vms.philIri.startSession(
      studentId: 1,
      sectionId: 2,
      schoolYear: '2026-2027',
      round: PhilIriRound.mosy1,
    );
    _finalizedSessionId = finA.id!;
    final r2 = await _vms.philIri.startReading(
      assessmentId: _finalizedSessionId,
      passageId: 2,
      method: PhilIriReadingMethod.wholeText,
    );
    await _vms.philIri.saveTiming(r2.id!, readingSeconds: 25);
    for (var q = 1; q <= 4; q++) {
      await _vms.philIri.answer(readingId: r2.id!, questionId: 20 + q, chosen: 'a');
    }
    await _vms.philIri.complete(_finalizedSessionId);
    await db.update(
      'phil_iri_assessments',
      {'status': 'finalized', 'finalized_at': '2026-10-15T00:00:00Z', 'thresholds_snapshot': '{}'},
      where: 'id = ?',
      whereArgs: [_finalizedSessionId],
    );
  });

  testWidgets('open session shows learner context, 4-tile summary strip, expanded reading metrics, and add/complete actions',
      (tester) async {
    await seed(tester);
    await _show(tester, _openSessionId, const Size(1280, 900));

    // Context header.
    expect(find.text('Abad, Sofia'), findsOneWidget);
    expect(find.textContaining('LRN 300000000001'), findsOneWidget);
    expect(find.textContaining('Grade 4 · Ilang-Ilang'), findsOneWidget);
    expect(find.textContaining('NIGHT CITY ELEMENTARY SCHOOL'), findsOneWidget);
    expect(find.text('Add passage reading'), findsOneWidget);
    expect(find.text('Complete'), findsOneWidget);

    // 4-tile summary strip.
    expect(find.text('Assessment Round & Date'), findsOneWidget);
    expect(find.text('Overall Reading Profile'), findsOneWidget);
    expect(find.text('Readings Completed'), findsOneWidget);
    expect(find.text('Session State'), findsOneWidget);
    expect(find.text('1 / 1 timed'), findsOneWidget);

    // Expanded reading card with real metrics.
    expect(find.text('Get Up, Jacky!'), findsOneWidget);
    expect(find.textContaining('Grade 4 · Set A · 40 words'), findsOneWidget);
    expect(find.text('1 miscue'), findsOneWidget);
    expect(find.text('4/4 · 100%'), findsOneWidget);
    expect(find.text('00:20'), findsOneWidget);
    expect(find.text('Independent'), findsWidgets);
    expect(find.text('Open reading'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('finalized session hides Add/Complete actions and renders cleanly on phone dark mode', (tester) async {
    await seed(tester);
    await _show(tester, _finalizedSessionId, const Size(400, 860), brightness: Brightness.dark);

    expect(find.text('Abad, Sofia'), findsOneWidget);
    expect(find.text('Finalized'), findsOneWidget);
    expect(find.text('Finalized · Locked'), findsOneWidget);
    expect(find.text('Add passage reading'), findsNothing);
    expect(find.text('Complete'), findsNothing);
    expect(find.text('Reopen'), findsNothing);
    expect(find.text('Anansi\'s Web'), findsOneWidget);
    expect(find.text('Open reading'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
