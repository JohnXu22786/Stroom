package id.flutter.flutter_background_service;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;
import static org.robolectric.Shadows.shadowOf;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyBoolean;
import static org.mockito.ArgumentMatchers.anyList;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.ArgumentMatchers.isNull;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import android.app.ActivityManager;
import android.app.AlarmManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.ContextWrapper;
import android.content.Intent;
import android.os.Build;
import android.os.Looper;
import android.os.PowerManager;

import org.junit.Test;
import org.junit.runner.RunWith;
import org.mockito.ArgumentCaptor;
import org.json.JSONObject;
import org.robolectric.Robolectric;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.android.controller.ServiceController;

import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.embedding.engine.dart.DartExecutor;
import io.flutter.embedding.engine.plugins.PluginRegistry;
import io.flutter.embedding.engine.plugins.service.ServiceControlSurface;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.JSONMethodCodec;
import io.flutter.plugin.common.MethodCall;

import java.nio.ByteBuffer;
import java.util.ArrayDeque;
import java.util.Collections;
import java.util.Queue;
import java.util.concurrent.TimeUnit;

@RunWith(RobolectricTestRunner.class)
public class BootReceiverWakeLockTest {
    @Test
    public void nullActionBroadcastDoesNotStartService() {
        Context context = RuntimeEnvironment.getApplication();
        new Config(context).setAutoStartOnBoot(true);
        int[] startCalls = new int[1];
        Context noStartContext = new ContextWrapper(context) {
            @Override
            public ComponentName startService(Intent service) {
                startCalls[0]++;
                return null;
            }
        };

        new BootReceiver().onReceive(noStartContext, new Intent());

        assertEquals("a null-action broadcast should not start the service", 0, startCalls[0]);
    }

    @Test
    public void bootStartupStartsServiceAndReleasesWakeLockWhenServiceStarts() {
        Context context = RuntimeEnvironment.getApplication();
        new Config(context).setAutoStartOnBoot(true);
        BackgroundService.lockStatic = null;

        new BootReceiver().onReceive(context, new Intent(Intent.ACTION_BOOT_COMPLETED));

        Intent startedService = shadowOf(RuntimeEnvironment.getApplication()).getNextStartedService();
        assertNotNull("boot should start the background service", startedService);
        PowerManager.WakeLock bootWakeLock = BackgroundService.getLock(context);
        assertTrue("receiver should hold the wake lock until service startup", bootWakeLock.isHeld());

        try {
            Robolectric.buildService(TestBackgroundService.class).create();

            assertFalse("service startup should release the boot wake lock", bootWakeLock.isHeld());
        } finally {
            if (BackgroundService.lockStatic != null && BackgroundService.lockStatic.isHeld()) {
                BackgroundService.lockStatic.release();
            }
            BackgroundService.lockStatic = null;
        }
    }

    @Test
    public void bootStartFailureReleasesWakeLockAndPropagatesFailure() {
        Context context = RuntimeEnvironment.getApplication();
        new Config(context).setAutoStartOnBoot(true);
        BackgroundService.lockStatic = null;
        PowerManager.WakeLock[] acquiredWakeLock = new PowerManager.WakeLock[1];
        Context failingContext = new ContextWrapper(context) {
            @Override
            public ComponentName startService(Intent service) {
                acquiredWakeLock[0] = BackgroundService.lockStatic;
                throw new IllegalStateException("service start failed");
            }
        };

        try {
            new BootReceiver().onReceive(failingContext, new Intent(Intent.ACTION_BOOT_COMPLETED));
            fail("boot should propagate a failed service start");
        } catch (IllegalStateException exception) {
            assertEquals("service start failed", exception.getMessage());
        } finally {
            BackgroundService.lockStatic = null;
        }

        assertNotNull("receiver should acquire a wake lock before startup", acquiredWakeLock[0]);
        assertFalse("a failed service start should release the wake lock", acquiredWakeLock[0].isHeld());
    }

