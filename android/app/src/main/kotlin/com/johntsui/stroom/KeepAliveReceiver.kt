package com.johntsui.stroom

import android.app.ActivityManager
import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import id.flutter.flutter_background_service.BackgroundService

/**
 * AlarmManager-based keep-alive watchdog for the foreground service.
 *
 * Android (especially Chinese ROMs) may kill the app process even when a
 * foreground service is active. This receiver schedules a periodic
 * keep-alive alarm that, when fired, tries to restart the foreground
 * service if needed and always schedules the next check while keep-alive
 * remains enabled.
 *
 * Scheduling strategy:
 * - Prefer an **exact** alarm ([AlarmManager.setExactAndAllowWhileIdle])
 *   when the app is allowed to schedule exact alarms. On Android 12+
 *   (API 31+) an exact alarm is one of the documented exemptions that allow
 *   an app to start a foreground service from the background, so the
 *   watchdog actually works after the process has been killed.
 * - Fall back to [AlarmManager.setAndAllowWhileIdle] when exact alarms are
 *   not permitted (Android 14+ denies SCHEDULE_EXACT_ALARM by default).
 *   The alarm may be deferred a bit by the system, but still fires in
 *   Doze mode. NOTE: inexact alarms are NOT exempt from the Android 12+
 *   background-start restriction — the restart then depends on the user
 *   having granted the battery-optimization exemption (requested via
 *   requestIgnoreBatteryOptimizations).
 * - When an exact alarm is scheduled, keep a distinct inexact backup one
 *   minute later. Android removes exact alarms silently on permission revoke;
 *   a delivery replaces the pair when rearming succeeds and retains a pending
 *   pair member as recovery if replacement scheduling fails.
 * - Pre-M (API < 23): repeating alarm.
 * - The alarm is a one-shot that re-schedules itself on every fire, so a
 *   single failed firing (e.g. ForegroundServiceStartNotAllowedException
 *   on a device without battery-optimization exemption) never kills the
 *   watchdog permanently.
 *
 * Failure backoff: Android 15+ caps dataSync foreground services at 6h per
 * 24h; once exhausted every start throws. After 3 consecutive failures the
 * watchdog backs off to a 30-minute interval instead of waking the device
 * every 5 minutes forever. A successful start resets the counter; only the
 * explicit startKeepAlive from Dart (user start) resets it — cold-start
 * restore / app resume use rearmKeepAlive, which re-arms WITHOUT resetting
 * (so persistent-failure devices stay in backoff).
 *
 * Lifecycle:
 * 1. [scheduleAlarm] — called from Dart via MethodChannel when the
 *    background service is started. Persists that the watchdog is requested,
 *    schedules the next alarm, and reports whether scheduling succeeded.
 * 2. [cancelAlarm] — called when the background service is stopped.
 * 3. On [Intent.ACTION_BOOT_COMPLETED] / [Intent.ACTION_MY_PACKAGE_REPLACED]
 *    / QUICKBOOT_POWERON / SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED the
 *    alarm is re-scheduled if it was previously active (persisted via
 *    SharedPreferences). Only the alarm is re-scheduled, never a direct
 *    foreground-service start — Android 15+ forbids starting a dataSync
 *    foreground service from BOOT_COMPLETED, while starting from an exact
 *    alarm is an allowed exemption.
 */
class KeepAliveReceiver : BroadcastReceiver() {

