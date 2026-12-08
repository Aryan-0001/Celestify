package com.aryannair.celestify_features

import android.Manifest
import android.content.pm.PackageManager
import android.hardware.GeomagneticField
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Handler
import android.os.Looper
import android.view.Surface
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.hypot

class MainActivity : FlutterActivity() {
    private val handler = Handler(Looper.getMainLooper())
    private val locations by lazy { getSystemService(LOCATION_SERVICE) as LocationManager }
    private val sensors by lazy { getSystemService(SENSOR_SERVICE) as SensorManager }
    private var locationResult: MethodChannel.Result? = null
    private var locationListener: LocationListener? = null
    private val timeout = Runnable { failLocation("timeout") }
    private var aimListener: SensorEventListener? = null
    private var aimSink: EventChannel.EventSink? = null
    private var aimArgs: Map<*, *>? = null
    private var locationChannel: MethodChannel? = null
    private var aimChannel: EventChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        locationChannel = MethodChannel(messenger, "celestify/observer").also {
            it.setMethodCallHandler { call, result ->
                if (call.method == "locate") locate(result) else result.notImplemented()
            }
        }
        aimChannel = EventChannel(messenger, "celestify/aim").also {
            it.setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    aimArgs = arguments as? Map<*, *>
                    aimSink = events
                    startAim()
                }
                override fun onCancel(arguments: Any?) {
                    stopAim()
                    aimArgs = null
                    aimSink = null
                }
            })
        }
    }

    private fun permitted(permission: String) =
        checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private fun locate(result: MethodChannel.Result) {
        if (locationResult != null) {
            result.error("busy", null, null)
            return
        }
        locationResult = result
        if (permitted(Manifest.permission.ACCESS_FINE_LOCATION) ||
            permitted(Manifest.permission.ACCESS_COARSE_LOCATION)) {
            requestFix()
        } else {
            requestPermissions(
                arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION),
                6031
            )
        }
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code != 6031 || locationResult == null) return
        if (permitted(Manifest.permission.ACCESS_FINE_LOCATION) ||
            permitted(Manifest.permission.ACCESS_COARSE_LOCATION)) requestFix()
        else failLocation("denied")
    }

    @Suppress("DEPRECATION", "MissingPermission")
    private fun requestFix() {
        val fine = permitted(Manifest.permission.ACCESS_FINE_LOCATION)
        val providers = listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)
            .filter { locations.isProviderEnabled(it) }
            .filter { fine || it != LocationManager.GPS_PROVIDER }
        if (providers.isEmpty()) {
            failLocation("unavailable")
            return
        }
        val listener = object : LocationListener {
            override fun onLocationChanged(fix: Location) {
                val result = locationResult ?: return
                clearLocation()
                result.success(mapOf("latitude" to fix.latitude, "longitude" to fix.longitude))
            }
            override fun onProviderEnabled(provider: String) {}
            override fun onProviderDisabled(provider: String) {}
            override fun onStatusChanged(provider: String?, status: Int, extras: android.os.Bundle?) {}
        }
        locationListener = listener
        var registered = false
        for (provider in providers) {
            try {
                locations.requestSingleUpdate(provider, listener, Looper.getMainLooper())
                registered = true
            } catch (_: IllegalArgumentException) {
                // Some devices do not implement both providers.
            } catch (_: SecurityException) {
                // Permission may change while this request is starting.
            }
        }
        if (registered) handler.postDelayed(timeout, 20_000) else failLocation("unavailable")
    }

    private fun clearLocation() {
        handler.removeCallbacks(timeout)
        locationListener?.let { locations.removeUpdates(it) }
        locationListener = null
        locationResult = null
    }

    private fun failLocation(code: String) {
        val result = locationResult
        clearLocation()
        result?.error(code, null, null)
    }

    private fun startAim() {
        if (aimListener != null) return
        val sink = aimSink ?: return
        val sensor = sensors.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
        if (sensor == null) {
            sink.error("unsupported", null, null)
            return
        }
        val latitude = (aimArgs?.get("latitude") as? Number)?.toFloat() ?: return
        val longitude = (aimArgs?.get("longitude") as? Number)?.toFloat() ?: return
        val declination = GeomagneticField(latitude, longitude, 0f, System.currentTimeMillis()).declination
        val rotation = FloatArray(9)
        val declinationRadians = Math.toRadians(declination.toDouble())
        val declinationCos = cos(declinationRadians)
        val declinationSin = sin(declinationRadians)
        val listener = object : SensorEventListener {
            private var last = 0L
            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
            override fun onSensorChanged(event: SensorEvent) {
                if (event.timestamp - last < 33_000_000L) return
                last = event.timestamp
                SensorManager.getRotationMatrixFromVector(rotation, event.values)
                // Look through the back of the phone along device -Z. Display
                // rotation changes the UI, not this physical optical axis.
                val east = -rotation[2].toDouble()
                val north = -rotation[5].toDouble()
                val up = -rotation[8].toDouble()
                val azimuth = (Math.toDegrees(atan2(east, north)) + declination + 360) % 360
                val altitude = Math.toDegrees(atan2(up, hypot(east, north)))
                val error = event.values.getOrNull(4)
                val reliable = event.accuracy >= SensorManager.SENSOR_STATUS_ACCURACY_MEDIUM &&
                    (error == null || error < 0 || error <= 0.35f)
                // The displayed screen-up axis also follows phone roll. For
                // landscape remap the device axes to the current display.
                @Suppress("DEPRECATION")
                val displayRotation = windowManager.defaultDisplay.rotation
                val (column, sign) = when (displayRotation) {
                    Surface.ROTATION_90 -> 0 to -1.0
                    Surface.ROTATION_180 -> 1 to -1.0
                    Surface.ROTATION_270 -> 0 to 1.0
                    else -> 1 to 1.0
                }
                val upEast = rotation[column] * sign
                val upNorth = rotation[3 + column] * sign
                sink.success(mapOf(
                    "azimuth" to azimuth, "altitude" to altitude, "reliable" to reliable,
                    "upEast" to (upEast * declinationCos + upNorth * declinationSin),
                    "upNorth" to (upNorth * declinationCos - upEast * declinationSin),
                    "upSky" to rotation[6 + column] * sign,
                ))
            }
        }
        if (sensors.registerListener(listener, sensor, SensorManager.SENSOR_DELAY_GAME)) {
            aimListener = listener
        } else {
            sink.error("unsupported", null, null)
        }
    }

    private fun stopAim() {
        aimListener?.let { sensors.unregisterListener(it) }
        aimListener = null
    }

    override fun onResume() {
        super.onResume()
        startAim()
    }

    override fun onPause() {
        stopAim()
        super.onPause()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        stopAim()
        aimSink = null
        aimArgs = null
        failLocation("cancelled")
        aimChannel?.setStreamHandler(null)
        locationChannel?.setMethodCallHandler(null)
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