    @Test
    public void bootStartThatIsNotQueuedReleasesWakeLock() {
        Context context = RuntimeEnvironment.getApplication();
        new Config(context).setAutoStartOnBoot(true);
        BackgroundService.lockStatic = null;
        PowerManager.WakeLock[] acquiredWakeLock = new PowerManager.WakeLock[1];
        Context unavailableContext = new ContextWrapper(context) {
            @Override
            public ComponentName startService(Intent service) {
                acquiredWakeLock[0] = BackgroundService.lockStatic;
                return null;
            }
        };

        new BootReceiver().onReceive(unavailableContext, new Intent(Intent.ACTION_BOOT_COMPLETED));

        assertNotNull("receiver should acquire a wake lock before startup", acquiredWakeLock[0]);
        assertFalse("an unqueued service start should release the wake lock", acquiredWakeLock[0].isHeld());
        BackgroundService.lockStatic = null;
    }

    @Test
    @org.robolectric.annotation.Config(sdk = Build.VERSION_CODES.O)
    public void foregroundBootStartThatIsNotQueuedReleasesWakeLock() {
        Context context = RuntimeEnvironment.getApplication();
        Config config = new Config(context);
        config.setAutoStartOnBoot(true);
        config.setIsForeground(true);
        BackgroundService.lockStatic = null;
        PowerManager.WakeLock[] acquiredWakeLock = new PowerManager.WakeLock[1];
        ContextWrapper unavailableContext = new ContextWrapper(context) {
            @Override
            public ComponentName startForegroundService(Intent service) {
                acquiredWakeLock[0] = BackgroundService.lockStatic;
                return null;
            }
        };

        new BootReceiver().onReceive(unavailableContext, new Intent(Intent.ACTION_BOOT_COMPLETED));

        assertNotNull("receiver should acquire a wake lock before foreground startup", acquiredWakeLock[0]);
        assertFalse("an unqueued foreground service start should release the wake lock", acquiredWakeLock[0].isHeld());
        BackgroundService.lockStatic = null;
    }

    @Test
    public void serviceStartupReleasesWakeLockWhenWatchdogQueueFails() {
        Context context = RuntimeEnvironment.getApplication();
        new Config(context).setAutoStartOnBoot(true);
        BackgroundService.lockStatic = null;
        new BootReceiver().onReceive(context, new Intent(Intent.ACTION_BOOT_COMPLETED));
        PowerManager.WakeLock bootWakeLock = BackgroundService.getLock(context);
        assertTrue("boot should hold its wake lock until service startup", bootWakeLock.isHeld());
        TestBackgroundService.failOnWatchdogEnqueue = true;

        try {
            try {
                Robolectric.buildService(TestBackgroundService.class).create();
                fail("service startup should propagate a watchdog queue failure");
            } catch (IllegalStateException exception) {
                assertEquals("watchdog queue failed", exception.getMessage());
            }

            assertFalse("failed service startup should release the boot wake lock", bootWakeLock.isHeld());
        } finally {
            TestBackgroundService.failOnWatchdogEnqueue = false;
            if (BackgroundService.lockStatic != null && BackgroundService.lockStatic.isHeld()) {
                BackgroundService.lockStatic.release();
            }
            BackgroundService.lockStatic = null;
        }
    }