    companion object {
        private const val TAG = "KeepAliveReceiver"
        private const val ALARM_REQUEST_CODE = KEEP_ALIVE_ALARM_REQUEST_CODE
        private const val INEXACT_ALARM_REQUEST_CODE = KEEP_ALIVE_INEXACT_ALARM_REQUEST_CODE
        private const val REVOCATION_BACKUP_REQUEST_CODE = KEEP_ALIVE_REVOCATION_BACKUP_REQUEST_CODE
        private const val SCHEDULE_RETRY_DELAY_MS = 1_000L
        private const val KEY_KEEP_ALIVE_ALARM_GENERATION = "keep_alive_alarm_generation"
        private const val EXTRA_KEEP_ALIVE_ALARM_GENERATION = "keep_alive_alarm_generation"
        private val ALARM_GENERATION_LOCK = Any()
        private val ALARM_DELIVERY_GENERATION_CLAIMS = AlarmDeliveryGenerationClaims()

        // 默认看门狗间隔（MainActivity 的 rearmKeepAlive 需要读取）。
        const val KEEP_ALIVE_INTERVAL_MS = KeepAliveScheduleIntervals.KEEP_ALIVE_INTERVAL_MS

        // 连续启动失败后的退避间隔（见类注释）。
        // MainActivity 的 rearmKeepAlive 需要读取，用于退避状态下
        // 沿用 30 分钟间隔（而不是用 5 分钟间隔替换退避闹钟）。
        const val MAX_CONSECUTIVE_FAILURES = 3
        const val FAILURE_BACKOFF_INTERVAL_MS = KeepAliveScheduleIntervals.FAILURE_BACKOFF_INTERVAL_MS

        const val ACTION_KEEP_ALIVE = KEEP_ALIVE_ALARM_ACTION
        private const val ACTION_KEEP_ALIVE_REVOCATION_BACKUP = KEEP_ALIVE_REVOCATION_BACKUP_ACTION

        // SharedPreferences keys — mirror the Dart side's keys.
        // shared_preferences persists them with a "flutter." prefix.
        private const val PREF_NAME = "FlutterSharedPreferences"
        private const val KEY_SERVICE_ENABLED = "flutter.background_service_enabled"
        private const val KEY_KEEP_ALIVE_ACTIVE = "flutter.keep_alive_active"
        // 看门狗开关（Dart 侧 _watchdogEnabledKey）。
        // 原生侧必须在触发/开机补武装时检查：Dart 侧关闭开关后若进程
        // 在 channel 调用完成前被杀（或调用超时），闹钟可能残留，
        // 只在「武装时刻」检查开关会留下一个永久运行的看门狗。
        private const val KEY_WATCHDOG_ENABLED = "flutter.background_service_watchdog"

        // MainActivity 的 rearmKeepAlive 需要读取失败计数。
        const val KEY_KEEP_ALIVE_FAILURES = "flutter.keep_alive_failures"
        private const val KEY_KEEP_ALIVE_START_PENDING = "keep_alive_start_pending"

        /**
         * Schedule the next keep-alive alarm (one-shot, self-rescheduling).
         * Safe to call multiple times; the existing alarm is replaced.
         *
         * Alarm strategy (strongest → fallback):
         * 1. Android 12+ (S) with exact-alarm permission:
         *    [AlarmManager.setExactAndAllowWhileIdle] — fires precisely
         *    even in Doze; one-shot, re-scheduled by [onReceive] after
         *    every fire. Exact alarms are exempt from the S+
         *    background-start restriction, so the foreground service
         *    can be restarted from the alarm even when the app process
         *    is not running.
         * 2. Android 6+ (M): [AlarmManager.setAndAllowWhileIdle] — fires
         *    within ~10 minutes of the target even in Doze. NOTE: inexact
         *    alarms are NOT exempt from the S+ background-start
         *    restriction; on Android 12+ the service restart from this
         *    alarm only works while the user has granted the battery
         *    optimization exemption (the app requests it via
         *    requestIgnoreBatteryOptimizations). It also backs up the exact
         *    alarm so revoking exact-alarm permission cannot remove the only
         *    watchdog trigger.
         * 3. Older versions: [AlarmManager.setInexactRepeating].
         */
        fun scheduleAlarm(context: Context, intervalMs: Long = KEEP_ALIVE_INTERVAL_MS): Boolean =
            scheduleWithActiveIntent(
                persistActiveIntent = { markActive(context, true) },
                schedule = { scheduleAlarmNow(context, intervalMs) },
            )

        /** Schedule after an explicit start and retry once if the first attempt fails. */
        fun scheduleExplicitStartAlarm(context: Context): Boolean {
            val prefs = context.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)
            val schedule = { scheduleAlarm(context) }
            val scheduled = scheduleAlarmWithRetry(
                schedule = schedule,
                retrySchedule = schedule,
                isStillActive = {
                    prefs.getBoolean(KEY_KEEP_ALIVE_ACTIVE, false) &&
                        prefs.getBoolean(KEY_SERVICE_ENABLED, false) &&
                        prefs.getBoolean(KEY_WATCHDOG_ENABLED, false)
                },
                retryLater = { retry ->
                    if (!Handler(Looper.getMainLooper()).postDelayed(retry, SCHEDULE_RETRY_DELAY_MS)) {
                        Log.w(TAG, "Could not queue explicit keep-alive scheduling retry")
                    }
                },
            )
            if (!scheduled) {
                Log.w(TAG, "Initial explicit keep-alive scheduling failed")
            }
            return scheduled
        }

