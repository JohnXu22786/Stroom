package id.flutter.flutter_background_service;

import static android.content.Context.ACTIVITY_SERVICE;
import static android.content.Context.ALARM_SERVICE;
import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;
import static org.robolectric.Shadows.shadowOf;

import android.app.ActivityManager;
import android.app.AlarmManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.ContextWrapper;
import android.content.Intent;

import java.util.Collections;

import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.shadows.ShadowAlarmManager;

@RunWith(RobolectricTestRunner.class)
public class WatchdogReceiverTest {
    @Test
    @org.robolectric.annotation.Config(sdk = 28)
    public void runningServiceRearmsWatchdogAndUnexpectedStopIsRestarted() {
        Context context = RuntimeEnvironment.getApplication();
        Config config = new Config(context);
        ActivityManager activityManager = (ActivityManager) context.getSystemService(ACTIVITY_SERVICE);
        AlarmManager alarmManager = (AlarmManager) context.getSystemService(ALARM_SERVICE);
        ShadowAlarmManager shadowAlarmManager = shadowOf(alarmManager);
        config.setManuallyStopped(false);
        shadowOf(activityManager).setServices(Collections.singletonList(runningBackgroundService(context)));
        new WatchdogReceiver().onReceive(context, new Intent("id.flutter.background_service.RESPAWN"));

        Intent healthCheck = shadowOf(RuntimeEnvironment.getApplication()).getNextStartedService();
        assertNotNull("a running service should receive a watchdog health-check command", healthCheck);
        assertEquals(BackgroundService.ACTION_CHECK_HEALTH, healthCheck.getAction());
        assertEquals("each watchdog firing should schedule another check while the service runs",
                1, shadowAlarmManager.getScheduledAlarms().size());
        shadowOf(activityManager).setServices(Collections.emptyList());
        new WatchdogReceiver().onReceive(context, new Intent("id.flutter.background_service.RESPAWN"));

        Intent restart = shadowOf(RuntimeEnvironment.getApplication()).getNextStartedService();
        assertNotNull("a later watchdog firing should restart a service stopped by the OS", restart);
        assertNull("a restarted service should use the ordinary startup path", restart.getAction());
        assertEquals("a restarted service should remain covered by the next watchdog check",
                1, shadowAlarmManager.getScheduledAlarms().size());
    }

    @Test
    @org.robolectric.annotation.Config(sdk = 28)
    public void manuallyStoppedServiceIsNotRestartedOrRearmed() {
        Context context = RuntimeEnvironment.getApplication();
        Config config = new Config(context);
        AlarmManager alarmManager = (AlarmManager) context.getSystemService(ALARM_SERVICE);
        config.setManuallyStopped(true);

        new WatchdogReceiver().onReceive(context, new Intent("id.flutter.background_service.RESPAWN"));

        assertNull("manual stop should prevent service restart",
                shadowOf(RuntimeEnvironment.getApplication()).getNextStartedService());
        assertTrue("manual stop should prevent watchdog rearming", shadowOf(alarmManager).getScheduledAlarms().isEmpty());
    }

    @Test
    @org.robolectric.annotation.Config(sdk = 28)
    public void unsuccessfulServiceStartKeepsWatchdogScheduled() {
        Context context = RuntimeEnvironment.getApplication();
        Config config = new Config(context);
        config.setManuallyStopped(false);
        Context unavailableContext = new ContextWrapper(context) {
            @Override
            public ComponentName startService(Intent service) {
                return null;
            }

            @Override
            public Context getApplicationContext() {
                return this;
            }
        };
        AlarmManager alarmManager = (AlarmManager) context.getSystemService(ALARM_SERVICE);

        new WatchdogReceiver().onReceive(unavailableContext, new Intent("id.flutter.background_service.RESPAWN"));

        assertTrue("a failed service start should leave a later retry scheduled",
                !shadowOf(alarmManager).getScheduledAlarms().isEmpty());
    }

    private static ActivityManager.RunningServiceInfo runningBackgroundService(Context context) {
        ActivityManager.RunningServiceInfo service = new ActivityManager.RunningServiceInfo();
        service.service = new ComponentName(context, BackgroundService.class);
        return service;
    }

}
