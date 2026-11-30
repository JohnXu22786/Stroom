package id.flutter.flutter_background_service;

import static android.os.Build.VERSION.SDK_INT;

import android.annotation.SuppressLint;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.os.Build;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.PowerManager;
import android.os.PowerManager.WakeLock;
import android.util.Log;

import androidx.annotation.NonNull;
import androidx.core.app.NotificationCompat;
import androidx.core.app.ServiceCompat;

import org.json.JSONException;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.atomic.AtomicBoolean;

import io.flutter.FlutterInjector;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.embedding.engine.dart.DartExecutor;
import io.flutter.embedding.engine.loader.FlutterLoader;
import io.flutter.plugin.common.JSONMethodCodec;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

public class BackgroundService extends Service implements MethodChannel.MethodCallHandler {
    private static final String TAG = "BackgroundService";
    private static final long STARTUP_RETRY_DELAY_MILLIS = 5000;
    private static final long DART_ISOLATE_HEALTH_CHECK_TIMEOUT_MILLIS = 5000;
    private static final long DART_ISOLATE_HEALTH_CHECK_RETRY_DELAY_MILLIS = 250;
    private static final int MAX_STARTUP_ATTEMPTS = 3;
    static final String ACTION_CHECK_HEALTH = "id.flutter.background_service.CHECK_HEALTH";
    private static final String LOCK_NAME = BackgroundService.class.getName()
            + ".Lock";
    public static volatile WakeLock lockStatic = null; // notice static
    AtomicBoolean isRunning = new AtomicBoolean(false);
    private FlutterEngine backgroundEngine;
    private MethodChannel methodChannel;
    private Config config;
    private DartExecutor.DartEntrypoint dartEntrypoint;
    private boolean isManuallyStopped = false;
    private String notificationTitle;
    private String notificationContent;
    private String notificationChannelId;
    private int notificationId;
    private String configForegroundTypes;
    private String[] foregroundTypes;
    private Handler mainHandler;
    private int startupAttempts;
    private Runnable startupRetry;
    private Runnable dartIsolateHealthCheckTimeout;
    private long dartIsolateHealthCheckGeneration;

    synchronized public static PowerManager.WakeLock getLock(Context context) {
        if (lockStatic == null) {
            PowerManager mgr = (PowerManager) context
                    .getSystemService(Context.POWER_SERVICE);
            lockStatic = mgr.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK,
                    LOCK_NAME);
            lockStatic.setReferenceCounted(true);
        }

