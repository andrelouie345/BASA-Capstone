// test/ui/phil_iri_content_screen_test.dart
// Verifies the redesigned Passages and questions (Editorial Reading Library):
// - Level 1: Booklet Shelf cards, filters, search, and Add collection toggle modal
// - Level 2: Graded Passage Catalog with Passages/Rubric tabs, grade/type/set
//   filters, story excerpts, and pagination
// - Level 3: Editorial Story Reader + Comprehension Question Key in light/dark mode.
import 'dart:io';

import 'package:basa_capstone/core/models/phil_iri_collection.dart';
import 'package:basa_capstone/core/models/phil_iri_passage.dart';
import 'package:basa_capstone/core/models/phil_iri_question.dart';
import 'package:basa_capstone/core/wiring/app_context.dart';
import 'package:basa_capstone/core/wiring/wire_shared.dart';
import 'package:basa_capstone/core/wiring/wire_tutor.dart';
import 'package:basa_capstone/ui/admin/phil_iri_content_editing.dart';
import 'package:basa_capstone/ui/basa_scope.dart';
import 'package:basa_capstone/ui/phil_iri/content_screen.dart';
import 'package:basa_capstone/ui/theme/basa_theme.dart';
import 'package:basa_capstone/viewmodels/app_viewmodels.dart';
import 'package:basa_capstone/viewmodels/phil_iri_content_viewmodel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers/offline_owner.dart';

/// In-memory fake of [PhilIriContentViewModel] for widget tests without Supabase.
class _FakeContentViewModel implements PhilIriContentViewModel {
  final List<PhilIriCollection> _allCollections;
  final Map<int, List<PhilIriPassage>> _passagesByCollection;
  final Map<int, List<PhilIriRubricCriterion>> _criteriaByCollection;
  final Map<int, List<PhilIriQuestion>> _questionsByPassage;

  _FakeContentViewModel({
    required List<PhilIriCollection> collections,
    required Map<int, List<PhilIriPassage>> passagesByCollection,
    Map<int, List<PhilIriRubricCriterion>> criteriaByCollection = const {},
    Map<int, List<PhilIriQuestion>> questionsByPassage = const {},
  })  : _allCollections = collections,
        _passagesByCollection = passagesByCollection,
        _criteriaByCollection = criteriaByCollection,
        _questionsByPassage = questionsByPassage;

  @override
  List<PhilIriCollection> collections = [];

  @override
  String? lastMirrorWarning;

  @override
  Future<void> loadCollections({bool activeOnly = false}) async {
    collections = activeOnly
        ? _allCollections.where((c) => c.isActive).toList()
        : List.of(_allCollections);
  }

  @override
  Future<List<PhilIriRubricCriterion>> criteria(int collectionId) async =>
      _criteriaByCollection[collectionId] ?? const [];

  @override
  Future<List<PhilIriPassage>> passages(int collectionId, {bool activeOnly = false}) async {
    final all = _passagesByCollection[collectionId] ?? const [];
    return activeOnly ? all.where((p) => p.isActive).toList() : all;
  }

