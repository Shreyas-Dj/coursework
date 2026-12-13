import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_photgrammetry/services/app_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppPreferences.initialize();
  });

  test(
    'capture preferences persist and restore their configured values',
    () async {
      expect(AppPreferences.showGridOverlay, isTrue);
      expect(AppPreferences.photoCountReminderEnabled, isTrue);
      expect(AppPreferences.photoCountReminder, 30);

      await AppPreferences.setShowGridOverlay(false);
      await AppPreferences.setPhotoCountReminderEnabled(false);
      await AppPreferences.setPhotoCountReminder(40);

      expect(AppPreferences.showGridOverlay, isFalse);
      expect(AppPreferences.photoCountReminderEnabled, isFalse);
      expect(AppPreferences.photoCountReminder, 40);
    },
  );

  test('server connection and default scan options persist', () async {
    await AppPreferences.setServerBaseUrl('http://10.0.0.7:8000');
    await AppPreferences.setDefaultObjectSize('Large');
    await AppPreferences.setDefaultOutputFormat('GLB');
    await AppPreferences.setDefaultMeshDensity('High');

    expect(AppPreferences.serverBaseUrl, 'http://10.0.0.7:8000');
    expect(AppPreferences.defaultObjectSize, 'Large');
    expect(AppPreferences.defaultOutputFormat, 'GLB');
    expect(AppPreferences.defaultMeshDensity, 'High');
  });
}
