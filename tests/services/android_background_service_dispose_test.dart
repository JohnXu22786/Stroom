import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_background_service_android/flutter_background_service_android.dart';
import 'package:flutter_background_service_platform_interface/flutter_background_service_platform_interface.dart';

void _onStart(ServiceInstance service) {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'dispose stops both incoming channels before closing the event stream',
    () async {
      const methodChannel = MethodChannel(
        'id.flutter/background_service/android/method',
        JSONMethodCodec(),
      );
      const eventChannel = 'id.flutter/background_service/android/event';
      const eventCodec = JSONMethodCodec();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final service = FlutterBackgroundServiceAndroid();
      addTearDown(() {
        messenger.setMockMethodCallHandler(methodChannel, null);
        messenger.setMockMessageHandler(eventChannel, null);
      });

      messenger.setMockMethodCallHandler(methodChannel, (call) async {
        if (call.method == 'configure') return true;
        return null;
      });
      messenger.setMockMessageHandler(eventChannel, (message) async {
        if (message == null) return eventCodec.encodeSuccessEnvelope(null);
        return eventCodec.encodeSuccessEnvelope(null);
      });
      await service.configure(
        iosConfiguration: IosConfiguration(),
        androidConfiguration: AndroidConfiguration(
          onStart: _onStart,
          isForegroundMode: false,
        ),
      );
      final receivedEvents = <Map<String, dynamic>?>[];
      final subscription = service.on('event').listen(receivedEvents.add);
      await messenger.handlePlatformMessage(
        eventChannel,
        eventCodec.encodeSuccessEnvelope({
          'method': 'event',
          'args': {'beforeDispose': true},
        }),
        (_) {},
      );
      expect(receivedEvents, [
        {'beforeDispose': true},
      ]);
      await subscription.cancel();
      service.dispose();
      await Future<void>.delayed(Duration.zero);
      service.dispose();
      final methodResponse = await messenger.handlePlatformMessage(
        methodChannel.name,
        methodChannel.codec.encodeMethodCall(
          const MethodCall('onReceiveData', {'method': 'event', 'args': null}),
        ),
        (_) {},
      );
      final eventResponse = await messenger.handlePlatformMessage(
        eventChannel,
        eventCodec.encodeSuccessEnvelope({'method': 'event', 'args': null}),
        (_) {},
      );
      expect(methodResponse, isNull);
      expect(eventResponse, isNull);
      await expectLater(
        service.configure(
          iosConfiguration: IosConfiguration(),
          androidConfiguration: AndroidConfiguration(
            onStart: _onStart,
            isForegroundMode: false,
          ),
        ),
        throwsStateError,
      );
    },
  );
}
