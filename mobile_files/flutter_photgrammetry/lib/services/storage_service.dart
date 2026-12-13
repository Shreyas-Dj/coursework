import 'dart:io';

import 'app_preferences.dart';

class StorageService {
  StorageService._();

  static Future<int> temporaryPhotoBytes() async {
    var totalBytes = 0;
    final missingPaths = <String>[];
    for (final path in AppPreferences.temporaryPhotoPaths) {
      final file = File(path);
      if (!await file.exists()) {
        missingPaths.add(path);
        continue;
      }
      totalBytes += await file.length();
    }
    if (missingPaths.isNotEmpty) {
      await AppPreferences.forgetTemporaryPhotos(missingPaths);
    }
    return totalBytes;
  }

  static Future<int> clearTemporaryPhotos({Iterable<String>? paths}) async {
    final trackedPaths = AppPreferences.temporaryPhotoPaths.toSet();
    final pathsToClear = paths == null
        ? trackedPaths
        : paths.toSet().intersection(trackedPaths);
    final clearedPaths = <String>[];
    var deletedBytes = 0;

    for (final path in pathsToClear) {
      final file = File(path);
      if (!await file.exists()) {
        clearedPaths.add(path);
        continue;
      }
      deletedBytes += await file.length();
      await file.delete();
      clearedPaths.add(path);
    }

    await AppPreferences.forgetTemporaryPhotos(clearedPaths);
    return deletedBytes;
  }
}
