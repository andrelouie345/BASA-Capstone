// The Phil-IRI reading screen given from the device (spec
// docs/superpowers/specs/2026-11-28-digitized-assessment-screens-design.md):
// the miscue drawer (tap a word; tapping outside saves nothing) and the
// reading timer.
import 'dart:io';

import 'package:basa_capstone/core/models/phil_iri_assessment.dart' show PhilIriRound;
import 'package:basa_capstone/core/models/phil_iri_reading.dart' show PhilIriReadingMethod;
import 'package:basa_capstone/core/models/phil_iri_miscue.dart';
import 'package:basa_capstone/core/wiring/app_context.dart';
import 'package:basa_capstone/core/wiring/wire_shared.dart';
import 'package:basa_capstone/core/wiring/wire_tutor.dart';
import 'package:basa_capstone/ui/basa_scope.dart';
import 'package:basa_capstone/ui/phil_iri/reading_screen.dart';
import 'package:basa_capstone/ui/common/screen_kit.dart' show LoadingNote;
import 'package:basa_capstone/ui/theme/basa_theme.dart';
import 'package:basa_capstone/viewmodels/app_viewmodels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers/offline_owner.dart';

const _year = '2026-2027';
const _passage = 'The boat drifted slowly toward the shore while the fishermen pulled their nets';

late AppContext _ctx;
late TutorVms _t;
late AppViewModels _vms;
var _nextStudent = 900;

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// A new learner's BOSY session with an untimed reading of the passage.
Future<({int session, int reading})> _reading({PhilIriReadingMethod method = PhilIriReadingMethod.wholeText}) async {
  final student = _nextStudent++;
  await _ctx.localDb.insert('students', {'id': student, 'lrn': '77777777$student', 'last_name': 'CRUZ', 'first_name': 'Ana', 'school_id': 1});
  await _ctx.localDb.insert('enrollments', {'student_id': student, 'section_id': 93, 'school_year': _year, 'status': 'active'});
  final s = await _t.philIriVm.startSession(studentId: student, sectionId: 93, schoolYear: _year, round: PhilIriRound.bosy);
  final r = await _t.philIriVm.startReading(assessmentId: s.id!, passageId: 601, method: method);
  return (session: s.id!, reading: r.id!);
}

Future<void> _open(WidgetTester tester, ({int session, int reading}) r) async {
  await tester.binding.setSurfaceSize(const Size(400, 860));
  await tester.pumpWidget(BasaScope(
    vms: _vms,
    child: MaterialApp(
      theme: basaThemeData(Brightness.light),
      home: PhilIriReadingScreen(assessmentId: r.session, readingId: r.reading),
    ),
  ));
  await _settle(tester);
}

