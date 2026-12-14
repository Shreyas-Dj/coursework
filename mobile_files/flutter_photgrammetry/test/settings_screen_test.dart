import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_photgrammetry/screens/settings_screen.dart';
import 'package:flutter_photgrammetry/services/app_preferences.dart';
import 'package:flutter_photgrammetry/services/photogrammetry_api.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppPreferences.initialize();
  });

  testWidgets('settings opens the separate server connection configuration', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));

    await tester.tap(find.text('Server connection').first);
    await tester.pumpAndSettle();

    expect(find.text('Save connection'), findsOneWidget);
    expect(find.text('Test connection'), findsOneWidget);
  });

  testWidgets('saving server settings updates active API clients', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.tap(find.text('Server connection').first);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), 'http://10.0.0.7:8000/');
    await tester.tap(find.text('Save connection'));
    await tester.pumpAndSettle();

    expect(AppPreferences.serverBaseUrl, 'http://10.0.0.7:8000');
    expect(PhotogrammetryApi().baseUrl, 'http://10.0.0.7:8000');
  });
  testWidgets('settings exposes scan, capture, storage, and help controls', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));

    expect(find.text('Default scan options'), findsOneWidget);
    expect(find.text('Capture preferences'), findsOneWidget);
    expect(find.text('Grid overlay'), findsOneWidget);
    expect(find.text('Storage'), findsOneWidget);
    expect(find.text('Help & about'), findsOneWidget);
    expect(find.text('Clear temporary photos/cache'), findsOneWidget);
  });
}
