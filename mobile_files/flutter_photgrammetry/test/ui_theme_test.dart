import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_photgrammetry/main.dart';

void main() {
  test('app theme is square-edged, monospace, and uses the lime accent', () {
    final theme = PhotogrammetryApp.appTheme;

    expect(theme.textTheme.bodyMedium?.fontFamily, 'monospace');
    expect(theme.colorScheme.primary, const Color(0xFFC6F36A));
    expect(
      theme.elevatedButtonTheme.style?.shape?.resolve({}),
      const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
    );
  });
}