        /** Re-arm without resetting the selected interval or failure count. */
        fun scheduleRearmAlarm(context: Context, intervalMs: Long): Boolean {
            val prefs = context.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)
            val schedule = { interval: Long -> scheduleAlarm(context, interval) }
            val scheduled = scheduleAlarmWithRetryAtInterval(
                intervalMs = intervalMs,
                scheduleAtInterval = schedule,
                isStillActive = {
                    prefs.getBoolean(KEY_KEEP_ALIVE_ACTIVE, false) &&
                        prefs.getBoolean(KEY_SERVICE_ENABLED, false) &&
                        prefs.getBoolean(KEY_WATCHDOG_ENABLED, false)
                },
                retryLater = { retry ->
                    if (!Handler(Looper.getMainLooper()).postDelayed(retry, SCHEDULE_RETRY_DELAY_MS)) {
                        Log.w(TAG, "Could not queue keep-alive rearm scheduling retry")
                    }
                },
            )
            if (!scheduled) {
                Log.w(TAG, "Initial keep-alive rearm scheduling failed")
            }
            return scheduled
        }

        /** Restore a failed stop's enabled intent before scheduling recovery. */
        fun scheduleFailedStopRecoveryAlarm(context: Context, intervalMs: Long): Boolean {
            val prefs = context.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)
            return scheduleFailedStopRecovery(
                watchdogEnabled = prefs.getBoolean(KEY_WATCHDOG_ENABLED, false),
                persistEnabledIntent = {
                    prefs.edit().putBoolean(KEY_SERVICE_ENABLED, true).commit()
                },
                scheduleWatchdog = { scheduleRearmAlarm(context, intervalMs) },
            )
        }

        private fun scheduleAlarmNow(
            context: Context,
            intervalMs: Long,
            generationToReuse: Long? = null,
        ): Boolean {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val generation = generationToReuse ?: nextAlarmGeneration(context) ?: run {
                Log.e(TAG, "Failed to persist keep-alive alarm generation")
                return false
            }
            val exactPendingIntent = createPendingIntent(
                context,
                PendingIntent.FLAG_UPDATE_CURRENT,
                ACTION_KEEP_ALIVE,
                ALARM_REQUEST_CODE,
                generation,
            ) ?: run {
                Log.e(TAG, "Failed to create exact keep-alive PendingIntent")
                return false
            }
            val inexactPendingIntent = createPendingIntent(
                context,
                PendingIntent.FLAG_UPDATE_CURRENT,
                ACTION_KEEP_ALIVE,
                INEXACT_ALARM_REQUEST_CODE,
                generation,
            ) ?: run {
                Log.e(TAG, "Failed to create inexact keep-alive PendingIntent")
                return false
            }
            updateExistingPendingIntentGeneration(
                context,
                ACTION_KEEP_ALIVE,
                INEXACT_ALARM_REQUEST_CODE,
                generation,
            )
            updateExistingPendingIntentGeneration(
                context,
                ACTION_KEEP_ALIVE_REVOCATION_BACKUP,
                REVOCATION_BACKUP_REQUEST_CODE,
                generation,
            )
            val triggerAt = SystemClock.elapsedRealtime() + intervalMs
            return scheduleWithExactRevocationFallback(
                canScheduleExact = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                    alarmManager.canScheduleExactAlarms(),
                scheduleExact = {
                    try {
                        // The inexact backup survives Android silently removing
                        // this alarm if exact-alarm permission is later revoked.
                        alarmManager.setExactAndAllowWhileIdle(
                            AlarmManager.ELAPSED_REALTIME_WAKEUP,
                            triggerAt,
                            exactPendingIntent,
                        )
                        // Remove an inexact recovery primary from the previous
                        // setup now that recovery and the exact replacement are armed.
                        alarmManager.cancel(inexactPendingIntent)
                        Log.i(TAG, "Keep-alive exact alarm scheduled (interval=${intervalMs / 60000}min)")
                        true
                    } catch (e: SecurityException) {
                        // Permission can be revoked between the capability check and this call.
                        Log.w(TAG, "Exact alarm denied, falling back to inexact", e)
                        false
                    }
                },
                scheduleRevocationFallback = revocationFallback@{
                    try {
                        val backupPendingIntent = createPendingIntent(
                            context,
                            PendingIntent.FLAG_UPDATE_CURRENT,
                            ACTION_KEEP_ALIVE_REVOCATION_BACKUP,
                            REVOCATION_BACKUP_REQUEST_CODE,
                            generation,
                        ) ?: return@revocationFallback false
                        val backupTriggerAt = revocationBackupTriggerAt(triggerAt)
                        val scheduled = scheduleCompatibleRevocationBackup(
                            supportsAllowWhileIdle = Build.VERSION.SDK_INT >= Build.VERSION_CODES.M,
                            scheduleAllowWhileIdle = {
                                alarmManager.setAndAllowWhileIdle(
                                    AlarmManager.ELAPSED_REALTIME_WAKEUP,
                                    backupTriggerAt,
                                    backupPendingIntent,
                                )
                                true
                            },
                            scheduleLegacy = {
                                alarmManager.set(
                                    AlarmManager.ELAPSED_REALTIME_WAKEUP,
                                    backupTriggerAt,
                                    backupPendingIntent,
                                )
                                true
                            },
                        )
                        if (scheduled) {
                            Log.i(TAG, "Keep-alive revocation backup scheduled")
                        }
                        scheduled
                    } catch (e: Exception) {
                        Log.e(TAG, "Failed to schedule keep-alive revocation backup", e)
                        false
                    }
                },
                scheduleInexactPrimary = {
                    try {
                        // setAndAllowWhileIdle requires no permission; the system may
                        // defer delivery a little to batch wake-ups.
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            alarmManager.setAndAllowWhileIdle(
                                AlarmManager.ELAPSED_REALTIME_WAKEUP,
                                triggerAt,
                                inexactPendingIntent,
                            )
                            Log.i(TAG, "Keep-alive inexact alarm scheduled (interval=${intervalMs / 60000}min)")
                        } else {
                            scheduleLegacyInexactPrimary(
                                scheduleRepeating = {
                                    alarmManager.setInexactRepeating(
                                        AlarmManager.ELAPSED_REALTIME_WAKEUP,
                                        triggerAt,
                                        // 退避间隔同样作用于重复周期：API < 23 上
                                        // 只有首触发间隔会被尊重，重复周期必须显式
                                        // 传 intervalMs，否则退避设备仍每 5 分钟
                                        // 被唤醒一次。
                                        intervalMs,
                                        inexactPendingIntent,
                                    )
                                    Log.i(TAG, "Keep-alive repeating alarm scheduled (interval=${intervalMs / 60000}min)")
                                    true
                                },
                                cancelPreviousPrimary = {
                                    cancelAlarmIntent(context, ACTION_KEEP_ALIVE, ALARM_REQUEST_CODE)
                                },
                            )
                        }
                        true
                    } catch (e: Exception) {
                        Log.e(TAG, "Failed to schedule keep-alive alarm", e)
                        false
                    }
                },
                cancelPreviousPrimaryAfterInexactFallback = {
                    cancelAlarmIntent(context, ACTION_KEEP_ALIVE, ALARM_REQUEST_CODE)
                },
            )
        }

        /**
         * Cancel the keep-alive alarm and persist that it is inactive.
         */
        fun cancelAlarm(context: Context) {
            // Persist cancellation before removing alarms so already-queued
            // deliveries cannot claim the old generation and rearm the watchdog.
            markActive(context, false)
            context.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)
                .edit()
                .putBoolean(KEY_KEEP_ALIVE_START_PENDING, false)
                .apply()
            cancelScheduledAlarms(context)
        }

        private fun cancelScheduledAlarms(context: Context) {
            cancelAlarmIntent(context, ACTION_KEEP_ALIVE, ALARM_REQUEST_CODE)
            cancelAlarmIntent(context, ACTION_KEEP_ALIVE, INEXACT_ALARM_REQUEST_CODE)
            cancelAlarmIntent(
                context,
                ACTION_KEEP_ALIVE_REVOCATION_BACKUP,
                REVOCATION_BACKUP_REQUEST_CODE,
            )
        }

        private fun cancelAlarmIntent(context: Context, action: String, requestCode: Int) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val pendingIntent = findExistingPendingIntent(context, action, requestCode)
            cancelExistingAlarm(
                pendingIntent = pendingIntent,
                cancelAlarm = alarmManager::cancel,
                cancelPendingIntent = PendingIntent::cancel,
            )
        }

        private fun nextAlarmGeneration(context: Context): Long? {
            val prefs = context.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)
            return synchronized(ALARM_GENERATION_LOCK) {
                val currentGeneration = prefs.getLong(KEY_KEEP_ALIVE_ALARM_GENERATION, 0L)
                persistNextAlarmGeneration(currentGeneration) { generation ->
                    prefs.edit().putLong(KEY_KEEP_ALIVE_ALARM_GENERATION, generation).commit()
                }
            }
        }

        /**
         * Reset the consecutive-failure counter. Called when the Dart side
         * explicitly STARTS the watchdog (user start via startKeepAlive),
         * giving the watchdog a fresh chance at the normal interval.
         * 注意：rearmKeepAlive（冷启动恢复/回到前台补武装）不调用本方法，
         * 持久失败环境下必须保持退避状态。
         */
        fun resetFailureCount(context: Context) {
            context.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)
                .edit()
                .putInt(KEY_KEEP_ALIVE_FAILURES, 0)
                .putBoolean(KEY_KEEP_ALIVE_START_PENDING, false)
                .apply()
        }

        private fun markActive(context: Context, active: Boolean): Boolean {
            val prefs = context.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)
            return synchronized(ALARM_GENERATION_LOCK) {
                val editor = prefs.edit().putBoolean(KEY_KEEP_ALIVE_ACTIVE, active)
                if (!active) {
                    editor.putLong(
                        KEY_KEEP_ALIVE_ALARM_GENERATION,
                        prefs.getLong(KEY_KEEP_ALIVE_ALARM_GENERATION, 0L) + 1L,
                    )
                }
                editor.commit()
            }
        }

        private fun claimAlarmDelivery(
            context: Context,
            intent: Intent,
        ): AlarmGenerationClaimResult {
            val prefs = context.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)
            return synchronized(ALARM_GENERATION_LOCK) {
                val keepAliveActive = prefs.getBoolean(KEY_KEEP_ALIVE_ACTIVE, false) &&
                    prefs.getBoolean(KEY_SERVICE_ENABLED, false) &&
                    prefs.getBoolean(KEY_WATCHDOG_ENABLED, false)
                val currentGeneration = prefs.getLong(KEY_KEEP_ALIVE_ALARM_GENERATION, 0L)
                val scheduledGeneration = if (intent.hasExtra(EXTRA_KEEP_ALIVE_ALARM_GENERATION)) {
                    intent.getLongExtra(EXTRA_KEEP_ALIVE_ALARM_GENERATION, currentGeneration)
                } else {
                    // Accept a previously scheduled alarm from an older app version once.
                    currentGeneration
                }
                ALARM_DELIVERY_GENERATION_CLAIMS.claim(
                    scheduledGeneration = scheduledGeneration,
                    currentGeneration = currentGeneration,
                    keepAliveActive = keepAliveActive,
                    persistGeneration = { generation ->
                        prefs.edit()
                            .putLong(KEY_KEEP_ALIVE_ALARM_GENERATION, generation)
                            .commit()
                    },
                )
            }
        }

        private fun createPendingIntent(
            context: Context,
            extraFlags: Int,
            action: String,
            requestCode: Int,
            generation: Long? = null,
        ): PendingIntent? {
            val intent = Intent(context, KeepAliveReceiver::class.java).apply {
                this.action = action
                generation?.let { putExtra(EXTRA_KEEP_ALIVE_ALARM_GENERATION, it) }
            }
            val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_IMMUTABLE or extraFlags
            } else {
                extraFlags
            }
            return PendingIntent.getBroadcast(context, requestCode, intent, flags)
        }

        private fun findExistingPendingIntent(
            context: Context,
            action: String,
            requestCode: Int,
        ): PendingIntent? {
            val intent = Intent(context, KeepAliveReceiver::class.java).apply {
                this.action = action
            }
            val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE
            } else {
                PendingIntent.FLAG_NO_CREATE
            }
            return PendingIntent.getBroadcast(context, requestCode, intent, flags)
        }

        private fun updateExistingPendingIntentGeneration(
            context: Context,
            action: String,
            requestCode: Int,
            generation: Long,
        ) {
            val intent = Intent(context, KeepAliveReceiver::class.java).apply {
                this.action = action
                putExtra(EXTRA_KEEP_ALIVE_ALARM_GENERATION, generation)
            }
            val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE or
                    PendingIntent.FLAG_UPDATE_CURRENT
            } else {
                PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_UPDATE_CURRENT
            }
            PendingIntent.getBroadcast(context, requestCode, intent, flags)
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            "android.intent.action.QUICKBOOT_POWERON",
            // 用户授予「精确闹钟」权限后系统会发送此广播（撤销时不会发送，
            // 且撤销会静默删除所有精确闹钟）。授予后立即恢复精确调度；
            // 已调度的独立非精确备份覆盖撤销后进程未恢复的场景。
            "android.app.action.SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED" -> {
                // 开机 / 应用更新 / 快速开机 / 闹钟权限变化后系统可能清除闹钟：
                // 如果之前看门狗处于激活状态，重新调度。注意：这里只重新调度
                // 闹钟，不直接启动前台服务 —— Android 15+ 禁止从 BOOT_COMPLETED
                // 直接启动 dataSync 前台服务，而闹钟触发后启动则属于精确闹钟
                // 豁免场景。
                Log.i(TAG, "${intent.action} — checking if keep-alive should be re-scheduled")
                val prefs = context.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)
                // 同时要求服务仍处于启用状态：用户已停止服务时（例如
                // 停止流程中途进程被杀，active 标记残留）绝不重新武装。
                val serviceEnabled = prefs.getBoolean(KEY_SERVICE_ENABLED, false)
                // 看门狗开关同样必须检查：用户关闭开关后若取消调用
                // 未送达（进程被杀/超时），这里兜底取消闹钟。
                val watchdogEnabled = prefs.getBoolean(KEY_WATCHDOG_ENABLED, false)
                if (prefs.getBoolean(KEY_KEEP_ALIVE_ACTIVE, false) &&
                    serviceEnabled && watchdogEnabled
                ) {
                    // 与 MainActivity.rearmKeepAlive 一致：已处于退避状态
                    // 时沿用 30 分钟间隔，而不是用 5 分钟间隔替换掉
                    // 退避闹钟（否则持久失败设备每次开机/更新都会被
                    // 额外唤醒一次并失败一次）。
                    val failures = prefs.getInt(KEY_KEEP_ALIVE_FAILURES, 0)
                    val interval = if (failures >= MAX_CONSECUTIVE_FAILURES) {
                        FAILURE_BACKOFF_INTERVAL_MS
                    } else {
                        KEEP_ALIVE_INTERVAL_MS
                    }
                    scheduleReceiverAlarm(context, interval)
                }
            }

            ACTION_KEEP_ALIVE,
            ACTION_KEEP_ALIVE_REVOCATION_BACKUP -> {
                val prefs = context.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)
                val keepAliveActive = prefs.getBoolean(KEY_KEEP_ALIVE_ACTIVE, false)
                val serviceEnabled = prefs.getBoolean(KEY_SERVICE_ENABLED, false)
                // 看门狗开关同样是禁用条件：关闭开关后若取消调用未送达
                // （进程被杀/超时），残留闹钟触发时必须在此兜底取消，
                // 否则看门狗会永久运行且每次触发都自我续期。
                val watchdogEnabled = prefs.getBoolean(KEY_WATCHDOG_ENABLED, false)
                if (!keepAliveActive || !serviceEnabled || !watchdogEnabled) {
                    // 用户已明确停止后台服务/关闭看门狗：取消闹钟，绝不复活服务。
                    Log.i(TAG, "Keep-alive alarm fired but service/watchdog disabled — cancelling watchdog")
                    cancelAlarm(context)
                    return
                }
                when (claimAlarmDelivery(context, intent)) {
                    AlarmGenerationClaimResult.CLAIMED -> Unit
                    AlarmGenerationClaimResult.STALE -> {
                        // Exact and backup alarms share a generation. If both
                        // were already queued, only the first handles delivery.
                        Log.d(TAG, "Ignoring stale or duplicate keep-alive alarm delivery")
                        return
                    }
                    AlarmGenerationClaimResult.PERSISTENCE_FAILED -> {
                        // The generation was restored in memory. Re-arm the same
                        // token so it remains valid even if generation persistence
                        // is still failing; preserve the selected cadence/backoff.
                        Log.w(TAG, "Failed to persist keep-alive alarm claim")
                        val failures = prefs.getInt(KEY_KEEP_ALIVE_FAILURES, 0)
                        val interval = if (failures >= MAX_CONSECUTIVE_FAILURES) {
                            FAILURE_BACKOFF_INTERVAL_MS
                        } else {
                            KEEP_ALIVE_INTERVAL_MS
                        }
                        val generation = prefs.getLong(KEY_KEEP_ALIVE_ALARM_GENERATION, 0L)
                        scheduleReceiverAlarm(context, interval, generationToReuse = generation)
                        return
                    }
                }
                val claimedGeneration = prefs.getLong(KEY_KEEP_ALIVE_ALARM_GENERATION, 0L)
                // Preserve any still-pending paired alarm until a replacement
                // succeeds; its generation token is updated during scheduling.
                val serviceRunning = isServiceRunning(context)
                val deliveryPlan = keepAliveAlarmDeliveryPlan(
                    serviceRunning = serviceRunning,
                    keepAliveActive = prefs.getBoolean(KEY_KEEP_ALIVE_ACTIVE, false),
                    serviceEnabled = prefs.getBoolean(KEY_SERVICE_ENABLED, false),
                    watchdogEnabled = prefs.getBoolean(KEY_WATCHDOG_ENABLED, false),
                )
                if (!deliveryPlan.shouldScheduleNextAlarm) {
                    cancelAlarm(context)
                    return
                }

                val startWasPending = prefs.getBoolean(KEY_KEEP_ALIVE_START_PENDING, false)
                var startRequestFailed = false
                if (deliveryPlan.shouldStartService) {
                    try {
                        // 进程被系统杀掉后，这里会冷启动进程并重建前台服务；
                        // 插件会重新初始化 Flutter engine 并恢复后台任务。
                        val serviceIntent = Intent(context, BackgroundService::class.java)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            context.startForegroundService(serviceIntent)
                        } else {
                            context.startService(serviceIntent)
                        }
                        Log.d(TAG, "Foreground service start requested")
                    } catch (e: Exception) {
                        // Android 12+ 后台启动前台服务限制
                        // （ForegroundServiceStartNotAllowedException），
                        // 或 Android 15+ dataSync 6 小时/24 小时上限耗尽：
                        // 属于瞬时/上限失败 —— 用户授予电池优化豁免、冷启动
                        // 恢复或下一个周期会重新尝试。记录失败次数。
                        startRequestFailed = true
                        Log.e(TAG, "Failed to start foreground service via keep-alive", e)
                    }
                }

                val startState = keepAliveStartStateAfterAlarm(
                    serviceRunning = serviceRunning,
                    startWasPending = startWasPending,
                    startRequestFailed = startRequestFailed,
                    failures = prefs.getInt(KEY_KEEP_ALIVE_FAILURES, 0),
                    maxFailures = MAX_CONSECUTIVE_FAILURES,
                )
                prefs.edit()
                    .putInt(KEY_KEEP_ALIVE_FAILURES, startState.failures)
                    .putBoolean(KEY_KEEP_ALIVE_START_PENDING, startState.startPending)
                    .apply()
                if (startState.failures >= MAX_CONSECUTIVE_FAILURES && !serviceRunning) {
                    Log.w(
                        TAG,
                        "Keep-alive start failed ${startState.failures} times consecutively — " +
                            "backing off to ${FAILURE_BACKOFF_INTERVAL_MS / 60000}min interval"
                    )
                }
                if (deliveryPlan.shouldScheduleNextAlarm) {
                    scheduleReceiverAlarm(
                        context,
                        startState.nextIntervalMs,
                        generationToReuse = claimedGeneration,
                    )
                }
            }
        }
    }

    /** Retry a failed receiver-driven rearm once after a short delay. */
    private fun scheduleReceiverAlarm(
        context: Context,
        intervalMs: Long,
        generationToReuse: Long? = null,
    ) {
        val prefs = context.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)
        fun currentInterval(): Long = if (
            prefs.getInt(KEY_KEEP_ALIVE_FAILURES, 0) >= MAX_CONSECUTIVE_FAILURES
        ) {
            FAILURE_BACKOFF_INTERVAL_MS
        } else {
            KEEP_ALIVE_INTERVAL_MS
        }
        val isStillActive = {
            prefs.getBoolean(KEY_KEEP_ALIVE_ACTIVE, false) &&
                prefs.getBoolean(KEY_SERVICE_ENABLED, false) &&
                prefs.getBoolean(KEY_WATCHDOG_ENABLED, false) &&
                (generationToReuse == null ||
                    prefs.getLong(KEY_KEEP_ALIVE_ALARM_GENERATION, 0L) == generationToReuse)
        }
        val scheduleAtInterval: (Long) -> Boolean = { interval ->
            val scheduled = if (generationToReuse != null) {
                synchronized(ALARM_GENERATION_LOCK) {
                    if (isStillActive()) {
                        scheduleAlarmNow(context, interval, generationToReuse)
                    } else {
                        false
                    }
                }
            } else {
                scheduleAlarm(context, interval)
            }
            if (!scheduled) {
                Log.w(TAG, "Keep-alive receiver scheduling failed")
            }
            scheduled
        }

        scheduleAlarmWithRetry(
            schedule = { scheduleAtInterval(intervalMs) },
            retrySchedule = { scheduleAtInterval(currentInterval()) },
            isStillActive = isStillActive,
            retryLater = { retry ->
                val pendingResult = goAsync()
                val retryPosted = Handler(Looper.getMainLooper()).postDelayed(
                    {
                        try {
                            retry()
                        } finally {
                            pendingResult.finish()
                        }
                    },
                    SCHEDULE_RETRY_DELAY_MS,
                )
                if (!retryPosted) {
                    Log.w(TAG, "Could not queue keep-alive receiver scheduling retry")
                    pendingResult.finish()
                }
            },
        )
    }

    /// 检查插件的前台服务当前是否在运行。
    private fun isServiceRunning(context: Context): Boolean {
        val manager = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val serviceClass = BackgroundService::class.java.name
        for (info in manager.getRunningServices(Int.MAX_VALUE)) {
            if (serviceClass == info.service.className) {
                return true
            }
        }
        return false
    }
}
