package com.lenstag.lenstag

import android.content.Context
import android.net.wifi.WifiManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    // Android drops Wi-Fi broadcast packets to save battery unless an app holds
    // a multicast lock. LensTag holds one only while it looks for or hosts a
    // game on the same Wi-Fi (see lib/local/lan.dart).
    private var multicastLock: WifiManager.MulticastLock? = null
    private var camera: CameraEngine? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        camera = CameraEngine(this, this, flutterEngine.renderer, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lenstag/lan").setMethodCallHandler { call, result ->
            when (call.method) {
                "acquire" -> result.success(acquireLock())
                "release" -> {
                    releaseLock()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        camera?.shutDown()
        camera = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        if (camera?.onPermissionAnswer(code) == true) return
        super.onRequestPermissionsResult(code, permissions, results)
    }

    private fun acquireLock(): Boolean = try {
        if (multicastLock == null) {
            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            multicastLock = wifi.createMulticastLock("lenstag-lan").apply { setReferenceCounted(false) }
        }
        multicastLock?.acquire()
        true
    } catch (e: Exception) {
        false
    }

    private fun releaseLock() {
        try {
            multicastLock?.takeIf { it.isHeld }?.release()
        } catch (e: Exception) {
        }
    }

    override fun onDestroy() {
        releaseLock()
        super.onDestroy()
    }
}
