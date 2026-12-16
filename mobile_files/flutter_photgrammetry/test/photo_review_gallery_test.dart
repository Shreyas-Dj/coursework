import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_photgrammetry/screens/capture_screen.dart';

void main() {
  testWidgets('gallery shows each photo and returns the selected photo', (
    tester,
  ) async {
    final photos = [
      XFile('/tmp/photo-1.jpg'),
      XFile('/tmp/photo-2.jpg'),
      XFile('/tmp/photo-3.jpg'),
      XFile('/tmp/photo-4.jpg'),
    ];
    XFile? selectedPhoto;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PhotoReviewGallery(
            photos: photos,
            onPhotoTap: (photo) => selectedPhoto = photo,
          ),
        ),
      ),
    );

    for (var index = 1; index <= photos.length; index++) {
      expect(find.text('Photo $index'), findsOneWidget);
    }

    await tester.tap(find.text('Photo 3'));
    expect(selectedPhoto, same(photos[2]));
  });
}