  @override
  Future<List<PhilIriQuestion>> questions(int passageId) async =>
      _questionsByPassage[passageId] ?? const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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
          dataDir: Directory.systemTemp.createTempSync('basa_content_ui_').path,
        );
        final shared = wireShared(ctx);
        final base = appViewModels(ctx, shared, wireTutor(ctx, shared));

        final collections = [
          PhilIriCollection(
            id: 1,
            name: 'Phil-IRI 2018',
            description: 'English graded passages, Sets A–D.',
            isPrescribed: true,
            isGradeLeveled: true,
            hasComprehension: true,
            isActive: true,
          ),
          PhilIriCollection(
            id: 2,
            name: 'Phil-IRI JHS 2024',
            description: 'Junior High School graded passages.',
            isPrescribed: true,
            isGradeLeveled: true,
            hasComprehension: true,
            isActive: false,
          ),
        ];

        final passages = [
          for (var i = 1; i <= 14; i++)
            PhilIriPassage(
              id: i,
              collectionId: 1,
              level: i <= 7 ? 4 : 5,
              setCode: i.isEven ? 'B' : 'A',
              testType: i <= 7 ? 'pre' : 'post',
              title: 'Story Number $i',
              motivation: 'What do you think happens in Story $i?',
              body: 'Paragraph one of story $i has several clear words.\nParagraph two finishes the tale.',
              wordCount: 14,
              isActive: true,
            ),
        ];

        final questions = [
          PhilIriQuestion(
            id: 1,
            passageId: 1,
            questionNo: 1,
            questionType: PhilIriQuestionType.literal,
            prompt: 'Which paragraph finishes the tale?',
            choices: const ['Paragraph one', 'Paragraph two', 'Paragraph three'],
            answerKey: 'b',
          ),
          PhilIriQuestion(
            id: 2,
            passageId: 1,
            questionNo: 2,
            questionType: PhilIriQuestionType.inferential,
            prompt: 'How many paragraphs does Story 1 have?',
            choices: const ['One', 'Two', 'Three'],
            answerKey: 'b',
          ),
        ];

        final fakeContent = _FakeContentViewModel(
          collections: collections,
          passagesByCollection: {1: passages, 2: const []},
          questionsByPassage: {1: questions},
        );

        _vms = AppViewModels(
          auth: base.auth,
          serverConfig: base.serverConfig,
          theme: base.theme,
          sync: base.sync,
          school: base.school,
          section: base.section,
          student: base.student,
          crla: base.crla,
          crlaExport: base.crlaExport,
          crlaThresholds: base.crlaThresholds,
          philIri: base.philIri,
          philIriContent: fakeContent,
          aral: base.aral,
          aralClass: base.aralClass,
          aralSession: base.aralSession,
          aralIrip: base.aralIrip,
          aralCheckin: base.aralCheckin,
          aralMaterial: base.aralMaterial,
          aralReadability: base.aralReadability,
          calendar: base.calendar,
          reportSettings: base.reportSettings,
          nlaReport: base.nlaReport,
          reminders: base.reminders,
          trend: base.trend,
          tableExport: base.tableExport,
          srp: base.srp,
          dashboard: base.dashboard,
        );

        final db = ctx.localDb;
        await db.insert('schools', {
          'id': 1,
          'school_id': 'NCES',
          'school_name': 'Night City Elementary School',
          'division': 'Night City',
          'region_id': 13,
        });
        await seedOfflineOwner(
          db,
          userId: '00000000-0000-0000-0000-00000000ad15',
          email: 'coord@nightcity.test',
          role: 'coordinator',
          schoolId: 1,
        );
        expect(await _vms.auth.signInOffline(email: 'coord@nightcity.test', password: 'test-pw'), isNull);
      });

  testWidgets('desktop library shelf, Add collection switches, passage catalog filters/pagination, and story reader',
      (tester) async {
    await seed(tester);
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    await tester.pumpWidget(
      BasaScope(
        vms: _vms,
        child: MaterialApp(
          theme: basaThemeData(Brightness.dark),
          home: const PhilIriContentScreen(editor: AdminPhilIriContentEditor()),
        ),
      ),
    );
    await _waitUntil(tester, () => find.text('Phil-IRI 2018').evaluate().isNotEmpty);

    // Level 1: Editorial Library Shelf.
    expect(find.text('PHIL-IRI ENGLISH · READING LIBRARY'), findsOneWidget);
    expect(find.text('Phil-IRI 2018'), findsOneWidget);
    expect(find.text('Phil-IRI JHS 2024'), findsOneWidget);
    expect(find.textContaining('14 passages'), findsWidgets);

    // Add collection dialog uses real SwitchListTile toggles (not "yes/no" text fields).
    await tester.tap(find.text('Add collection'));
    await _settle(tester);
    expect(find.byType(SwitchListTile), findsNWidgets(2));
    expect(find.text('Grade-leveled passages'), findsOneWidget);
    expect(find.text('Comprehension questions'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await _settle(tester);

    // Open Level 2: Editorial Magazine Passage Anthology.
    await tester.tap(find.text('Phil-IRI 2018'));
    await _waitUntil(tester, () => find.text('Story Number 1').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(find.text('Phil-IRI Passage Anthology'), findsWidgets);
    expect(find.text('GRADE 4'), findsOneWidget);
    expect(find.text('GRADE 5'), findsOneWidget);
    expect(find.text('Passages (14)'), findsOneWidget);
    expect(find.text('Rubric (0)'), findsOneWidget);
    expect(find.text('Showing 1–12 of 14 passages'), findsOneWidget);

    // Filter by Grade 5 via sticky jump pill isolates 7 passages.
    await tester.tap(find.text('G5'));
    await _settle(tester);
    expect(find.text('Showing 1–7 of 7 passages'), findsOneWidget);
    expect(find.text('Story Number 8'), findsOneWidget);
    expect(find.text('Story Number 1'), findsNothing);

    // Switch to Index view and back to Magazine view with zero errors.
    await tester.tap(find.text('Index'));
    await _settle(tester);
    expect(find.text('Story Number 8'), findsOneWidget);
    await tester.tap(find.text('Magazine'));
    await _settle(tester);

    // Reset filters, toggle Pretest, then open Quick Preview for Story Number 1.
    await tester.tap(find.text('Reset'));
    await _settle(tester);
    await tester.tap(find.text('Pretest').first);
    await _settle(tester);
    expect(find.text('Showing 1–7 of 7 passages'), findsOneWidget);
    expect(find.text('Story Number 1'), findsOneWidget);

    await tester.tap(find.byTooltip('Quick preview').first);
    await _waitUntil(tester, () => find.text('OPENING EXCERPT').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(find.text('2 Qs'), findsOneWidget);

    // Open full passage from Quick Preview CTA (Level 3 Story Reader).
    await tester.tap(find.text('Open passage'));
    await _waitUntil(tester, () => find.text('Questions (2)').evaluate().isNotEmpty);
    await tester.pumpAndSettle();

    expect(find.text('MOTIVATION QUESTION'), findsOneWidget);
    expect(find.text('Question 1 of 2'), findsOneWidget);
    expect(find.text('Which paragraph finishes the tale?'), findsOneWidget);
    expect(find.text('How many paragraphs does Story 1 have?'), findsNothing);
    expect(find.text('Literal'), findsOneWidget);

    // Step to Question 2 via Next button (FilledButton on the Question stepper).
    await tester.pumpAndSettle();
    final nextQ = find.widgetWithText(FilledButton, 'Next');
    await tester.ensureVisible(nextQ);
    await tester.pumpAndSettle();
    await tester.tap(nextQ);
    await _settle(tester);
    expect(find.text('Question 2 of 2'), findsOneWidget);
    expect(find.text('How many paragraphs does Story 1 have?'), findsOneWidget);
    expect(find.text('Inferential'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone light mode renders library and passage reader without overflow', (tester) async {
    await seed(tester);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpWidget(
      BasaScope(
        vms: _vms,
        child: MaterialApp(
          theme: basaThemeData(Brightness.light),
          home: const PhilIriContentScreen(),
        ),
      ),
    );
    await _waitUntil(tester, () => find.text('Phil-IRI 2018').evaluate().isNotEmpty);
    expect(find.text('Add collection'), findsNothing); // Tutor/read-only view
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Phil-IRI 2018'));
    await _waitUntil(tester, () => find.text('Story Number 1').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Story Number 1'));
    await _waitUntil(tester, () => find.text('Questions (2)').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
