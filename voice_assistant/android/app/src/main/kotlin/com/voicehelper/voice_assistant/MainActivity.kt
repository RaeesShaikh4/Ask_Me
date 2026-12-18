package com.voicehelper.voice_assistant

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private var channel: MethodChannel? = null
    private var launchedFromWidget = false

    override fun onCreate(savedInstanceState: Bundle?) {
        launchedFromWidget = isWidgetIntent(intent)
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "consumeLaunchRequest" -> {
                    val value = launchedFromWidget
                    launchedFromWidget = false
                    // Clear the action so a later recreation doesn't listen again.
                    intent?.action = Intent.ACTION_MAIN
                    result.success(value)
                }
                else -> result.notImplemented()
            }
        }
        channel = ch
    }

    // The app was already open and the widget was tapped again.
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (isWidgetIntent(intent)) {
            channel?.invokeMethod("startListening", null)
            intent.action = Intent.ACTION_MAIN
        }
    }

    private fun isWidgetIntent(intent: Intent?): Boolean = intent?.action == WIDGET_ACTION

    companion object {
        const val WIDGET_ACTION = "com.voicehelper.voice_assistant.LISTEN"
        private const val CHANNEL = "voice_assistant/launch"
    }
}
