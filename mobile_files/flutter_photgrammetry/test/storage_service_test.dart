import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_photgrammetry/services/app_preferences.dart';
import 'package:flutter_photgrammetry/services/storage_service.dart';

void main() {
  late Directory temporaryDirectory;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppPreferences.initialize();
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'photo-cache-test',
    );
  });

  tearDown(() async {
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  test(
    'storage usage counts and clears only app-tracked temporary photos',
    () async {
      final photo = File('${temporaryDirectory.path}/capture.jpg');
      final unrelated = File('${temporaryDirectory.path}/other-cache.bin');
      await photo.writeAsBytes(List<int>.filled(128, 1));
      await unrelated.writeAsBytes(List<int>.filled(32, 1));
      await AppPreferences.addTemporaryPhoto(photo.path);

      expect(await StorageService.temporaryPhotoBytes(), 128);
      expect(await StorageService.clearTemporaryPhotos(), 128);
      expect(await photo.exists(), isFalse);
      expect(await unrelated.exists(), isTrue);
      expect(AppPreferences.temporaryPhotoPaths, isEmpty);
    },
  );
}
