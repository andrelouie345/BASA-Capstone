import 'dart:io';

import 'package:basa_capstone/core/wiring/app_context.dart';
import 'package:basa_capstone/core/wiring/wire_shared.dart';
import 'package:basa_capstone/core/wiring/wire_tutor.dart';
import 'package:basa_capstone/ui/auth/sign_in_screen.dart';
import 'package:basa_capstone/ui/basa_scope.dart';
import 'package:basa_capstone/ui/common/basa_brand.dart';
import 'package:basa_capstone/ui/theme/basa_theme.dart';
import 'package:basa_capstone/viewmodels/app_viewmodels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  testWidgets('startup shows what is loading on a compact window', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 560));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const BasaStartupLoadingApp(title: 'BASA'));
    expect(find.text('Preparing BASA on this device…'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sign in adapts to phone and desktop sizes in both themes', (tester) async {
    late AppViewModels vms;
    await tester.runAsync(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final ctx = await AppContext.open(dataDir: Directory.systemTemp.createTempSync('basa_redesign_ui_').path);
      final shared = wireShared(ctx);
      vms = appViewModels(ctx, shared, wireTutor(ctx, shared));
    });
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final brightness in Brightness.values) {
      for (final size in [const Size(320, 700), const Size(1280, 800)]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpWidget(BasaScope(
          vms: vms,
          child: MaterialApp(
            theme: basaThemeData(brightness),
            home: SignInScreen(appTitle: 'BASA', onSignedIn: () {}),
          ),
        ));
        await tester.pumpAndSettle();
        expect(find.text('Email'), findsOneWidget);
        expect(find.text('Password'), findsOneWidget);
        expect(find.text('Sign in offline'), findsOneWidget);
        expect(find.byType(BasaReadingArtwork), size.width >= 880 ? findsOneWidget : findsNothing);
        expect(tester.takeException(), isNull, reason: '$size $brightness');
      }
    }
  });
}