    @Test
    public void failedSecondBootStartDoesNotReleaseFirstBroadcastWakeLock() {
        Context context = RuntimeEnvironment.getApplication();
        new Config(context).setAutoStartOnBoot(true);
        BackgroundService.lockStatic = null;
        int[] startCalls = new int[1];
        Context firstStartQueuedThenUnavailable = new ContextWrapper(context) {
            @Override
            public ComponentName startService(Intent service) {
                startCalls[0]++;
                if (startCalls[0] == 1) {
                    return new ComponentName(context, BackgroundService.class);
                }
                if (startCalls[0] == 2) {
                    throw new IllegalStateException("second service start failed");
                }
                return null;
            }
        };

        try {
            new BootReceiver().onReceive(firstStartQueuedThenUnavailable, new Intent(Intent.ACTION_BOOT_COMPLETED));
            PowerManager.WakeLock firstWakeLock = BackgroundService.lockStatic;
            assertNotNull("first boot should acquire a wake lock", firstWakeLock);
            assertTrue("first boot should keep its wake lock while startup is pending", firstWakeLock.isHeld());

            try {
                new BootReceiver().onReceive(firstStartQueuedThenUnavailable, new Intent(Intent.ACTION_BOOT_COMPLETED));
                fail("boot should propagate a failed second service start");
            } catch (IllegalStateException exception) {
                assertEquals("second service start failed", exception.getMessage());
            }

            assertTrue("a failed second start must not release the first boot lock", firstWakeLock.isHeld());
            new BootReceiver().onReceive(firstStartQueuedThenUnavailable, new Intent(Intent.ACTION_BOOT_COMPLETED));
            assertTrue("a second unqueued start must not release the first boot lock", firstWakeLock.isHeld());
            Robolectric.buildService(TestBackgroundService.class).create();
            assertFalse("service startup should release the first boot lock", firstWakeLock.isHeld());
        } finally {
            if (BackgroundService.lockStatic != null && BackgroundService.lockStatic.isHeld()) {
                BackgroundService.lockStatic.release();
            }
            BackgroundService.lockStatic = null;
        }
    }

    @Test
    public void failedEngineStartupClearsRunningStateRetriesWithinBoundAndStopsService() {
        TestStartupRecoveryService.engineCreationAttempts = 0;
        ServiceController<TestStartupRecoveryService> controller = Robolectric
                .buildService(TestStartupRecoveryService.class)
                .create();
        TestStartupRecoveryService service = controller.get();

        try {
            assertFalse("failed engine startup must clear the running state", service.isRunning.get());
            assertEquals("initial startup should be attempted once", 1, TestStartupRecoveryService.engineCreationAttempts);

            shadowOf(Looper.getMainLooper()).idleFor(15, TimeUnit.SECONDS);

            assertFalse("exhausted retries must leave the service stopped", service.isRunning.get());
            assertEquals("startup retries must be bounded", 3, TestStartupRecoveryService.engineCreationAttempts);
            assertEquals("exhausting retries must request service shutdown", 1, service.stopRequests);
        } finally {
            controller.destroy();
        }

        assertTrue("exhausting startup retries must persist the stopped state",
                new Config(service).isManuallyStopped());
        AlarmManager alarmManager = (AlarmManager) service.getSystemService(Context.ALARM_SERVICE);
        assertTrue("exhausting startup retries must not leave a watchdog alarm",
                shadowOf(alarmManager).getScheduledAlarms().isEmpty());
    }

