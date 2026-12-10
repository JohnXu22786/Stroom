package id.flutter.flutter_background_service;

import android.annotation.SuppressLint;
import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.os.Build;


public class BootReceiver extends BroadcastReceiver {
    @SuppressLint("WakelockTimeout")
    @Override
    public void onReceive(Context context, Intent intent) {
        if (Intent.ACTION_MY_PACKAGE_REPLACED.equals(intent.getAction()) || Intent.ACTION_BOOT_COMPLETED.equals(intent.getAction()) || "android.intent.action.QUICKBOOT_POWERON".equals(intent.getAction())) {
            final Config config = new Config(context);
            boolean autoStart = config.isAutoStartOnBoot();
            if (autoStart) {
                boolean acquiredWakeLock = false;
                if (BackgroundService.lockStatic == null) {
                    BackgroundService.getLock(context).acquire();
                    acquiredWakeLock = true;
                }

                try {
                    final Intent serviceIntent = new Intent(context, BackgroundService.class);
                    final ComponentName startedService;
                    if (config.isForeground() && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        startedService = context.startForegroundService(serviceIntent);
                    } else {
                        startedService = context.startService(serviceIntent);
                    }
                    if (startedService == null && acquiredWakeLock) {
                        BackgroundService.releaseLock();
                    }
                } catch (RuntimeException exception) {
                    if (acquiredWakeLock) {
                        BackgroundService.releaseLock();
                    }
                    throw exception;
                }
            }
        }
    }
}