Future<void> _tapWord(WidgetTester tester, String word) async {
  final w = find.text(word).first;
  await tester.ensureVisible(w);
  await tester.pump();
  await tester.tap(w);
  await _settle(tester);
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    _ctx = await AppContext.open(dataDir: Directory.systemTemp.createTempSync('basa_pi_reading_ui_').path);
    final s = wireShared(_ctx);
    _t = wireTutor(_ctx, s);
    _vms = appViewModels(_ctx, s, _t);
    final db = _ctx.localDb;
    await db.insert('schools', {'id': 1, 'school_id': 'ZZRUI', 'school_name': 'ZZ reading UI'});
    await seedOfflineOwner(db, userId: '00000000-0000-0000-0000-0000000000r1', email: 'rui@test', role: 'coordinator', schoolId: 1);
    await db.insert('sections', {'id': 93, 'school_id': 1, 'school_year': _year, 'grade_level': '7', 'section_name': 'S93'});
    await db.insert('phil_iri_collections', {'id': 1, 'name': 'Graded UI', 'is_grade_leveled': 1, 'has_comprehension': 1});
    await db.insert('phil_iri_passages', {
      'id': 601, 'collection_id': 1, 'level': 7, 'title': 'The boat', 'body': _passage,
      'word_count': _passage.split(' ').length, 'is_active': 1,
    });
    expect(await _ctx.authVm.signInOffline(email: 'rui@test', password: 'test-pw'), isNull);
  });

  group('miscue drawer', () {
    testWidgets('outside tap on a marked word keeps it', (tester) async {
      final r = (await tester.runAsync(_reading))!;
      await tester.runAsync(() =>
          _t.philIriVm.markMiscue(readingId: r.reading, wordIndex: 1, type: PhilIriMiscueType.substitution));
      await _open(tester, r);
      await _tapWord(tester, 'boat');
      await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text(PhilIriMiscueType.omission.label)));
      await tester.pump();
      await tester.tapAt(const Offset(200, 20));
      await _settle(tester);
      final m = await tester.runAsync(() => _t.philIriVm.miscues(r.reading));
      expect(m!.single.type, PhilIriMiscueType.substitution);
    });

    testWidgets('cancel discards an edit on a narrow phone', (tester) async {
      final r = (await tester.runAsync(_reading))!;
      await tester.runAsync(() => _t.philIriVm.markMiscue(
        readingId: r.reading,
        wordIndex: 1,
        type: PhilIriMiscueType.substitution,
      ));
      await tester.runAsync(() async {
        await _t.philIriVm.startTimer(r.reading, at: DateTime.now().subtract(const Duration(seconds: 15)));
        await _t.philIriVm.pauseTimer(r.reading);
      });
      await _open(tester, r);
      await tester.binding.setSurfaceSize(const Size(320, 700));
      await _settle(tester);
      expect(tester.takeException(), isNull, reason: 'the timed reading fits before opening the drawer');
      await _tapWord(tester, 'boat');

      final drawer = find.byType(BottomSheet);
      Finder typeChip(PhilIriMiscueType type) => find.descendant(
        of: drawer,
        matching: find.widgetWithText(ChoiceChip, type.label),
      );
      expect(tester.widget<ChoiceChip>(typeChip(PhilIriMiscueType.substitution)).selected, isTrue);
      await tester.tap(typeChip(PhilIriMiscueType.insertion));
      await tester.pump();
      expect(find.text('This records the added word before “boat”.'), findsOneWidget);

      final cancel = find.widgetWithText(TextButton, 'Cancel');
      await tester.ensureVisible(cancel);
      await tester.pump();
      await tester.tap(cancel);
      await _settle(tester);
      expect(drawer, findsNothing);
      final marks = (await tester.runAsync(() => _t.philIriVm.miscues(r.reading)))!;
      expect(marks.single.type, PhilIriMiscueType.substitution);
      expect(tester.takeException(), isNull);
    });

    testWidgets('remove', (tester) async {
      final r = (await tester.runAsync(_reading))!;
      await tester.runAsync(() =>
          _t.philIriVm.markMiscue(readingId: r.reading, wordIndex: 1, type: PhilIriMiscueType.substitution));
      await _open(tester, r);
      await _tapWord(tester, 'boat');
      await tester.tap(find.text('Remove miscue'));
      await _settle(tester);
      expect(await tester.runAsync(() => _t.philIriVm.miscues(r.reading)), isEmpty);
    });
  });

  // Mark live, choose the types after (spec 2026-12-07-phil-iri-mark-then-classify-design.md).
  group('held marks', () {
    Finder row(int wordIndex) => find.byKey(ValueKey('held-$wordIndex'));
    Finder rowChip(int wordIndex, PhilIriMiscueType t) =>
        find.descendant(of: row(wordIndex), matching: find.widgetWithText(ChoiceChip, t.label));
    bool rowSelfCorrected(WidgetTester tester, int wordIndex) =>
        tester.widget<SwitchListTile>(find.descendant(of: row(wordIndex), matching: find.byType(SwitchListTile))).value;
    Future<void> tapIn(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pump();
      await tester.tap(f);
      await _settle(tester);
    }

    testWidgets('tap marks without a drawer or a save', (tester) async {
      final r = (await tester.runAsync(_reading))!;
      await _open(tester, r);
      await _tapWord(tester, 'boat');
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('Choose the miscue types'), findsOneWidget);
      expect(find.text('Save 1 miscue'), findsOneWidget);
      expect(tester.widget<ChoiceChip>(rowChip(1, PhilIriMiscueType.mispronunciation)).selected, isTrue);
      expect(await tester.runAsync(() => _t.philIriVm.miscues(r.reading)), isEmpty);
    });

    testWidgets('tap again = self-corrected, third tap clears', (tester) async {
      final r = (await tester.runAsync(_reading))!;
      await _open(tester, r);
      await _tapWord(tester, 'boat');
      expect(rowSelfCorrected(tester, 1), isFalse);
      await _tapWord(tester, 'boat');
      expect(rowSelfCorrected(tester, 1), isTrue);
      await _tapWord(tester, 'boat');
      expect(row(1), findsNothing);
      expect(find.text('Choose the miscue types'), findsNothing);
    });

    testWidgets('save all keeps Mispronunciation by default', (tester) async {
      final r = (await tester.runAsync(_reading))!;
      await _open(tester, r);
      await _tapWord(tester, 'boat');
      await _tapWord(tester, 'shore');
      await _tapWord(tester, 'shore');
      await tapIn(tester, find.text('Save 2 miscues'));
      final m = (await tester.runAsync(() => _t.philIriVm.miscues(r.reading)))!;
      expect(m.map((x) => (x.wordIndex, x.type, x.selfCorrected)).toList()..sort((a, b) => a.$1!.compareTo(b.$1!)), [
        (1, PhilIriMiscueType.mispronunciation, false),
        (6, PhilIriMiscueType.mispronunciation, true),
      ]);
      expect(find.text('Choose the miscue types'), findsNothing);
    });

    testWidgets('a changed type and said text are saved', (tester) async {
      final r = (await tester.runAsync(_reading))!;
      await _open(tester, r);
      await _tapWord(tester, 'boat');
      final said = find.descendant(of: row(1), matching: find.byType(TextField));
      await tester.ensureVisible(said);
      await tester.enterText(said, 'bot');
      await tester.pump();
      await tapIn(tester, rowChip(1, PhilIriMiscueType.substitution));
      expect(find.descendant(of: row(1), matching: find.text('bot')), findsOneWidget, reason: 'a rebuild keeps the said text');
      expect(tester.widget<ChoiceChip>(rowChip(1, PhilIriMiscueType.substitution)).selected, isTrue);
      await tapIn(tester, find.text('Save 1 miscue'));
      final m = (await tester.runAsync(() => _t.philIriVm.miscues(r.reading)))!;
      expect(m.map((x) => (x.wordIndex, x.type, x.spokenText)), [(1, PhilIriMiscueType.substitution, 'bot')]);
    });

    testWidgets('a saved word still opens the drawer while marks are held', (tester) async {
      final r = (await tester.runAsync(_reading))!;
      await tester.runAsync(() =>
          _t.philIriVm.markMiscue(readingId: r.reading, wordIndex: 1, type: PhilIriMiscueType.substitution));
      await _open(tester, r);
      await _tapWord(tester, 'shore');
      await _tapWord(tester, 'boat');
      expect(find.byType(BottomSheet), findsOneWidget);
      await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text(PhilIriMiscueType.omission.label)));
      await tester.pump();
      await tester.tap(find.text('Done'));
      await _settle(tester);
      final m = (await tester.runAsync(() => _t.philIriVm.miscues(r.reading)))!;
      expect(m.map((x) => (x.wordIndex, x.type)), [(1, PhilIriMiscueType.omission)]);
      expect(find.text('Save 1 miscue'), findsOneWidget, reason: 'the reload keeps the held mark');
    });

    testWidgets('back with held marks asks; cancel keeps them', (tester) async {
      final r = (await tester.runAsync(_reading))!;
      await tester.binding.setSurfaceSize(const Size(400, 860));
      await tester.pumpWidget(BasaScope(
        vms: _vms,
        child: MaterialApp(
          theme: basaThemeData(Brightness.light),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => PhilIriReadingScreen(assessmentId: r.session, readingId: r.reading),
                  )),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await _settle(tester);
      await _tapWord(tester, 'boat');
      await tester.pageBack();
      await _settle(tester);
      expect(find.text('Discard 1 marked word?'), findsOneWidget);
      expect(find.text('They are not saved yet.'), findsOneWidget);
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Cancel')));
      await _settle(tester);
      expect(find.text('Save 1 miscue'), findsOneWidget);
      await tester.pageBack();
      await _settle(tester);
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Discard')));
      await _settle(tester);
      expect(find.byType(PhilIriReadingScreen), findsNothing);
      expect(await tester.runAsync(() => _t.philIriVm.miscues(r.reading)), isEmpty);
    });

    // Final review I1: a tap during the save must not change or re-add a mark.
    testWidgets('word taps are ignored while saving', (tester) async {
      final r = (await tester.runAsync(_reading))!;
      await _open(tester, r);
      await _tapWord(tester, 'boat');
      final save = find.text('Save 1 miscue');
      await tester.ensureVisible(save);
      await tester.pump();
      await tester.tap(save);
      await tester.pump(); // saving: the write has not finished yet
      // While saving, the passage words don't take taps.
      final boatWell = find.ancestor(of: find.text('boat').first, matching: find.byType(InkWell)).first;
      expect(tester.widget<InkWell>(boatWell).onTap, isNull);
      await _settle(tester);
      final m = (await tester.runAsync(() => _t.philIriVm.miscues(r.reading)))!;
      expect(m.map((x) => (x.wordIndex, x.selfCorrected)), [(1, false)]);
      expect(find.text('Choose the miscue types'), findsNothing);
    });

    // Final review I2: Back during the save does not offer to discard marks being saved.
    testWidgets('back while saving does not ask to discard', (tester) async {
      final r = (await tester.runAsync(_reading))!;
      await tester.binding.setSurfaceSize(const Size(400, 860));
      await tester.pumpWidget(BasaScope(
        vms: _vms,
        child: MaterialApp(
          theme: basaThemeData(Brightness.light),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => PhilIriReadingScreen(assessmentId: r.session, readingId: r.reading),
                  )),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await _settle(tester);
      await _tapWord(tester, 'boat');
      final save = find.text('Save 1 miscue');
      await tester.ensureVisible(save);
      await tester.pump();
      await tester.tap(save);
      await tester.pump();
      await tester.pageBack();
      await tester.pump();
      expect(find.byType(AlertDialog), findsNothing);
      await _settle(tester);
      final m = (await tester.runAsync(() => _t.philIriVm.miscues(r.reading)))!;
      expect(m.map((x) => x.wordIndex), [1]);
    });

    testWidgets('a failed save keeps the marks', (tester) async {
      final r = (await tester.runAsync(_reading))!;
      await _open(tester, r);
      await _tapWord(tester, 'boat');
      await _tapWord(tester, 'shore');
      // Finalized meanwhile (e.g. by the coordinator): markMiscue refuses. The
      // local trigger only finalizes a completed session, hence two steps.
      await tester.runAsync(() async {
        for (final status in ['completed', 'finalized']) {
          await _ctx.localDb.update('phil_iri_assessments', {
            'status': status,
            if (status == 'finalized') 'finalized_at': DateTime.now().toIso8601String(),
            if (status == 'finalized') 'thresholds_snapshot': '{}',
          }, where: 'id = ?', whereArgs: [r.session]);
        }
      });
      await tapIn(tester, find.text('Save 2 miscues'));
      expect(await tester.runAsync(() => _t.philIriVm.miscues(r.reading)), isEmpty);
      expect(find.byType(SnackBar), findsWidgets);
      expect(find.text('Save 2 miscues'), findsOneWidget);
    });

    testWidgets('one minute: marks past the last word are pointed out', (tester) async {
      final r = (await tester.runAsync(() => _reading(method: PhilIriReadingMethod.oneMinute)))!;
      await tester.runAsync(() => _t.philIriVm.startTimer(r.reading, at: DateTime.now().subtract(const Duration(seconds: 70))));
      await _open(tester, r);
      await _tapWord(tester, 'shore'); // the last word read: words read = 7
      expect(find.text('Tap the last word the learner read'), findsNothing);
      await _tapWord(tester, 'boat');
      await _tapWord(tester, 'nets');
      await tapIn(tester, find.text('Save 2 miscues'));
      expect(find.text('1 marked word comes after the last word read'), findsOneWidget);
      await tester.tap(find.text('Remove them'));
      await _settle(tester);
      final m = (await tester.runAsync(() => _t.philIriVm.miscues(r.reading)))!;
      expect(m.map((x) => (x.wordIndex, x.type)), [(1, PhilIriMiscueType.mispronunciation)]);
      expect(find.text('Choose the miscue types'), findsNothing);
    });
  });

  group('timer bar', () {
    Finder button(String label) =>
        find.ancestor(of: find.text(label), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton));

    Future<void> tap(WidgetTester tester, String label) async {
      final f = button(label).first;
      await tester.ensureVisible(f);
      await tester.pump();
      await tester.tap(f);
      await _settle(tester);
    }


    testWidgets('not timed yet', (tester) async {
      await _open(tester, (await tester.runAsync(_reading))!);
      expect(find.text('00:00'), findsOneWidget);
      expect(find.text('Ready to time'), findsOneWidget);
      expect(button('Start'), findsOneWidget);
      expect(find.text('Enter the time'), findsOneWidget);
    });

    testWidgets('start', (tester) async {
      await _open(tester, (await tester.runAsync(_reading))!);
      await tap(tester, 'Start');
      expect(button('Pause'), findsOneWidget);
      expect(button('Stop'), findsOneWidget);
      expect(find.text('Enter the time'), findsNothing);
      expect(find.text('Timed in BASA'), findsOneWidget);
      expect(find.text('Timing'), findsOneWidget);
    });

    testWidgets('one minute has no Stop', (tester) async {
      await _open(tester, (await tester.runAsync(() => _reading(method: PhilIriReadingMethod.oneMinute)))!);
      await tap(tester, 'Start');
      expect(button('Pause'), findsOneWidget);
      expect(button('Stop'), findsNothing);
      expect(find.text('Stops automatically at 01:00'), findsOneWidget);
    });

    testWidgets('pause and resume', (tester) async {
      await _open(tester, (await tester.runAsync(_reading))!);
      await tap(tester, 'Start');
      await tap(tester, 'Pause');
      expect(button('Resume'), findsOneWidget);
      expect(find.text('Paused'), findsOneWidget);
      expect(button('Stop'), findsOneWidget);
      await tap(tester, 'Resume');
      expect(button('Pause'), findsOneWidget);
    });

    testWidgets('stop whole text', (tester) async {
      final r = (await tester.runAsync(_reading))!;
      await tester.runAsync(() => _t.philIriVm.startTimer(r.reading, at: DateTime.now().subtract(const Duration(seconds: 40))));
      await _open(tester, r);
      await tap(tester, 'Stop');
      expect(button('Restart'), findsOneWidget);
      expect(find.text('Stopped'), findsOneWidget);
      final rows = await tester.runAsync(() => _t.philIriVm.readings(r.session));
      expect(rows!.single.readingSeconds, inInclusiveRange(39, 45));
    });

    testWidgets('restart asks', (tester) async {
      final r = (await tester.runAsync(_reading))!;
      await tester.runAsync(() async {
        await _t.philIriVm.startTimer(r.reading, at: DateTime.now().subtract(const Duration(seconds: 20)));
        await _t.philIriVm.stopTimer(r.reading);
      });
      await _open(tester, r);
      await tap(tester, 'Restart');
      expect(find.text('Time this reading again?'), findsOneWidget);
      expect(find.text('The first timing stays in the record.'), findsOneWidget);
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Restart')));
      await _settle(tester);
      expect(button('Start'), findsOneWidget);
      expect(find.text('00:00'), findsOneWidget);
      expect(find.text('Ready to time'), findsOneWidget);
    });

    testWidgets('reopen a running reading', (tester) async {
      final r = (await tester.runAsync(_reading))!;
      await tester.runAsync(() => _t.philIriVm.startTimer(r.reading, at: DateTime.now().subtract(const Duration(seconds: 30))));
      await _open(tester, r);
      expect(button('Pause'), findsOneWidget);
      expect(find.textContaining(RegExp(r'^00:3\d$')), findsOneWidget);
    });

    testWidgets('one minute past 60 s on open', (tester) async {
      final r = (await tester.runAsync(() => _reading(method: PhilIriReadingMethod.oneMinute)))!;
      await tester.runAsync(() => _t.philIriVm.startTimer(r.reading, at: DateTime.now().subtract(const Duration(seconds: 70))));
      await _open(tester, r);
      expect(find.text('Tap the last word the learner read'), findsOneWidget);
      expect(find.text('01:00'), findsOneWidget);
      expect(find.text('Time limit reached'), findsOneWidget);
      await _tapWord(tester, 'shore');
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('Tap the last word the learner read'), findsNothing);
      final rows = await tester.runAsync(() => _t.philIriVm.readings(r.session));
      expect(rows!.single.wordsRead, isNotNull);
    });
  });

  // Final review C1: marking a miscue keeps the page where it is.
  testWidgets('marking a late word keeps the scroll position', (tester) async {
    final r = (await tester.runAsync(_reading))!;
    await _open(tester, r);
    final word = find.text('nets');
    await tester.ensureVisible(word);
    await tester.pump();
    final before = tester.state<ScrollableState>(find.ancestor(of: word, matching: find.byType(Scrollable)).first).position.pixels;
    expect(before, greaterThan(0));
    await tester.tap(word);
    await _settle(tester);
    // Saving must not move the page: compare with where it is when Save is tapped.
    final save = find.text('Save 1 miscue');
    expect(save, findsOneWidget);
    await tester.ensureVisible(save);
    await tester.pump();
    final at = tester.state<ScrollableState>(find.ancestor(of: word, matching: find.byType(Scrollable)).first).position.pixels;
    await tester.tap(save);
    // No spinner in place of the page while the miscue is saved (no blink).
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.byType(LoadingNote), findsNothing);
    }
    await _settle(tester);
    // The held list goes away, so the page gets shorter and Flutter may pull
    // the offset up; what must not happen is a reload back to the top. The
    // marked word stays on screen.
    final after = tester.state<ScrollableState>(find.ancestor(of: find.text('nets'), matching: find.byType(Scrollable)).first).position;
    expect(after.pixels, greaterThan(0));
    expect(after.pixels, lessThanOrEqualTo(at));
    final nets = tester.getRect(find.text('nets').first);
    expect(nets.top, greaterThanOrEqualTo(0));
    expect(nets.bottom, lessThanOrEqualTo(860));
  });

  // Final review I2: Start on a reading timed on paper asks before it replaces the typed time.
  testWidgets('start on a typed time asks first', (tester) async {
    final r = (await tester.runAsync(() async {
      final r = await _reading();
      await _t.philIriVm.saveTiming(r.reading, readingSeconds: 80);
      return r;
    }))!;
    await _open(tester, r);
    final start = find.ancestor(of: find.text('Start'), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton)).first;
    await tester.ensureVisible(start);
    await tester.pump();
    await tester.tap(start);
    await _settle(tester);
    expect(find.text('This replaces the typed time (80 s).'), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Cancel')));
    await _settle(tester);
    final rows = await tester.runAsync(() => _t.philIriVm.readings(r.session));
    expect(rows!.single.readingSeconds, 80);
    expect((await tester.runAsync(() => _t.philIriVm.timer(r.reading)))!.events, isEmpty);
  });

  testWidgets('desktop split shows learner header, live save status, segmented tabs, and Save reading closure',
      (tester) async {
    final r = (await tester.runAsync(_reading))!;
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    await tester.pumpWidget(BasaScope(
      vms: _vms,
      child: MaterialApp(
        theme: basaThemeData(Brightness.dark),
        home: PhilIriReadingScreen(assessmentId: r.session, readingId: r.reading),
      ),
    ));
    await _settle(tester);

    // Learner & section context in app bar + live save state.
    expect(find.text('CRUZ, Ana'), findsOneWidget);
    expect(find.text('Grade 7 · S93 · BOSY'), findsOneWidget);
    expect(find.text('All changes saved'), findsWidgets);
    expect(find.text('Save reading'), findsOneWidget);

    // Marking a word flips status to Unsaved changes; tapping Save reading persists it.
    await _tapWord(tester, 'boat');
    expect(find.text('Unsaved changes'), findsOneWidget);
    expect(find.text('1 unsaved mark'), findsOneWidget);
    await tester.tap(find.text('Save reading'));
    await _settle(tester);

    final marks = (await tester.runAsync(() => _t.philIriVm.miscues(r.reading)))!;
    expect(marks.map((m) => m.wordIndex), [1]);
    expect(find.text('All changes saved'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('paginated comprehension steps through questions and tracks answered progress', (tester) async {
    final pair = (await tester.runAsync(() async {
      final db = _ctx.localDb;
      await db.insert('phil_iri_passages', {
        'id': 602,
        'collection_id': 1,
        'level': 7,
        'title': 'Taho Morning',
        'body': 'Mama was feeling sick. Lisa ran outside for taho.',
        'word_count': 9,
        'is_active': 1,
      });
      for (var q = 1; q <= 3; q++) {
        await db.insert('phil_iri_questions', {
          'id': 6020 + q,
          'passage_id': 602,
          'question_no': q,
          'question_type': q == 1 ? 'L' : (q == 2 ? 'I' : 'C'),
          'prompt': 'Prompt for question $q?',
          'choices': '["Choice alpha","Choice beta","Choice gamma"]',
          'answer_key': 'a',
        });
      }
      final student = _nextStudent++;
      await db.insert('students', {
        'id': student,
        'lrn': '77777777$student',
        'last_name': 'ALCANTARA',
        'first_name': 'Elaine',
        'school_id': 1,
      });
      await db.insert('enrollments', {
        'student_id': student,
        'section_id': 93,
        'school_year': _year,
        'status': 'active',
      });
      final s = await _t.philIriVm.startSession(
        studentId: student,
        sectionId: 93,
        schoolYear: _year,
        round: PhilIriRound.bosy,
      );
      final r = await _t.philIriVm.startReading(
        assessmentId: s.id!,
        passageId: 602,
        method: PhilIriReadingMethod.wholeText,
      );
      return (session: s.id!, reading: r.id!);
    }))!;

    await tester.binding.setSurfaceSize(const Size(1280, 900));
    await tester.pumpWidget(BasaScope(
      vms: _vms,
      child: MaterialApp(
        theme: basaThemeData(Brightness.dark),
        home: PhilIriReadingScreen(assessmentId: pair.session, readingId: pair.reading),
      ),
    ));
    await _settle(tester);

    // Shows Question 1 of 3 only (not Q2 or Q3 stacked below).
    expect(find.text('Question 1 of 3'), findsOneWidget);
    expect(find.text('Prompt for question 1?'), findsOneWidget);
    expect(find.text('Prompt for question 2?'), findsNothing);
    expect(find.text('Literal'), findsOneWidget);

    // Answer Q1 -> progress updates to 1 of 3 answered and Correct badge shows.
    await tester.tap(find.text('Choice alpha'));
    await _settle(tester);
    expect(find.text('1 of 3 answered'), findsOneWidget);
    expect(find.text('Correct'), findsOneWidget);

    // Next -> Question 2 of 3 (Inferential).
    await tester.tap(find.text('Next'));
    await _settle(tester);
    expect(find.text('Question 2 of 3'), findsOneWidget);
    expect(find.text('Prompt for question 2?'), findsOneWidget);
    expect(find.text('Inferential'), findsOneWidget);

    // Quick-jump pill 3 -> Question 3 of 3 (Critical).
    await tester.tap(find.byKey(const ValueKey<String>('comp-step-3')));
    await _settle(tester);
    expect(find.text('Question 3 of 3'), findsOneWidget);
    expect(find.text('Prompt for question 3?'), findsOneWidget);
    expect(find.text('Critical'), findsOneWidget);

    // Previous -> back to Question 2.
    await tester.tap(find.text('Previous'));
    await _settle(tester);
    expect(find.text('Question 2 of 3'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });
}
