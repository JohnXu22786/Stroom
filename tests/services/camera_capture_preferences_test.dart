import 'package:flutter/material.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/services/camera_capture_preferences.dart';
import 'package:stroom/widgets/inline_camera_capture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('defaults to the in-app Stroom camera', () async {
    expect(await CameraCapturePreferences.read(), CameraCaptureMode.stroom);
  });

  test('persists the system camera opt-out across reads', () async {
    await CameraCapturePreferences.write(CameraCaptureMode.system);
    expect(await CameraCapturePreferences.read(), CameraCaptureMode.system);
  });

  test('unknown stored modes use the Stroom camera default', () async {
    SharedPreferences.setMockInitialValues({'camera_capture_mode': 'other'});
    expect(await CameraCapturePreferences.read(), CameraCaptureMode.stroom);
  });

  test('the embedded view is limited to mobile Stroom-camera mode', () {
    expect(
      shouldUseStroomCamera(
        CameraCaptureMode.stroom,
        platform: TargetPlatform.android,
        isWeb: false,
      ),
      isTrue,
    );
    expect(
      shouldUseStroomCamera(
        CameraCaptureMode.stroom,
        platform: TargetPlatform.iOS,
        isWeb: false,
      ),
      isTrue,
    );
    expect(
      shouldUseStroomCamera(
        CameraCaptureMode.system,
        platform: TargetPlatform.android,
        isWeb: false,
      ),
      isFalse,
    );
    expect(
      shouldUseStroomCamera(
        CameraCaptureMode.stroom,
        platform: TargetPlatform.linux,
        isWeb: false,
      ),
      isFalse,
    );
    expect(
      shouldUseStroomCamera(
        CameraCaptureMode.stroom,
        platform: TargetPlatform.android,
        isWeb: true,
      ),
      isFalse,
    );
  });
}
