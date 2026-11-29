package id.flutter.flutter_background_service;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.robolectric.Shadows.shadowOf;

import android.os.Looper;

import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.Robolectric;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.android.controller.ServiceController;

import io.flutter.embedding.engine.FlutterEngine;

import java.util.concurrent.TimeUnit;

@RunWith(RobolectricTestRunner.class)
public class BackgroundServiceStartupRecoveryTest {
    @Test
    public void failedEngineStartupClearsRunningStateAndRetriesOnlyWithinBound() {
        TestBackgroundService.engineCreationAttempts = 0;
        ServiceController<TestBackgroundService> controller = Robolectric
                .buildService(TestBackgroundService.class)
                .create();
        TestBackgroundService service = controller.get();

        try {
            assertFalse("failed engine startup must clear the running state", service.isRunning.get());
            assertEquals("initial startup should be attempted once", 1, TestBackgroundService.engineCreationAttempts);

            shadowOf(Looper.getMainLooper()).idleFor(15, TimeUnit.SECONDS);

            assertFalse("exhausted retries must leave the service stopped", service.isRunning.get());
            assertEquals("startup retries must be bounded", 3, TestBackgroundService.engineCreationAttempts);
            assertEquals("exhausting retries must request service shutdown", 1, service.stopRequests);
        } finally {
            new Config(service).setManuallyStopped(true);
            controller.destroy();
        }
    }

    private static final class TestBackgroundService extends BackgroundService {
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
        }
    }
}
