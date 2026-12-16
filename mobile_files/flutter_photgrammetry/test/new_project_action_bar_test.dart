import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_photgrammetry/screens/new_project_screen.dart';
import 'package:flutter_photgrammetry/services/app_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('photo actions stay pinned while project form scrolls', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              height: 1400,
              child: Align(
                alignment: Alignment.topLeft,
                child: Text('Scroll content'),
              ),
            ),
          ),
          bottomNavigationBar: NewProjectActionBar(
            photoCount: 4,
            isEnabled: true,
            isSubmitting: false,
            onRetake: () {},
            onPrimaryAction: () {},
          ),
        ),
      ),
    );

    final submitButton = find.text('Submit 4 Photos');
    final beforeScroll = tester.getTopLeft(submitButton).dy;
    final markerBeforeScroll = tester
        .getTopLeft(find.text('Scroll content'))
        .dy;
    await tester.dragFrom(const Offset(200, 100), const Offset(0, -500));
    await tester.pumpAndSettle();

    expect(find.text('Retake photos'), findsOneWidget);
    expect(tester.getTopLeft(submitButton).dy, beforeScroll);
    expect(
      tester.getTopLeft(find.text('Scroll content')).dy,
      lessThan(markerBeforeScroll),
    );
  });

  testWidgets(
    'new project capture action remains visible above the screen edge',
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      await AppPreferences.initialize();

      await tester.pumpWidget(const MaterialApp(home: NewProjectScreen()));

      final action = tester.getRect(find.text('Start Capture'));
      expect(action.bottom, lessThanOrEqualTo(800));
    },
  );
}
