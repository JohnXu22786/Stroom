package com.johntsui.stroom

import android.content.Context
import android.os.Handler
import android.os.Looper
import java.io.File
import java.util.concurrent.Executors

internal class NodeMobileRunner(private val context: Context) {
    fun start(
        scriptPath: String,
        host: String,
        port: Int,
        token: String,
        completion: (Throwable?) -> Unit
    ) {
        require(BuildConfig.STROOM_NODE_MOBILE) { "Node Mobile is disabled in this build" }
        require(host == "127.0.0.1" && port in 1..65535 && token.isNotBlank())
        val support = context.filesDir.canonicalFile
        val script = File(scriptPath).canonicalFile
        require(script.path.startsWith(support.path + File.separator)) {
            "Broker script must be under app-private storage"
        }
        synchronized(launchLock) {
            check(hasStarted.not()) { "Node Mobile can only start once per app process" }
            hasStarted = true
            executor.execute {
                val shutdownFlag = File("${script.path}.$token.shutdown")
                if (shutdownFlag.exists()) {
                    shutdownFlag.delete()
                    script.delete()
                    synchronized(launchLock) { hasStarted = false }
                    mainHandler.post {
                        completion(IllegalStateException("Node Mobile launch was cancelled before startup"))
                    }
                    return@execute
                }
                var launchReported = false
                try {
                    System.loadLibrary("node_mobile_bridge")
                    mainHandler.post { completion(null) }
                    launchReported = true
                    startNode(
                        arrayOf("node", script.path, host, port.toString(), token),
                        support.path
                    )
                } catch (error: Throwable) {
                    if (!launchReported) {
                        synchronized(launchLock) { hasStarted = false }
                        mainHandler.post { completion(error) }
                    } else {
                        android.util.Log.e("NodeMobileRunner", "Embedded Node host stopped unexpectedly")
                    }
                }
            }
        }
    }

    private external fun startNode(arguments: Array<String>, nodePath: String): Int

    companion object {
        private val launchLock = Any()
        private val executor = Executors.newSingleThreadExecutor { task ->
            Thread(task, "stroom-node-mobile").apply { isDaemon = true }
        }
        private val mainHandler = Handler(Looper.getMainLooper())
        @Volatile private var hasStarted = false
    }
}
