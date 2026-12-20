// test/ui/crla_thresholds_screen_test.dart
// Verifies the redesigned CrlaThresholdsScreen 3-tab Scoring Reference:
// concise Part 1 score bands, Part 2 fluency % ruler, 4-row Grade Comprehension
// Matrix, Custom overrides tab, single-column AdminCrlaThresholdsEditor modal
// with validation, read-only tutor view, and light/dark phone layouts.
import 'dart:io';

import 'package:basa_capstone/core/models/crla_threshold_setting.dart';
import 'package:basa_capstone/core/models/crla_types.dart';
import 'package:basa_capstone/core/wiring/app_context.dart';
import 'package:basa_capstone/core/wiring/wire_shared.dart';
import 'package:basa_capstone/core/wiring/wire_tutor.dart';
import 'package:basa_capstone/ui/admin/crla_threshold_editing.dart';
import 'package:basa_capstone/ui/basa_scope.dart';
import 'package:basa_capstone/ui/crla/crla_thresholds_screen.dart';
import 'package:basa_capstone/ui/theme/basa_theme.dart';
import 'package:basa_capstone/viewmodels/app_viewmodels.dart';
import 'package:basa_capstone/viewmodels/crla_threshold_viewmodel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers/offline_owner.dart';

late AppContext _ctx;
late AppViewModels _vms;

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

CrlaThresholdLayers _sampleLayers() {
  final region = CrlaThresholdSetting(
    id: 1,
    schoolId: null,
    settings: const {'part1_eng_moderate_max': 11},
  );
  final school = CrlaThresholdSetting(
    id: 2,
    schoolId: 1,
    settings: const {'pct_high_emerging_max': 25, 'part1_std_full_max': 9},
  );
  return CrlaThresholdLayers(
    region,
    school,
    CrlaThresholds.fromMap({...region.settings, ...school.settings}),
  );
}

