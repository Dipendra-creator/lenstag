package com.lenstag.lenstag

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.TotalCaptureResult
import android.hardware.display.DisplayManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import android.util.Size
import android.view.Surface
import android.view.WindowManager
import androidx.annotation.OptIn
import androidx.camera.camera2.interop.Camera2Interop
import androidx.camera.camera2.interop.ExperimentalCamera2Interop
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.CameraState
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.core.SurfaceRequest
import androidx.camera.core.resolutionselector.AspectRatioStrategy
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.Observer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * LensTag's camera: shows the picture, looks for people in it, and starts the camera again by itself if it
 * stops. Pictures stay in this class; Dart gets only where people are and a tiny picture of each, in memory.
 *
 * Only one screen has the camera at a time. Each [open] gets its own number, and closing an old number never
 * touches a newer one, so moving between screens can't switch the new camera off.
 *
 * All of it runs on the main thread except [look], which has a thread of its own.
 */
class CameraEngine(
    private val activity: Activity,
    private val owner: LifecycleOwner,
    private val textures: TextureRegistry,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private val main = Handler(Looper.getMainLooper())
    private val calls = MethodChannel(messenger, "lenstag/camera")
    private val news = EventChannel(messenger, "lenstag/camera/news")
    private var sink: EventChannel.EventSink? = null

    private var session = 0
    private var front = false
    private var detect = true
    private var provider: ProcessCameraProvider? = null
    private var camera: Camera? = null
    private var preview: Preview? = null
    private var analysis: ImageAnalysis? = null
    private var texture: TextureRegistry.SurfaceProducer? = null
    private var zoom = 1f
    private var askedForCamera: (() -> Unit)? = null

    // The looking thread, and what the watchdog needs to know about it.
    private var worker: ExecutorService = Executors.newSingleThreadExecutor()
    private var finder: PeopleFinder? = null
    @Volatile private var workerId = 0
    @Volatile private var lastPictureAt = 0L
    @Volatile private var lastCaptureAt = 0L
    @Volatile private var lookingSince = 0L
    @Volatile private var minGapMs = NORMAL_GAP_MS
    private var lastLookAt = 0L
    private var looks = 0
    private var someoneNear = false
    private var boundAt = 0L
    private var restartsInARow = 0
    private var restarts = 0
    private var watching = false

    private val log = ArrayDeque<String>()
    private val stateSeen = Observer<CameraState> { s ->
        note("camera ${s.type}${s.error?.let { " error ${it.code}" } ?: ""}")
    }

    private val displays = activity.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager
    private val turned = object : DisplayManager.DisplayListener {
        override fun onDisplayAdded(id: Int) {}
        override fun onDisplayRemoved(id: Int) {}
        override fun onDisplayChanged(id: Int) = followTurn()
    }

    init {
        calls.setMethodCallHandler(this)
        news.setStreamHandler(this)
        displays.registerDisplayListener(turned, main)
        if (Build.VERSION.SDK_INT >= 29) {
            // A hot phone makes the system slow the camera or stop it, so look less often before that.
            val power = activity.getSystemService(Context.POWER_SERVICE) as PowerManager
            try {
                power.addThermalStatusListener(activity.mainExecutor) { status ->
                    minGapMs = when {
                        status >= PowerManager.THERMAL_STATUS_SEVERE -> 300L
                        status >= PowerManager.THERMAL_STATUS_MODERATE -> 160L
                        else -> NORMAL_GAP_MS
                    }
                    note("heat level $status")
                }
            } catch (e: Exception) {
                note("no heat reports: $e")
            }
        }
    }

    fun shutDown() {
        calls.setMethodCallHandler(null)
        news.setStreamHandler(null)
        displays.unregisterDisplayListener(turned)
        release()
        worker.execute { finder?.close(); finder = null }
        worker.shutdown()
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "open" -> open(call.argument<Boolean>("front") ?: false, call.argument<Boolean>("detect") ?: true, result)
            "close" -> {
                if (call.argument<Int>("session") == session) release()
                result.success(null)
            }
            "zoom" -> {
                zoom = (call.argument<Double>("value") ?: 1.0).toFloat()
                result.success(applyZoom().toDouble())
            }
            "restart" -> {
                if (texture != null) restart("asked for by the player")
                result.success(null)
            }
            "log" -> result.success(report())
            "lookAt" -> lookAt(call, result)
            else -> result.notImplemented()
        }
    }

    // ---- Opening and closing ----

    private fun open(front: Boolean, detect: Boolean, result: MethodChannel.Result) {
        release()
        val mine = ++session
        this.front = front
        this.detect = detect
        zoom = 1f
        note("open #$mine ${if (front) "front" else "back"}")
        withPermission(
            denied = { result.error("no_permission", "Allow the camera for LensTag in the phone's settings.", null) },
        ) {
            val future = ProcessCameraProvider.getInstance(activity)
            future.addListener({
                if (mine != session) {
                    result.error("closed", "Another screen took the camera.", null)
                    return@addListener
                }
                try {
                    provider = future.get()
                    texture = textures.createSurfaceProducer()
                    bind()
                    activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    restartsInARow = 0
                    startWatching()
                    result.success(mapOf("session" to mine, "texture" to texture!!.id()))
                    sendPicture()
                } catch (e: Exception) {
                    note("open failed: $e")
                    release()
                    result.error("camera", e.message ?: "$e", null)
                }
            }, activity.mainExecutorCompat())
        }
    }

    private fun release() {
        if (texture != null) note("close #$session")
        session++
        camera?.cameraInfo?.cameraState?.removeObserver(stateSeen)
        analysis?.clearAnalyzer()
        provider?.unbindAll()
        texture?.release()
        texture = null
        camera = null
        preview = null
        analysis = null
        activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    @OptIn(ExperimentalCamera2Interop::class)
    private fun bind() {
        val p = provider ?: return
        val target = texture ?: return
        camera?.cameraInfo?.cameraState?.removeObserver(stateSeen)
        analysis?.clearAnalyzer()
        p.unbindAll()
        val rotation = displayRotation()
        facing = rotation

        val previewBuilder = Preview.Builder()
            .setResolutionSelector(whole(1280, 960))
            .setTargetRotation(rotation)
        Camera2Interop.Extender(previewBuilder).setSessionCaptureCallback(
            object : CameraCaptureSession.CaptureCallback() {
                override fun onCaptureCompleted(s: CameraCaptureSession, r: CaptureRequest, t: TotalCaptureResult) {
                    lastCaptureAt = SystemClock.elapsedRealtime()
                }
            },
        )
        val newPreview = previewBuilder.build()
        newPreview.setSurfaceProvider(activity.mainExecutorCompat()) { request -> giveSurface(request, target) }

        val newAnalysis = ImageAnalysis.Builder()
            .setResolutionSelector(whole(640, 480))
            .setTargetRotation(rotation)
            .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
            .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888)
            .setOutputImageRotationEnabled(true) // people arrive the right way up
            .build()
        val id = workerId
        newAnalysis.setAnalyzer(worker) { image -> look(image, id) }

        val wanted = if (front) CameraSelector.DEFAULT_FRONT_CAMERA else CameraSelector.DEFAULT_BACK_CAMERA
        val selector = if (p.hasCamera(wanted)) wanted else p.availableCameraInfos.first().cameraSelector
        val c = p.bindToLifecycle(owner, selector, newPreview, newAnalysis)
        c.cameraInfo.cameraState.observe(owner, stateSeen)
        camera = c
        preview = newPreview
        analysis = newAnalysis
        boundAt = SystemClock.elapsedRealtime()
        lastPictureAt = boundAt
        lastCaptureAt = boundAt
        applyZoom()
    }

    /**
     * The sensor's own 4:3 shape, for what is shown and for what is searched. Asked for 16:9, some cameras give
     * the two different shapes, cut from different places, and then a shot isn't checked where the screen aims.
     */
    private fun whole(w: Int, h: Int) = ResolutionSelector.Builder()
        .setAspectRatioStrategy(AspectRatioStrategy.RATIO_4_3_FALLBACK_AUTO_STRATEGY)
        .setResolutionStrategy(
            ResolutionStrategy(Size(w, h), ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER),
        )
        .build()

    private fun giveSurface(request: SurfaceRequest, target: TextureRegistry.SurfaceProducer) {
        if (target !== texture) {
            request.willNotProvideSurface()
            return
        }
        target.setCallback(object : TextureRegistry.SurfaceProducer.Callback {
            override fun onSurfaceCleanup() {
                // The system took the surface back (app in the background): have CameraX ask for a new one.
                request.invalidate()
            }
        })
        request.setTransformationInfoListener(activity.mainExecutorCompat()) { info ->
            if (target === texture) {
                turnNeeded = info.rotationDegrees
                pictureSize = request.resolution
                note("shows ${pictureSize.width}x${pictureSize.height}, turned ${info.rotationDegrees}")
                sendPicture()
            }
        }
        target.setSize(request.resolution.width, request.resolution.height)
        val surface = target.forcedNewSurface
        request.provideSurface(surface, activity.mainExecutorCompat()) { r ->
            surface.release()
            if (r.resultCode == SurfaceRequest.Result.RESULT_INVALID_SURFACE) note("surface refused")
        }
    }

    /** The way the screen was turned when the picture was last set right. */
    private var facing = -1
    private var dumpedAt = 0L

    /**
     * Keeps the picture upright when the phone is turned from one landscape to the other. Newer Androids tell us
     * before the new turn can be read, so the watchdog asks again too.
     */
    private fun followTurn() {
        val r = displayRotation()
        if (r == facing || texture == null) return
        facing = r
        note("turned to $r")
        preview?.targetRotation = r
        analysis?.targetRotation = r
        sendPicture()
    }

    private var turnNeeded = 0
    private var pictureSize = Size(1280, 960)

    /** Tells Dart the picture's size and how far to turn it so it is the right way up. */
    private fun sendPicture() {
        val t = texture ?: return
        val turns = if (t.handlesCropAndRotation()) (4 - displayRotation()) % 4 else turnNeeded / 90 % 4
        send(
            mapOf(
                "t" to "picture",
                "session" to session,
                "w" to pictureSize.width,
                "h" to pictureSize.height,
                "turns" to turns,
                // An old-style texture arrives already turned to the phone's natural way up, and mirrored.
                "upright" to t.handlesCropAndRotation(),
                "front" to front,
            ),
        )
    }

    @Suppress("DEPRECATION")
    private fun displayRotation(): Int = activity.windowManager.defaultDisplay?.rotation ?: Surface.ROTATION_90

    private fun applyZoom(): Float {
        val c = camera ?: return 1f
        val range = c.cameraInfo.zoomState.value
        val z = zoom.coerceIn(max(1f, range?.minZoomRatio ?: 1f), max(1f, range?.maxZoomRatio ?: 1f))
        c.cameraControl.setZoomRatio(z)
        return z
    }

    private fun max(a: Float, b: Float) = if (a > b) a else b

    // ---- Keeping it alive ----

    private fun startWatching() {
        if (watching) return
        watching = true
        main.postDelayed(object : Runnable {
            override fun run() {
                if (texture == null) {
                    watching = false
                    return
                }
                check()
                main.postDelayed(this, 500)
            }
        }, 500)
    }

    /** Looks at whether pictures still come, and starts the camera again when they don't. */
    private fun check() {
        followTurn()
        val now = SystemClock.elapsedRealtime()
        if (!owner.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)) {
            // Android pauses the camera behind a dialog or another app; that isn't a fault.
            boundAt = now
            lastPictureAt = now
            lastCaptureAt = now
            return
        }
        val grace = STARTING_MS * (1 + restartsInARow.coerceAtMost(3))
        if (now - boundAt < grace) return
        val stuckFor = now - lookingSince
        when {
            lookingSince != 0L && stuckFor > 6000 -> {
                // The looking thread itself hangs: leave it and use a new one.
                workerId++
                worker.shutdown()
                worker = Executors.newSingleThreadExecutor()
                finder = null
                lookingSince = 0
                restart("the person finder hung for ${stuckFor}ms")
            }
            now - lastPictureAt > STILL_MS && lookingSince == 0L -> restart("no picture for ${now - lastPictureAt}ms")
            now - lastCaptureAt > STILL_MS -> restart("camera silent for ${now - lastCaptureAt}ms")
            else -> if (restartsInARow != 0) {
                note("camera is back")
                restartsInARow = 0
                send(mapOf("t" to "health", "session" to session, "ok" to true, "restarts" to restarts))
            }
        }
    }

    private fun restart(why: String) {
        restartsInARow++
        restarts++
        note("restart $restarts: $why")
        send(
            mapOf(
                "t" to "health",
                "session" to session,
                "ok" to false,
                "why" to why,
                "tries" to restartsInARow,
                "restarts" to restarts,
            ),
        )
        try {
            bind()
        } catch (e: Exception) {
            note("restart failed: $e")
            boundAt = SystemClock.elapsedRealtime()
        }
    }

    // ---- Looking for people ----

    private fun look(image: ImageProxy, id: Int) {
        // Whatever happens below, the picture is handed back: CameraX sends no more until it is.
        image.use {
            val started = SystemClock.elapsedRealtime()
            if (id != workerId) return
            lastPictureAt = started
            if (!detect || started - lastLookAt < minGapMs) return
            lastLookAt = started
            lookingSince = started
            val from = session
            try {
                val f = finder ?: PeopleFinder(activity.applicationContext).also { made ->
                    finder = made
                    note("person finder ready in ${SystemClock.elapsedRealtime() - started}ms")
                }
                val picture = image.toBitmap()
                if (started - dumpedAt > 1500) {
                    dumpedAt = started
                    val part = java.io.File(activity.filesDir, "look.part")
                    part.outputStream().use { picture.compress(android.graphics.Bitmap.CompressFormat.JPEG, 85, it) }
                    part.renameTo(java.io.File(activity.filesDir, "look.jpg"))
                }
                if (looks == 0) note("searches ${picture.width}x${picture.height}")
                // Every other look is a close-up of the middle, for players far away. Someone near fills the
                // whole picture, so then the close-up would only see part of them.
                val closeUp = !front && !someoneNear && looks % 2 == 1
                looks++
                val seen = PeopleReport.of(f, picture, closeUp)
                if (!closeUp) someoneNear = PeopleReport.someoneNear(seen)
                val took = SystemClock.elapsedRealtime() - started
                main.post {
                    if (from == session) send(seen + mapOf("t" to "people", "session" to from, "ageMs" to took.toInt()))
                }
            } catch (e: Throwable) {
                note("look failed: $e")
            } finally {
                if (id == workerId) lookingSince = 0
            }
        }
    }

    /** For tests: looks for people in a picture from Dart (RGBA bytes), the same way as in a camera picture. */
    private fun lookAt(call: MethodCall, result: MethodChannel.Result) {
        val w = call.argument<Int>("w")!!
        val h = call.argument<Int>("h")!!
        val bytes = call.argument<ByteArray>("rgba")!!
        val closeUp = call.argument<Boolean>("closeUp") ?: false
        worker.execute {
            try {
                val f = finder ?: PeopleFinder(activity.applicationContext).also { finder = it }
                val picture = android.graphics.Bitmap.createBitmap(w, h, android.graphics.Bitmap.Config.ARGB_8888)
                picture.copyPixelsFromBuffer(java.nio.ByteBuffer.wrap(bytes))
                val t = SystemClock.elapsedRealtime()
                val seen = PeopleReport.of(f, picture, closeUp)
                val took = (SystemClock.elapsedRealtime() - t).toInt()
                main.post { result.success(seen + mapOf("ageMs" to took)) }
            } catch (e: Throwable) {
                main.post { result.error("look", "$e", null) }
            }
        }
    }

    // ---- Permission, news and the log ----

    private fun withPermission(denied: () -> Unit, granted: () -> Unit) {
        fun has() = activity.checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED
        if (has()) return granted()
        askedForCamera = { if (has()) granted() else denied() }
        activity.requestPermissions(arrayOf(Manifest.permission.CAMERA), PERMISSION_CODE)
    }

    /** Called by the activity with every permission answer; true when it was ours. */
    fun onPermissionAnswer(code: Int): Boolean {
        if (code != PERMISSION_CODE) return false
        val next = askedForCamera
        askedForCamera = null
        next?.invoke()
        return true
    }

    private fun send(what: Map<String, Any>) {
        sink?.success(what)
    }

    /** Keeps the last few camera events in memory, for the player to copy if they want to report a problem. */
    private fun note(line: String) {
        Log.i("LensTagCamera", line)
        val at = SimpleDateFormat("HH:mm:ss.SSS", Locale.US).format(Date())
        synchronized(log) {
            log.addLast("$at $line")
            while (log.size > 200) log.removeFirst()
        }
    }

    private fun report(): String {
        val lines = synchronized(log) { log.toList() }
        return "LensTag camera log\n${Build.MANUFACTURER} ${Build.MODEL}, Android ${Build.VERSION.RELEASE}\n" +
            "looks $looks, restarts $restarts\n" + lines.joinToString("\n")
    }

    private fun Context.mainExecutorCompat() = java.util.concurrent.Executor { r -> main.post(r) }

    companion object {
        private const val PERMISSION_CODE = 4711

        /** At most about 12 looks a second: enough for aiming, and it keeps the phone cool. */
        private const val NORMAL_GAP_MS = 80L
        private const val STARTING_MS = 4000L
        private const val STILL_MS = 2000L
    }
}
