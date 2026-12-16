import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_photgrammetry/screens/capture_screen.dart';

void main() {
  testWidgets(
    'camera preview keeps its ratio and crops to fill the viewfinder',
    (tester) async {
      const previewKey = Key('aspect-ratio-preview');

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 300,
              height: 500,
              child: CameraPreviewFrame(
                aspectRatio: 4 / 3,
                child: ColoredBox(key: previewKey, color: Colors.black),
              ),
            ),
          ),
        ),
      );

      final previewSize = tester.getSize(find.byKey(previewKey));
      expect(previewSize.width / previewSize.height, closeTo(4 / 3, 0.001));
      expect(previewSize.width, greaterThan(300));
      expect(previewSize.height, 500);
      expect(
        tester.getSize(find.byType(CameraPreviewFrame)),
        const Size(300, 500),
      );
    },
  );
}
