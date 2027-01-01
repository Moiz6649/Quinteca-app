package pt.quinteca.quinteca_home

import android.content.Context
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.window.OnBackInvokedCallback
import android.window.OnBackInvokedDispatcher
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executor

class MainActivity : FlutterActivity() {
    private val audio by lazy { getSystemService(Context.AUDIO_SERVICE) as AudioManager }
    private val main = Handler(Looper.getMainLooper())
    private var modeListener: Any? = null
    private var speakerSet = false
    private var channel: MethodChannel? = null
    private var backCallback: Any? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // The volume keys change the sound of the camera, not the ringer.
        volumeControlStream = AudioManager.STREAM_MUSIC
        // Android 16 handles Back itself on an app's first screen; take it
        // first and let the app decide (close a window, "press again", exit).
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val cb = OnBackInvokedCallback { sendBack() }
            onBackInvokedDispatcher.registerOnBackInvokedCallback(
                OnBackInvokedDispatcher.PRIORITY_OVERLAY, cb)
            backCallback = cb
        }
    }

    @Deprecated("Older Android")
    override fun onBackPressed() {
        sendBack()
    }

    private fun sendBack() {
        val ch = channel
        if (ch == null) {
            finishAndRemoveTask()
            return
        }
        ch.invokeMethod("back", null)
    }

    override fun onDestroy() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            (backCallback as? OnBackInvokedCallback)?.let {
                onBackInvokedDispatcher.unregisterOnBackInvokedCallback(it)
            }
        }
        backCallback = null
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "quinteca/app")
        channel = ch
        ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    // Second Back at the start of the panel: close the app.
                    "exit" -> {
                        finishAndRemoveTask()
                        result.success(null)
                    }
                    "speaker" -> {
                        useSpeaker()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onResume() {
        super.onResume()
        watchAudioMode()
        useSpeaker()
    }

    override fun onPause() {
        unwatchAudioMode()
        // Give the speaker choice back to the phone (calls, other apps).
        if (speakerSet && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            try { audio.clearCommunicationDevice() } catch (_: Exception) {}
            speakerSet = false
        }
        super.onPause()
    }

    /**
     * When the intercom's microphone is in use (Talk, Quick Reply) the web view
     * switches the phone to "call" mode, and Android then plays the camera
     * sound on the small earpiece. Send it to the loudspeaker instead, unless
     * headphones or a Bluetooth headset are connected.
     */
    private fun useSpeaker() {
        try {
            if (headsetConnected()) return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                if (audio.mode != AudioManager.MODE_IN_COMMUNICATION) return
                val speaker = audio.availableCommunicationDevices
                    .firstOrNull { it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER } ?: return
                if (audio.communicationDevice?.type != AudioDeviceInfo.TYPE_BUILTIN_SPEAKER) {
                    speakerSet = audio.setCommunicationDevice(speaker)
                }
            } else {
                @Suppress("DEPRECATION")
                if (audio.mode == AudioManager.MODE_IN_COMMUNICATION && !audio.isSpeakerphoneOn) {
                    audio.isSpeakerphoneOn = true
                }
            }
        } catch (_: Exception) {
        }
    }

    private fun headsetConnected(): Boolean {
        val outputs = audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        return outputs.any {
            it.type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                it.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
                it.type == AudioDeviceInfo.TYPE_USB_HEADSET ||
                it.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                it.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                    it.type == AudioDeviceInfo.TYPE_BLE_HEADSET)
        }
    }

    /** Re-applies the loudspeaker each time the web view changes the mode. */
    private fun watchAudioMode() {
        if (modeListener != null) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val listener = AudioManager.OnModeChangedListener { main.postDelayed({ useSpeaker() }, 150) }
            audio.addOnModeChangedListener(Executor { main.post(it) }, listener)
            modeListener = listener
        } else {
            // Older Android has no mode listener: check now and then.
            val tick = object : Runnable {
                override fun run() {
                    useSpeaker()
                    main.postDelayed(this, 1000)
                }
            }
            main.post(tick)
            modeListener = tick
        }
    }

    private fun unwatchAudioMode() {
        val l = modeListener ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && l is AudioManager.OnModeChangedListener) {
            audio.removeOnModeChangedListener(l)
        } else if (l is Runnable) {
            main.removeCallbacks(l)
        }
        modeListener = null
    }
}