    @Test
    public void watchdogHealthCheckRestartsUnresponsiveIsolateAndRestoresCallbacks() {
        EngineFixture originalEngine = mockEngine();
        EngineFixture replacementEngine = mockEngine();
        TestIsolateRecoveryService.engines.clear();
        TestIsolateRecoveryService.engines.add(originalEngine.engine);
        TestIsolateRecoveryService.engines.add(replacementEngine.engine);
        TestIsolateRecoveryService.engineCreationAttempts = 0;
        ServiceController<TestIsolateRecoveryService> controller = Robolectric
                .buildService(TestIsolateRecoveryService.class)
                .create();
        TestIsolateRecoveryService service = controller.get();

        try {
            assertEquals("initial startup should create one engine", 1, TestIsolateRecoveryService.engineCreationAttempts);
            verify(originalEngine.dartExecutor).executeDartEntrypoint(any(DartExecutor.DartEntrypoint.class), anyList());
            verify(originalEngine.messenger).setMessageHandler(
                    eq("id.flutter/background_service_android_bg"), any(BinaryMessenger.BinaryMessageHandler.class));

            // The Dart handler may not be registered yet when a start request arrives.
            service.notImplementedHealthChecks = 1;
            service.runService();
            shadowOf(Looper.getMainLooper()).idleFor(250, TimeUnit.MILLISECONDS);
            assertEquals("a responsive Dart isolate should keep its current engine", 1, TestIsolateRecoveryService.engineCreationAttempts);

            // The Dart isolate has now exited and does not answer the health check.
            service.respondToHealthCheck = false;
            Context context = service.getApplicationContext();
            ActivityManager activityManager = (ActivityManager) context.getSystemService(Context.ACTIVITY_SERVICE);
            ActivityManager.RunningServiceInfo runningService = new ActivityManager.RunningServiceInfo();
            runningService.service = new ComponentName(context, BackgroundService.class);
            shadowOf(activityManager).setServices(Collections.singletonList(runningService));
            final Intent[] watchdogCommand = new Intent[1];
            ContextWrapper watchdogContext = new ContextWrapper(context) {
                @Override
                public Context getApplicationContext() {
                    return this;
                }

                @Override
                public ComponentName startService(Intent intent) {
                    watchdogCommand[0] = intent;
                    service.onStartCommand(intent, 0, 0);
                    return new ComponentName(context, BackgroundService.class);
                }
            };
            new WatchdogReceiver().onReceive(
                    watchdogContext,
                    new Intent("id.flutter.background_service.RESPAWN"));
            assertNotNull("watchdog should issue a command to the still-running service", watchdogCommand[0]);
            assertEquals("the watchdog command should request an isolate health check",
                    BackgroundService.ACTION_CHECK_HEALTH, watchdogCommand[0].getAction());
            shadowOf(Looper.getMainLooper()).idleFor(5, TimeUnit.SECONDS);

            assertEquals("a health-check timeout should create a replacement engine", 2, TestIsolateRecoveryService.engineCreationAttempts);
            assertTrue("replacement startup should restore the running state", service.isRunning.get());
            verify(originalEngine.serviceControlSurface).detachFromService();
            verify(originalEngine.engine).destroy();
            verify(replacementEngine.serviceControlSurface).attachToService(eq(service), isNull(), anyBoolean());
            verify(replacementEngine.dartExecutor).executeDartEntrypoint(any(DartExecutor.DartEntrypoint.class), anyList());
            verify(replacementEngine.messenger, times(1)).setMessageHandler(
                    eq("id.flutter/background_service_android_bg"), any(BinaryMessenger.BinaryMessageHandler.class));

            service.receiveData(new JSONObject());
            shadowOf(Looper.getMainLooper()).idle();
            ArgumentCaptor<ByteBuffer> callbackMessage = ArgumentCaptor.forClass(ByteBuffer.class);
            verify(replacementEngine.messenger).send(
                    eq("id.flutter/background_service_android_bg"), callbackMessage.capture(), isNull());
            callbackMessage.getValue().rewind();
            MethodCall callback = JSONMethodCodec.INSTANCE.decodeMethodCall(callbackMessage.getValue());
            assertEquals("onReceiveData", callback.method);

            new Config(service).setManuallyStopped(true);
            service.onStartCommand(new Intent().setAction(BackgroundService.ACTION_CHECK_HEALTH), 0, 0);
            assertEquals("a queued watchdog command must not override manual stop", 2,
                    TestIsolateRecoveryService.engineCreationAttempts);

            TestIsolateRecoveryService.engines.clear();
            TestIsolateRecoveryService.engineCreationAttempts = 0;
            ServiceController<TestIsolateRecoveryService> queuedHealthCheckController = Robolectric
                    .buildService(TestIsolateRecoveryService.class)
                    .create();
            try {
                TestIsolateRecoveryService recreatedService = queuedHealthCheckController.get();
                assertEquals("a health-check start after manual stop must not start an engine during onCreate",
                        0, TestIsolateRecoveryService.engineCreationAttempts);
                recreatedService.onStartCommand(
                        new Intent().setAction(BackgroundService.ACTION_CHECK_HEALTH), 0, 0);
                assertEquals("a queued health-check start must not clear manual stop or restart the engine",
                        0, TestIsolateRecoveryService.engineCreationAttempts);
                assertTrue("manual-stop state should survive a queued health-check start",
                        new Config(recreatedService).isManuallyStopped());
            } finally {
                queuedHealthCheckController.destroy();
                WatchdogReceiver.remove(service.getApplicationContext());
                new Config(service).setManuallyStopped(false);
            }
        } finally {
            new Config(service).setManuallyStopped(true);
            controller.destroy();
        }
    }

