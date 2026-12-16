import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_photgrammetry/screens/settings_screen.dart';
import 'package:flutter_photgrammetry/services/app_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppPreferences.initialize();
  });

  testWidgets('output format dropdown has no white outline', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));

    final dropdown = find.byWidgetPredicate(
      (widget) => widget is DropdownButton<String> && widget.value == 'OBJ',
    );
    expect(dropdown, findsOneWidget);

    final containerAncestors = tester.widgetList<Container>(
      find.ancestor(of: dropdown, matching: find.byType(Container)),
    );
    final whiteOutlines = containerAncestors.where((container) {
      final decoration = container.decoration;
      return decoration is BoxDecoration &&
          decoration.border?.top.color == const Color(0xFFF1F3EC);
    });
    expect(whiteOutlines, isEmpty);
  });
}
