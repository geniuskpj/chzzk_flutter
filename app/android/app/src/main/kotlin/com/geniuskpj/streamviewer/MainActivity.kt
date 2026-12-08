package com.geniuskpj.streamviewer

import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.graphics.drawable.Icon
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.res.Configuration
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.util.Rational
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        var activeInstance: MainActivity? = null
        private const val ACTION_PIP_PLAY_PAUSE = "app.streamviewer.action.PIP_PLAY_PAUSE"
    }

    private val channelName = "app.streamviewer/playback"
    private val pipPlayPauseReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            playbackChannel?.invokeMethod("onPipPlayPause", null)
        }
    }
    private var playbackChannel: MethodChannel? = null
    private var playbackActive = false
    private var pipStalled = false
    private var videoWidth = 16
    private var videoHeight = 9
    private var streamTitle = "Live stream"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        activeInstance = this
        val filter = IntentFilter(ACTION_PIP_PLAY_PAUSE)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(pipPlayPauseReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(pipPlayPauseReceiver, filter)
        }
    }

    fun requestBackgroundStop() {
        playbackChannel?.invokeMethod("onBackgroundStop", null)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        playbackChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        playbackChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "isPipSupported" -> result.success(isPipSupported())
                "getPipState" -> result.success(
                    Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && isInPictureInPictureMode
                )
                "setPlaybackState" -> {
                    playbackActive = call.argument<Boolean>("playing") ?: false
                    pipStalled = call.argument<Boolean>("stalled") ?: false
                    videoWidth = (call.argument<Number>("width")?.toInt() ?: 16).coerceAtLeast(1)
                    videoHeight = (call.argument<Number>("height")?.toInt() ?: 9).coerceAtLeast(1)
                    streamTitle = call.argument<String>("title") ?: "Live stream"
                    updatePipParams()
                    if (!playbackActive) stopBackgroundService()
                    result.success(null)
                }
                "enterPip" -> result.success(enterPip())
                "backgroundPlay" -> {
                    if (!playbackActive) {
                        result.success(false)
                    } else {
                        startBackgroundService()
                        result.success(moveTaskToBack(true))
                    }
                }
                "stopBackground" -> {
                    stopBackgroundService()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun isPipSupported(): Boolean {
        return Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
    }

    private fun pipAspectRatio(): Rational {
        val width = videoWidth.coerceAtLeast(1)
        val height = videoHeight.coerceAtLeast(1)
        val ratio = width.toDouble() / height.toDouble()
        return when {
            ratio > 2.39 -> Rational(239, 100)
            ratio < 1.0 / 2.39 -> Rational(100, 239)
            else -> Rational(width, height)
        }
    }

    private fun pipParams(): PictureInPictureParams {
        val builder = PictureInPictureParams.Builder()
            .setAspectRatio(pipAspectRatio())
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setAutoEnterEnabled(playbackActive)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val showPlay = !playbackActive || pipStalled
            val title = if (showPlay) "Play" else "Pause"
            val icon = if (showPlay) android.R.drawable.ic_media_play else android.R.drawable.ic_media_pause
            val intent = PendingIntent.getBroadcast(
                this,
                3,
                Intent(this, MainActivity::class.java).apply { action = ACTION_PIP_PLAY_PAUSE },
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val remoteIcon = Icon.createWithResource(this, icon)
            builder.setActions(listOf(RemoteAction(remoteIcon, title, title, intent)))
        }
        return builder.build()
    }

    private fun updatePipParams() {
        if (isPipSupported()) setPictureInPictureParams(pipParams())
    }

    private fun enterPip(): Boolean {
        if (!isPipSupported() || !playbackActive) return false
        updatePipParams()
        return enterPictureInPictureMode(pipParams())
    }

    private fun startBackgroundService() {
        if (!playbackActive) return
        val intent = Intent(this, BackgroundPlaybackService::class.java).apply {
            action = BackgroundPlaybackService.ACTION_START
            putExtra(BackgroundPlaybackService.EXTRA_TITLE, streamTitle)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
    }

    private fun stopBackgroundService() {
        stopService(Intent(this, BackgroundPlaybackService::class.java))
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        // Android 12+ uses setAutoEnterEnabled. Older versions need this manual path.
        if (playbackActive && Build.VERSION.SDK_INT < Build.VERSION_CODES.S) enterPip()
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration,
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        playbackChannel?.invokeMethod("onPipChanged", isInPictureInPictureMode)
        updatePipParams()
        if (isInPictureInPictureMode) stopBackgroundService()
    }

    override fun onStart() {
        super.onStart()
        stopBackgroundService()
    }

    override fun onStop() {
        super.onStop()
        val inPip = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && isInPictureInPictureMode
        if (playbackActive && !inPip) startBackgroundService()
    }

    override fun onDestroy() {
        unregisterReceiver(pipPlayPauseReceiver)
        playbackChannel?.setMethodCallHandler(null)
        playbackChannel = null
        if (activeInstance === this) activeInstance = null
        super.onDestroy()
    }
}