Future<void> _show(
  WidgetTester tester,
  Size size, {
  CrlaThresholdsEditor? editor,
  Brightness brightness = Brightness.dark,
}) async {
  await tester.binding.setSurfaceSize(size);
  await tester.pumpWidget(
    BasaScope(
      vms: _vms,
      child: MaterialApp(
        theme: basaThemeData(brightness),
        home: CrlaThresholdsScreen(
          key: ValueKey(brightness),
          editor: editor,
          loadLayers: (_, _) async => _sampleLayers(),
        ),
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

  var initialized = false;
  Future<void> init(String role, int? schoolId) async {
    if (!initialized) {
      initialized = true;
      _ctx = await AppContext.open(dataDir: Directory.systemTemp.createTempSync('basa_crla_thresh_ui_').path);
      final shared = wireShared(_ctx);
      _vms = appViewModels(_ctx, shared, wireTutor(_ctx, shared));
      await _ctx.localDb.insert('schools', {
        'id': 1,
        'school_id': 'NCES',
        'school_name': 'Night City Elementary School',
        'division': 'Night City Division',
        'region_id': 13,
      });
    }
    await seedOfflineOwner(
      _ctx.localDb,
      userId: '00000000-0000-0000-0000-00000000ad41',
      email: '$role@test',
      role: role,
      schoolId: schoolId,
    );
    expect(await _ctx.authVm.signInOffline(email: '$role@test', password: 'test-pw'), isNull);
  }

  testWidgets('desktop 3-tab reference shows concise matrices, custom filter, and edit dialog validation',
      (tester) async {
    await tester.runAsync(() => init('coordinator', 1));
    await _show(tester, const Size(1280, 960), editor: const AdminCrlaThresholdsEditor());

    // School hierarchy header + status + edit/reset actions
    expect(find.text('REGION X › NIGHT CITY DIVISION › NIGHT CITY ELEMENTARY SCHOOL'), findsOneWidget);
    expect(find.text('CRLA Scoring Thresholds'), findsOneWidget);
    expect(find.text('2 school overrides'), findsOneWidget);
    expect(find.text('Edit thresholds'), findsOneWidget);
    expect(find.text('Use region defaults'), findsOneWidget);

    // No raw keys leaked
    expect(find.textContaining('Part1 std'), findsNothing);
    expect(find.textContaining('Pct mid band'), findsNothing);
    expect(find.textContaining('G3 mtfil'), findsNothing);

    // Tab 1: Part 1 · Scores (side-by-side MT & Filipino + English)
    expect(find.text('Mother Tongue & Filipino'), findsOneWidget);
    expect(find.text('English'), findsOneWidget);
    expect(find.text('LEGEND'), findsOneWidget);
    expect(find.text('0–9 pts'), findsOneWidget);
    expect(find.text('School custom'), findsOneWidget);
    expect(find.text('Region'), findsWidgets);

    // Tab 2: Fluency %
    await tester.tap(find.text('Fluency %'));
    await _settle(tester);
    expect(find.text('Part 2 · Oral Reading Fluency Bands'), findsOneWidget);
    expect(find.text('0–25%'), findsWidgets);
    expect(find.text('26–50%'), findsWidgets);
    expect(find.text('51–75%'), findsWidgets);
    expect(find.text('76–100%'), findsWidgets);
    expect(find.text('School custom'), findsOneWidget);

    // Tab 3: Comprehension (compact 4-row Grade Matrix)
    await tester.tap(find.text('Comprehension'));
    await _settle(tester);
    expect(find.text('Part 2 · Comprehension Cut-offs by Grade'), findsOneWidget);
    expect(find.text('Grade 1 (All Tests)'), findsOneWidget);
    expect(find.text('Grade 2 (All Tests)'), findsOneWidget);
    expect(find.text('Grade 3 · MT & Filipino'), findsOneWidget);
    expect(find.text('Grade 3 · English'), findsOneWidget);
    expect(find.text('5 Qs'), findsOneWidget);
    expect(find.text('7 Qs'), findsOneWidget);

    // Custom (2) tab shows only the 2 school-customized cut-offs
    await tester.tap(find.text('Custom (2)'));
    await _settle(tester);
    expect(find.text('Customized Cut-offs (2)'), findsOneWidget);
    expect(find.text('Full Refresher max'), findsOneWidget);
    expect(find.text('High Emerging max'), findsOneWidget);
    expect(find.text('School custom'), findsNWidgets(2));

    // Switch back to Part 1 and open Edit thresholds dialog
    await tester.tap(find.text('Part 1'));
    await _settle(tester);
    await tester.tap(find.text('Edit thresholds'));
    await _settle(tester);

    final dialog = find.byType(Dialog);
    expect(dialog, findsOneWidget);
    expect(find.text('Edit School CRLA Thresholds'), findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.text('Part 1')), findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.text('Fluency %')), findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.text('Comprehension')), findsOneWidget);

    // Trigger validation error on Part 1 Standard Full Refresher (allowed 0..16)
    await tester.enterText(find.descendant(of: dialog, matching: find.byType(TextField)).first, '25');
    await tester.tap(find.text('Save changes'));
    await _settle(tester);
    expect(find.textContaining('must be within 0..16'), findsOneWidget);

    // Switch to Fluency % and Comprehension tabs cleanly inside the dialog
    await tester.tap(find.descendant(of: dialog, matching: find.text('Fluency %')));
    await _settle(tester);
    expect(
      find.descendant(of: dialog, matching: find.text('High Emerging max')),
      findsOneWidget,
    );

    await tester.tap(find.descendant(of: dialog, matching: find.text('Comprehension')));
    await _settle(tester);
    expect(find.descendant(of: dialog, matching: find.byType(SwitchListTile)), findsNWidgets(4));

    await tester.tap(find.text('Cancel'));
    await _settle(tester);

    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('tutor read-only view hides edit controls and phone layout fits all 3 tabs in light and dark modes',
      (tester) async {
    await tester.runAsync(() => init('tutor', 1));
    for (final b in [Brightness.light, Brightness.dark]) {
      await _show(tester, const Size(400, 860), editor: null, brightness: b);
      expect(find.text('Edit thresholds'), findsNothing);
      expect(find.text('Use region defaults'), findsNothing);
      expect(find.text('Mother Tongue & Filipino'), findsOneWidget);

      await tester.tap(find.text('Fluency %'));
      await _settle(tester);
      expect(find.text('Part 2 · Oral Reading Fluency Bands'), findsOneWidget);

      await tester.tap(find.text('Comprehension'));
      await _settle(tester);
      expect(find.text('Part 2 · Comprehension Cut-offs by Grade'), findsOneWidget);
      expect(find.text('Grade 1 (All Tests)'), findsOneWidget);

      expect(tester.takeException(), isNull);
    }
    await tester.binding.setSurfaceSize(null);
  });
}
