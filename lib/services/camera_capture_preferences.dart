import 'package:shared_preferences/shared_preferences.dart';

enum CameraCaptureMode { stroom, system }

class CameraCapturePreferences {
  CameraCapturePreferences._();

  static const key = 'camera_capture_mode';

  static Future<CameraCaptureMode> read() async {
    final value = (await SharedPreferences.getInstance()).getString(key);
    return value == CameraCaptureMode.system.name
        ? CameraCaptureMode.system
        : CameraCaptureMode.stroom;
  }

  static Future<void> write(CameraCaptureMode mode) async {
    await (await SharedPreferences.getInstance()).setString(key, mode.name);
  }
}
