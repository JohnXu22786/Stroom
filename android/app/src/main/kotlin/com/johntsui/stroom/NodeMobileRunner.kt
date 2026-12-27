package com.johntsui.stroom

import android.content.Context
import java.io.File
import java.util.concurrent.Executors

internal class NodeMobileRunner(private val context: Context) {
    fun start(scriptPath: String, host: String, port: Int, token: String) {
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
                    return@execute
                }
                try {
                    startNode(
                        arrayOf("node", script.path, host, port.toString(), token),
                        support.path
                    )
                } catch (_: Throwable) {
                    android.util.Log.e("NodeMobileRunner", "Embedded Node host stopped unexpectedly")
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
        @Volatile private var hasStarted = false

        init {
            if (BuildConfig.STROOM_NODE_MOBILE) {
                System.loadLibrary("node_mobile_bridge")
            }
        }
    }
}
