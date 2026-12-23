// Klhyeti's Android activity: Flutter's own, plus two small channels:
// "klhyeti/tick" for the vibration tick (lib/widgets/haptics.dart), and
// "klhyeti/wifi" to hear other devices' "where are you?" questions
// (lib/sync/finder.dart).
//
// tool/post_create.sh writes this over the MainActivity.kt that
// `flutter create` makes, keeping that file's first line: its package,
// which depends on APP_ORG.
//
// Why not Flutter's own HapticFeedback: it asks the window for a "haptic
// feedback constant", and some phones map the light ones to nothing. This
// asks the vibrator itself for a short click instead. On Android 13 and
// later the click is marked as touch feedback, so the phone's own
// touch-vibration setting still turns it off; older versions have no such
// mark.
//
// Why the Wi-Fi channel: to save battery, Android's Wi-Fi drops every
// broadcast packet unless some app holds a "multicast lock", and the
// questions are broadcasts. The lock is held only while the sync service
// listens, that is while the app is open; it lets go in the background.

import android.content.Context
import android.net.wifi.WifiManager
import android.os.Build
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var broadcasts: WifiManager.MulticastLock? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "klhyeti/tick")
            .setMethodCallHandler { call, result ->
                if (call.method == "tick") {
                    tick()
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "klhyeti/wifi")
            .setMethodCallHandler { call, result ->
                if (call.method == "hold" || call.method == "release") {
                    try {
                        hearBroadcasts(call.method == "hold")
                        result.success(null)
                    } catch (e: RuntimeException) {
                        result.error("wifi", e.message, null)
                    }
                } else {
                    result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        hearBroadcasts(false)
        super.onDestroy()
    }

    private fun hearBroadcasts(hear: Boolean) {
        if (!hear) {
            broadcasts?.let { if (it.isHeld) it.release() }
            return
        }
        val lock = broadcasts
            ?: (applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager)
                ?.createMulticastLock("klhyeti finder")
                ?.also {
                    it.setReferenceCounted(false)
                    broadcasts = it
                }
        if (lock != null && !lock.isHeld) lock.acquire()
    }

    @Suppress("DEPRECATION")
    private fun tick() {
        val vibrator: Vibrator? =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val manager = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                manager?.defaultVibrator
            } else {
                getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
            }
        if (vibrator == null || !vibrator.hasVibrator()) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            vibrator.vibrate(
                VibrationEffect.createPredefined(VibrationEffect.EFFECT_CLICK),
                VibrationAttributes.createForUsage(VibrationAttributes.USAGE_TOUCH)
            )
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            vibrator.vibrate(VibrationEffect.createPredefined(VibrationEffect.EFFECT_CLICK))
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            vibrator.vibrate(VibrationEffect.createOneShot(15, VibrationEffect.DEFAULT_AMPLITUDE))
        } else {
            vibrator.vibrate(15)
        }
    }
}