    private static EngineFixture mockEngine() {
        FlutterEngine engine = mock(FlutterEngine.class);
        DartExecutor dartExecutor = mock(DartExecutor.class);
        PluginRegistry plugins = mock(PluginRegistry.class);
        ServiceControlSurface serviceControlSurface = mock(ServiceControlSurface.class);
        BinaryMessenger messenger = mock(BinaryMessenger.class);

        when(engine.getDartExecutor()).thenReturn(dartExecutor);
        when(engine.getPlugins()).thenReturn(plugins);
        when(engine.getServiceControlSurface()).thenReturn(serviceControlSurface);
        when(dartExecutor.getBinaryMessenger()).thenReturn(messenger);

        return new EngineFixture(engine, dartExecutor, serviceControlSurface, messenger);
    }

    private static final class EngineFixture {
        private final FlutterEngine engine;
        private final DartExecutor dartExecutor;
        private final ServiceControlSurface serviceControlSurface;
        private final BinaryMessenger messenger;

        private EngineFixture(FlutterEngine engine, DartExecutor dartExecutor, ServiceControlSurface serviceControlSurface, BinaryMessenger messenger) {
            this.engine = engine;
            this.dartExecutor = dartExecutor;
            this.serviceControlSurface = serviceControlSurface;
            this.messenger = messenger;
        }
    }

    private static final class TestStartupRecoveryService extends BackgroundService {
        private static int engineCreationAttempts;
        private int stopRequests;

        @Override
        protected String initializeFlutter() {
            // Keep the failure deterministic and focused on engine startup.
            return "";
        }

        @Override
        protected FlutterEngine createBackgroundEngine() {
            engineCreationAttempts++;
            if (engineCreationAttempts == 1) {
                throw new UnsatisfiedLinkError("engine unavailable");
            }
            throw new IllegalStateException("engine startup failed");
        }

        @Override
        protected void enqueueWatchdog() {
            // Keep this test focused on the bounded in-process startup retry.
        }

        @Override
        protected void stopServiceAfterStartupFailure() {
            stopRequests++;
            WatchdogReceiver.enqueue(this);
            super.stopServiceAfterStartupFailure();
        }
    }

    private static final class TestIsolateRecoveryService extends BackgroundService {
        private static final Queue<FlutterEngine> engines = new ArrayDeque<>();
        private static int engineCreationAttempts;
        private boolean respondToHealthCheck = true;
        private int notImplementedHealthChecks;

        @Override
        protected String initializeFlutter() {
            return "";
        }

        @Override
        protected void checkDartIsolateHealth(io.flutter.plugin.common.MethodChannel.Result result) {
            if (notImplementedHealthChecks > 0) {
                notImplementedHealthChecks--;
                result.notImplemented();
                return;
            }
            if (!respondToHealthCheck) {
                return;
            }
            result.success(null);
        }

        @Override
        protected FlutterEngine createBackgroundEngine() {
            engineCreationAttempts++;
            return engines.remove();
        }

        @Override
        protected void enqueueWatchdog() {
            // Keep this test focused on the isolate recovery request.
        }
    }

    private static final class TestBackgroundService extends BackgroundService {
        private static boolean failOnWatchdogEnqueue;

        @Override
        protected void enqueueWatchdog() {
            if (failOnWatchdogEnqueue) {
                throw new IllegalStateException("watchdog queue failed");
            }
        }

        @Override
        protected void runService() {
            // Keep this lifecycle test focused on service startup and wake-lock ownership.
        }
    }
}
