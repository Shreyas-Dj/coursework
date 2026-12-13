import 'package:shared_preferences/shared_preferences.dart';

class AppPreferences {
  AppPreferences._();

  static const _serverUrlKey = 'server_base_url';
  static const _objectSizeKey = 'default_object_size';
  static const _outputFormatKey = 'default_output_format';
  static const _meshDensityKey = 'default_mesh_density';
  static const _photoReminderEnabledKey = 'photo_count_reminder_enabled';
  static const _photoReminderCountKey = 'photo_count_reminder';
  static const _gridOverlayKey = 'show_grid_overlay';
  static const _temporaryPhotosKey = 'temporary_photo_paths';

  static const _environmentBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8000',
  );

  static SharedPreferences? _preferences;

  static Future<void> initialize() async {
    _preferences ??= await SharedPreferences.getInstance();
  }

  static SharedPreferences get _store {
    final preferences = _preferences;
    if (preferences == null) {
      throw StateError('AppPreferences.initialize() must be called first.');
    }
    return preferences;
  }

  static String get serverBaseUrl =>
      _store.getString(_serverUrlKey) ?? _environmentBaseUrl;

  static String get defaultObjectSize =>
      _store.getString(_objectSizeKey) ?? 'Medium';

  static String get defaultOutputFormat =>
      _store.getString(_outputFormatKey) ?? 'OBJ';

  static String get defaultMeshDensity =>
      _store.getString(_meshDensityKey) ?? 'Medium';

  static bool get photoCountReminderEnabled =>
      _store.getBool(_photoReminderEnabledKey) ?? true;

  static int get photoCountReminder =>
      _store.getInt(_photoReminderCountKey) ?? 30;

  static bool get showGridOverlay => _store.getBool(_gridOverlayKey) ?? true;

  static List<String> get temporaryPhotoPaths =>
      _store.getStringList(_temporaryPhotosKey) ?? <String>[];

  static Future<void> setServerBaseUrl(String value) =>
      _store.setString(_serverUrlKey, value.trim());

  static Future<void> setDefaultObjectSize(String value) =>
      _store.setString(_objectSizeKey, value);

  static Future<void> setDefaultOutputFormat(String value) =>
      _store.setString(_outputFormatKey, value);

  static Future<void> setDefaultMeshDensity(String value) =>
      _store.setString(_meshDensityKey, value);

  static Future<void> setPhotoCountReminderEnabled(bool value) =>
      _store.setBool(_photoReminderEnabledKey, value);

  static Future<void> setPhotoCountReminder(int value) =>
      _store.setInt(_photoReminderCountKey, value.clamp(5, 200).toInt());

  static Future<void> setShowGridOverlay(bool value) =>
      _store.setBool(_gridOverlayKey, value);

  static Future<void> addTemporaryPhoto(String path) async {
    final paths = temporaryPhotoPaths;
    if (!paths.contains(path)) {
      paths.add(path);
      await _store.setStringList(_temporaryPhotosKey, paths);
    }
  }

  static Future<void> forgetTemporaryPhotos(
    Iterable<String> pathsToForget,
  ) async {
    final paths = temporaryPhotoPaths;
    final pathsToRemove = pathsToForget.toSet();
    paths.removeWhere(pathsToRemove.contains);
    if (paths.isEmpty) {
      await _store.remove(_temporaryPhotosKey);
    } else {
      await _store.setStringList(_temporaryPhotosKey, paths);
    }
  }
}