        return lockStatic;
    }

    static synchronized void releaseLock() {
        if (lockStatic != null) {
            if (lockStatic.isHeld()) {
                lockStatic.release();
            }
            lockStatic = null;
        }
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }

    @Override
    public boolean onUnbind(Intent intent) {
        return super.onUnbind(intent);
    }

    @Override
    public void onCreate() {
        try {
            super.onCreate();

            FlutterBackgroundServicePlugin.servicePipe.addListener(listener);

            config = new Config(this);
            mainHandler = new Handler(Looper.getMainLooper());

            String notificationChannelId = config.getNotificationChannelId();
            if (notificationChannelId == null) {
                this.notificationChannelId = "FOREGROUND_DEFAULT";
                createNotificationChannel();
            } else {
                this.notificationChannelId = notificationChannelId;
            }

            notificationTitle = config.getInitialNotificationTitle();
            notificationContent = config.getInitialNotificationContent();
            notificationId = config.getForegroundNotificationId();
            configForegroundTypes = config.getForegroundServiceTypes();
            updateNotificationInfo();
            if (!config.isManuallyStopped()) {
                onStartCommand(null, -1, -1);
            }
        } finally {
            releaseLock();
        }
    }

    @Override
    public void onDestroy() {
        if (startupRetry != null) {
            mainHandler.removeCallbacks(startupRetry);
            startupRetry = null;
        }
        clearDartIsolateHealthCheck();

        if (!isManuallyStopped) {
            WatchdogReceiver.enqueue(this);
        } else {
            config.setManuallyStopped(true);
            releaseLock();
        }
        stopForeground(true);
        isRunning.set(false);

        if (backgroundEngine != null) {
            backgroundEngine.getServiceControlSurface().detachFromService();
            backgroundEngine.destroy();
            backgroundEngine = null;
        }

        FlutterBackgroundServicePlugin.servicePipe.removeListener(listener);
        methodChannel = null;
        dartEntrypoint = null;
        super.onDestroy();
    }

    private final Pipe.PipeListener listener = new Pipe.PipeListener() {
        @Override
        public void onReceived(JSONObject object) {
            receiveData(object);
        }
    };

    private void createNotificationChannel() {
        if (SDK_INT >= Build.VERSION_CODES.O) {
            CharSequence name = "Background Service";
            String description = "Executing process in background";

            int importance = NotificationManager.IMPORTANCE_LOW;
            NotificationChannel channel = new NotificationChannel(notificationChannelId, name, importance);
            channel.setDescription(description);

            NotificationManager notificationManager = getSystemService(NotificationManager.class);
            notificationManager.createNotificationChannel(channel);
        }
    }

    protected void updateNotificationInfo() {
        if (config.isForeground()) {
            String packageName = getApplicationContext().getPackageName();
            Intent i = getPackageManager().getLaunchIntentForPackage(packageName);

            int flags = PendingIntent.FLAG_CANCEL_CURRENT;
            if (SDK_INT >= Build.VERSION_CODES.S) {
                flags |= PendingIntent.FLAG_MUTABLE;
            }

            PendingIntent pi = PendingIntent.getActivity(BackgroundService.this, 11, i, flags);
            NotificationCompat.Builder mBuilder = new NotificationCompat.Builder(this, notificationChannelId)
                    .setSmallIcon(R.drawable.ic_bg_service_small)
                    .setAutoCancel(true)
                    .setOngoing(true)
                    .setContentTitle(notificationTitle)
                    .setContentText(notificationContent)
                    .setContentIntent(pi);

            try {
                foregroundTypes = null;
                if (configForegroundTypes != null && !configForegroundTypes.isEmpty()) {
                    foregroundTypes = configForegroundTypes.split(",");
                }
                Integer serviceType = ForegroundTypeMapper.getForegroundServiceType(foregroundTypes);
                ServiceCompat.startForeground(this, notificationId, mBuilder.build(), serviceType);
            } catch (SecurityException e) {
              Log.w(TAG, "Failed to start foreground service due to SecurityException - have you forgotten to request a permission? - " + e.getMessage());
            }
        }
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        if (intent != null && ACTION_CHECK_HEALTH.equals(intent.getAction())) {
            if (isManuallyStopped || config.isManuallyStopped()) {
                stopSelf();
                return START_NOT_STICKY;
            }
            runService();
            return START_NOT_STICKY;
        }

        try {
            config.setManuallyStopped(false);
            enqueueWatchdog();
            runService();
        } finally {
            // BootReceiver holds this lock until startup work has been handed off.
            releaseLock();
        }

        return START_NOT_STICKY;
    }

    protected void enqueueWatchdog() {
        WatchdogReceiver.enqueue(this);
    }

    @SuppressLint("WakelockTimeout")
    protected void runService() {
        if (startupRetry != null) {
            mainHandler.removeCallbacks(startupRetry);
            startupRetry = null;
        }

        try {
            if (isRunning.get()) {
                checkDartIsolateHealth();
                return;
            }

            if (backgroundEngine != null) {
                cleanupBackgroundEngine();
            }

            startupAttempts++;
            Log.v(TAG, "Starting flutter engine for background service");
            updateNotificationInfo();

            String appBundlePath = initializeFlutter();

            isRunning.set(true);
            backgroundEngine = createBackgroundEngine();
            final List<String> args = new ArrayList<>();
            long backgroundHandle = config.getBackgroundHandle();
            args.add(String.valueOf(backgroundHandle));

            startDartEntrypoint(appBundlePath, args);
            startupAttempts = 0;

        } catch (UnsatisfiedLinkError | RuntimeException e) {
            cleanupBackgroundEngine();
            scheduleStartupRetry();
            notificationContent = "Error " + e.getMessage();
            updateNotificationInfo();

            Log.w(TAG, "Failed to start Flutter engine: " + e.getMessage());
        }
    }

    protected void startDartEntrypoint(String appBundlePath, List<String> args) {
        // remove FlutterBackgroundServicePlugin (because its only for UI)
        backgroundEngine.getPlugins().remove(FlutterBackgroundServicePlugin.class);

        backgroundEngine.getServiceControlSurface().attachToService(BackgroundService.this, null, config.isForeground());

        methodChannel = new MethodChannel(backgroundEngine.getDartExecutor().getBinaryMessenger(), "id.flutter/background_service_android_bg", JSONMethodCodec.INSTANCE);
        methodChannel.setMethodCallHandler(this);

        dartEntrypoint = new DartExecutor.DartEntrypoint(appBundlePath, "package:flutter_background_service_android/flutter_background_service_android.dart", "entrypoint");
        backgroundEngine.getDartExecutor().executeDartEntrypoint(dartEntrypoint, args);
    }

    private void checkDartIsolateHealth() {
        if (dartIsolateHealthCheckTimeout != null) {
            return;
        }

        FlutterEngine checkedEngine = backgroundEngine;
        long checkGeneration = ++dartIsolateHealthCheckGeneration;
        Runnable timeout = () -> finishDartIsolateHealthCheck(checkedEngine, checkGeneration, false);
        dartIsolateHealthCheckTimeout = timeout;
        mainHandler.postDelayed(timeout, DART_ISOLATE_HEALTH_CHECK_TIMEOUT_MILLIS);

        sendDartIsolateHealthCheck(checkedEngine, checkGeneration);
    }

    private void sendDartIsolateHealthCheck(FlutterEngine checkedEngine, long checkGeneration) {
        if (dartIsolateHealthCheckGeneration != checkGeneration || dartIsolateHealthCheckTimeout == null) {
            return;
        }

        try {
            checkDartIsolateHealth(new MethodChannel.Result() {
                @Override
                public void success(Object result) {
                    finishDartIsolateHealthCheck(checkedEngine, checkGeneration, true);
                }

                @Override
                public void error(String errorCode, String errorMessage, Object errorDetails) {
                    finishDartIsolateHealthCheck(checkedEngine, checkGeneration, false);
                }

                @Override
                public void notImplemented() {
                    mainHandler.postDelayed(
                            () -> sendDartIsolateHealthCheck(checkedEngine, checkGeneration),
                            DART_ISOLATE_HEALTH_CHECK_RETRY_DELAY_MILLIS);
                }
            });
        } catch (RuntimeException e) {
            finishDartIsolateHealthCheck(checkedEngine, checkGeneration, false);
        }
    }

    protected void checkDartIsolateHealth(MethodChannel.Result result) {
        if (methodChannel == null) {
            result.notImplemented();
            return;
        }

        // The Dart service channel handler replies to unknown methods while its isolate is alive.
        methodChannel.invokeMethod("isolateHealthCheck", null, result);
    }

    private void finishDartIsolateHealthCheck(FlutterEngine checkedEngine, long checkGeneration, boolean responsive) {
        if (dartIsolateHealthCheckGeneration != checkGeneration || dartIsolateHealthCheckTimeout == null) {
            return;
        }

        mainHandler.removeCallbacks(dartIsolateHealthCheckTimeout);
        dartIsolateHealthCheckTimeout = null;
        if (backgroundEngine != checkedEngine || responsive) {
            return;
        }

        cleanupBackgroundEngine();
        runService();
    }

    private void clearDartIsolateHealthCheck() {
        if (dartIsolateHealthCheckTimeout != null) {
            mainHandler.removeCallbacks(dartIsolateHealthCheckTimeout);
            dartIsolateHealthCheckTimeout = null;
        }
        dartIsolateHealthCheckGeneration++;
    }

    protected String initializeFlutter() {
        FlutterLoader flutterLoader = FlutterInjector.instance().flutterLoader();
        // initialize flutter if it's not initialized yet
        if (!flutterLoader.initialized()) {
            flutterLoader.startInitialization(getApplicationContext());
        }

        flutterLoader.ensureInitializationComplete(getApplicationContext(), null);
        return flutterLoader.findAppBundlePath();
    }

    protected FlutterEngine createBackgroundEngine() {
        return new FlutterEngine(this);
    }

    private void cleanupBackgroundEngine() {
        clearDartIsolateHealthCheck();

        FlutterEngine failedEngine = backgroundEngine;
        backgroundEngine = null;
        methodChannel = null;
        dartEntrypoint = null;
        isRunning.set(false);

        if (failedEngine != null) {
            try {
                failedEngine.getServiceControlSurface().detachFromService();
            } catch (RuntimeException | UnsatisfiedLinkError cleanupError) {
                Log.w(TAG, "Failed to detach Flutter engine after startup failure", cleanupError);
            }
            try {
                failedEngine.destroy();
            } catch (RuntimeException | UnsatisfiedLinkError cleanupError) {
                Log.w(TAG, "Failed to destroy Flutter engine after startup failure", cleanupError);
            }
        }
    }

    private void scheduleStartupRetry() {
        if (mainHandler == null) {
            return;
        }
        if (startupAttempts >= MAX_STARTUP_ATTEMPTS) {
            stopServiceAfterStartupFailure();
            return;
        }

        startupRetry = () -> {
            startupRetry = null;
            runService();
        };
        mainHandler.postDelayed(startupRetry, STARTUP_RETRY_DELAY_MILLIS);
    }

    protected void stopServiceAfterStartupFailure() {
        isManuallyStopped = true;
        WatchdogReceiver.remove(this);
        stopSelf();
    }

    public void receiveData(JSONObject data) {
        if (methodChannel == null) return;
        try {
            final JSONObject arg = data;
            mainHandler.post(() -> {
                if (methodChannel == null) return;
                methodChannel.invokeMethod("onReceiveData", arg);
            });
        } catch (Exception e) {
            e.printStackTrace();
        }
    }

    @Override
    public void onTaskRemoved(Intent rootIntent) {
        if (isRunning.get()) {
            WatchdogReceiver.enqueue(getApplicationContext(), 1000);
        }
    }

    @Override
    public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        String method = call.method;

        try {
            if (method.equalsIgnoreCase("setNotificationInfo")) {
                JSONObject arg = (JSONObject) call.arguments;
                if (arg.has("title")) {
                    notificationTitle = arg.getString("title");
                    notificationContent = arg.getString("content");
                    updateNotificationInfo();
                    result.success(true);
                }
                return;
            }

            if (method.equalsIgnoreCase("setAutoStartOnBootMode")) {
                JSONObject arg = (JSONObject) call.arguments;
                boolean value = arg.getBoolean("value");
                config.setAutoStartOnBoot(value);
                result.success(true);
                return;
            }

            if (method.equalsIgnoreCase("setForegroundMode")) {
                JSONObject arg = (JSONObject) call.arguments;
                boolean value = arg.getBoolean("value");
                config.setIsForeground(value);
                if (value) {
                    updateNotificationInfo();
                    backgroundEngine.getServiceControlSurface().onMoveToForeground();
                } else {
                    stopForeground(true);
                    backgroundEngine.getServiceControlSurface().onMoveToBackground();
                }

                result.success(true);
                return;
            }

            if (method.equalsIgnoreCase("isForegroundMode")) {
                boolean value = config.isForeground();
                result.success(value);
                return;
            }

            if (method.equalsIgnoreCase("stopService")) {
                isManuallyStopped = true;
                WatchdogReceiver.remove(this);
                stopSelf();
                result.success(true);
                return;
            }

            if (method.equalsIgnoreCase("sendData")) {
                try {
                    if (FlutterBackgroundServicePlugin.mainPipe.hasListener()){
                        FlutterBackgroundServicePlugin.mainPipe.invoke((JSONObject) call.arguments);
                    }

                    result.success(true);
                } catch (Exception e) {
                    result.error("send-data-failure", e.getMessage(), e);
                }
                return;
            }

            if(method.equalsIgnoreCase("openApp")){
                try{
                    String packageName=  getPackageName();
                    Intent launchIntent= getPackageManager().getLaunchIntentForPackage(packageName);
                    if (launchIntent != null) {
                        launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                        launchIntent.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TASK);

                        startActivity(launchIntent);
                        result.success(true);

                    } else {
                        result.success(false);
                    }
                }catch (Exception e){
                    result.error("open app failure", e.getMessage(),e);

                }
                return;

            }
        } catch (JSONException e) {
            Log.e(TAG, e.getMessage());
            e.printStackTrace();
        }

        result.notImplemented();
    }
}
