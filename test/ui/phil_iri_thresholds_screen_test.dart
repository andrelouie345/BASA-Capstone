// test/ui/phil_iri_thresholds_screen_test.dart
// Verifies the redesigned Phil-IRI Thresholds Scoring & Calibration Console:
// - Desktop dark mode (admin): inheritance strip, all 5 visual calibration panels,
//   GST gauges, report grouping toggle, and categorized edit modal.
// - Phone light mode (tutor read-only): zero edit controls and zero overflow.
import 'dart:io';

import 'package:basa_capstone/core/models/phil_iri_threshold_setting.dart';
import 'package:basa_capstone/core/models/phil_iri_types.dart';
import 'package:basa_capstone/core/wiring/app_context.dart';
import 'package:basa_capstone/core/wiring/wire_shared.dart';
import 'package:basa_capstone/core/wiring/wire_tutor.dart';
import 'package:basa_capstone/ui/admin/phil_iri_threshold_editing.dart';
import 'package:basa_capstone/ui/basa_scope.dart';
import 'package:basa_capstone/ui/phil_iri/phil_iri_thresholds_screen.dart';
import 'package:basa_capstone/ui/theme/basa_theme.dart';
import 'package:basa_capstone/viewmodels/app_viewmodels.dart';
import 'package:basa_capstone/viewmodels/phil_iri_content_viewmodel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers/offline_owner.dart';

class _FakeThresholdsVm implements PhilIriContentViewModel {
  PhilIriThresholdLayers layers;

  _FakeThresholdsVm(this.layers);

  @override
  String? lastMirrorWarning;

  @override
  Future<PhilIriThresholdLayers> thresholdLayers(int? schoolId) async => layers;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

late AppViewModels _vms;
late _FakeThresholdsVm _fakeVm;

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
          dataDir: Directory.systemTemp.createTempSync('basa_thresholds_ui_').path,
        );
        final shared = wireShared(ctx);
        final base = appViewModels(ctx, shared, wireTutor(ctx, shared));

        _fakeVm = _FakeThresholdsVm(
          const PhilIriThresholdLayers(null, null, PhilIriThresholds.defaults),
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
          philIriContent: _fakeVm,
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
          userId: '00000000-0000-0000-0000-00000000ad19',
          email: 'coord@nightcity.test',
          role: 'coordinator',
          schoolId: 1,
        );
        expect(await _vms.auth.signInOffline(email: 'coord@nightcity.test', password: 'test-pw'), isNull);
      });

  testWidgets('desktop dark mode renders all 5 calibration panels and categorized edit modal', (tester) async {
    await seed(tester);
    _fakeVm.layers = PhilIriThresholdLayers(
      null,
      PhilIriThresholdSetting(id: 1, schoolId: 1, settings: const {'gst_elementary_pass_min': 15}),
      PhilIriThresholds.fromMap(const {'gst_elementary_pass_min': 15}),
    );

    await tester.binding.setSurfaceSize(const Size(1280, 900));
    await tester.pumpWidget(
      BasaScope(
        vms: _vms,
        child: MaterialApp(
          theme: basaThemeData(Brightness.dark),
          home: const PhilIriThresholdsScreen(editor: AdminPhilIriThresholdsEditor()),
        ),
      ),
    );
    await _waitUntil(tester, () => find.text('Word Reading Accuracy').evaluate().isNotEmpty);
    await tester.pumpAndSettle();

    expect(find.text('Scoring & Cut-off Calibration'), findsOneWidget);
    expect(find.text('School override active'), findsOneWidget);
    expect(find.text('COLOR LEGEND'), findsOneWidget);
    expect(find.text('Live Cut-off Checker'), findsOneWidget);
    expect(find.text('Word Reading Accuracy'), findsOneWidget);
    expect(find.text('Comprehension Accuracy'), findsOneWidget);

    // Switch to Speed & GST tab and verify school override badge + GST cut-off.
    await tester.tap(find.text('Speed & GST'));
    await tester.pumpAndSettle();
    expect(find.text('Oral Reading Speed'), findsOneWidget);
    expect(find.text('GST Screening Pass Cut-offs'), findsOneWidget);
    expect(find.text('≥ 15 / 20'), findsOneWidget);
    expect(find.text('School'), findsWidgets);

    // Switch to Stepping & Reports tab and verify report grouping status.
    await tester.tap(find.text('Stepping & Reports'));
    await tester.pumpAndSettle();
    expect(find.text('Frustration Grade-Level Stepping'), findsOneWidget);
    expect(find.text('Report Level-Down Grouping'), findsOneWidget);
    expect(find.text('Enabled'), findsOneWidget);

    // Open single-column calibration modal (opens directly to Stepping & Reports).
    await tester.tap(find.text('Edit thresholds'));
    await tester.pumpAndSettle();
    expect(find.text('School Phil-IRI thresholds'), findsOneWidget);
    expect(find.byType(SwitchListTile), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone light mode renders read-only calibration view without overflow', (tester) async {
    await seed(tester);
    _fakeVm.layers = const PhilIriThresholdLayers(null, null, PhilIriThresholds.defaults);

    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpWidget(
      BasaScope(
        vms: _vms,
        child: MaterialApp(
          theme: basaThemeData(Brightness.light),
          home: const PhilIriThresholdsScreen(),
        ),
      ),
    );
    await _waitUntil(tester, () => find.text('Word Reading Accuracy').evaluate().isNotEmpty);
    await tester.pumpAndSettle();

    expect(find.text('Edit thresholds'), findsNothing); // Tutor read-only
    expect(find.text('DepEd defaults'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
