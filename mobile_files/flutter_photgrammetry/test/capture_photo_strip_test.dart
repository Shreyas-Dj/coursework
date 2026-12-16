import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_photgrammetry/screens/capture_screen.dart';

void main() {
  testWidgets('capture photo strip scrolls through all photos', (tester) async {
    final photos = [
      for (var index = 0; index < 8; index++) XFile('/tmp/photo-$index.jpg'),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 320,
              child: CapturePhotoStrip(
                photos: photos,
                onPhotoTap: (_) {},
                onReviewTap: () {},
              ),
            ),
          ),
        ),
      ),
    );

    final listView = tester.widget<ListView>(find.byType(ListView));
    expect(listView.scrollDirection, Axis.horizontal);
    expect(find.byKey(const ValueKey('/tmp/photo-7.jpg')), findsNothing);

    await tester.drag(find.byType(ListView), const Offset(-500, 0));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('/tmp/photo-7.jpg')), findsOneWidget);
  });

  testWidgets('review action has its own button area', (tester) async {
    var reviewTapped = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CapturePhotoStrip(
            photos: [XFile('/tmp/photo.jpg')],
            onPhotoTap: (_) {},
            onReviewTap: () => reviewTapped = true,
          ),
        ),
      ),
    );

    await tester.tap(find.text('Review'));
    expect(reviewTapped, isTrue);
  });
}
