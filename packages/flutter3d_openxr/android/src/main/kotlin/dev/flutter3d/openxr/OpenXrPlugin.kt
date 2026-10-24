package dev.flutter3d.openxr

import android.app.Activity

import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding

/**
 * Hands the current activity to the OpenXR shim.
 *
 * ## Why this exists at all
 *
 * OpenXR on Android cannot make an instance without the Java VM and the
 * activity it will draw for, and a Dart isolate has no way to name either.
 * The shim (`csrc/f3d_openxr.c`, built by the package's hook into
 * `libf3d_openxr.so`) keeps a global reference to whatever this hands it;
 * the session reads nothing else from Java.
 *
 * ## What is deliberately not here
 *
 * No method channel and no OpenXR call: the frame loop runs in C on a thread
 * of its own, and a call through a channel would put the platform thread
 * between the runtime and its pace.
 */
class OpenXrPlugin : FlutterPlugin, ActivityAware {
    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {}

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {}

    override fun onAttachedToActivity(binding: ActivityPluginBinding) = hand(binding.activity)

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        hand(binding.activity)

    override fun onDetachedFromActivityForConfigChanges() = hand(null)

    override fun onDetachedFromActivity() = hand(null)

    private fun hand(activity: Activity?) {
        if (!loaded) return
        nativeSetActivity(activity)
    }

    companion object {
        /**
         * Whether the shim is in the app. A build without it (no network for
         * the SDK when the hook ran) still starts; the session then refuses.
         */
        private val loaded: Boolean =
            try {
                System.loadLibrary("f3d_openxr")
                true
            } catch (e: UnsatisfiedLinkError) {
                false
            }

        @JvmStatic
        private external fun nativeSetActivity(activity: Activity?)
    }
}
