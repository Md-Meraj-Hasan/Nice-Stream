package com.nicestream.audio

import android.content.Intent
import android.os.Build
import com.getcapacitor.JSObject
import com.getcapacitor.Plugin
import com.getcapacitor.PluginCall
import com.getcapacitor.PluginMethod
import com.getcapacitor.annotation.CapacitorPlugin

@CapacitorPlugin(name = "NiceStreamAudio")
class NiceStreamAudioPlugin : Plugin() {

    override fun load() {
        NiceStreamPlaybackService.onMediaAction = { action, seekMs ->
            val data = JSObject().apply {
                put("action", action)
                if (seekMs >= 0L) put("seekMs", seekMs)
            }
            notifyListeners("mediaAction", data)
        }
    }

    @PluginMethod
    fun updateMetadata(call: PluginCall) {
        val intent = Intent(context, NiceStreamPlaybackService::class.java).apply {
            action = NiceStreamPlaybackService.ACTION_UPDATE
            putExtra("title", call.getString("title", "NiceStream"))
            putExtra("artist", call.getString("artist", ""))
            putExtra("album", call.getString("album", "NiceStream"))
            putExtra("artworkUrl", call.getString("artworkUrl", ""))
            putExtra("durationMs", (call.getDouble("durationMs", 0.0) ?: 0.0).toLong())
            putExtra("positionMs", (call.getDouble("positionMs", 0.0) ?: 0.0).toLong())
            putExtra("isPlaying", call.getBoolean("isPlaying", false) ?: false)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.startForegroundService(intent)
        } else {
            context.startService(intent)
        }
        call.resolve()
    }

    @PluginMethod
    fun setPlaybackState(call: PluginCall) {
        val intent = Intent(context, NiceStreamPlaybackService::class.java).apply {
            action = NiceStreamPlaybackService.ACTION_STATE
            putExtra("durationMs", (call.getDouble("durationMs", 0.0) ?: 0.0).toLong())
            putExtra("positionMs", (call.getDouble("positionMs", 0.0) ?: 0.0).toLong())
            putExtra("isPlaying", call.getBoolean("isPlaying", false) ?: false)
        }
        context.startService(intent)
        call.resolve()
    }

    @PluginMethod
    fun stopService(call: PluginCall) {
        val intent = Intent(context, NiceStreamPlaybackService::class.java).apply {
            action = NiceStreamPlaybackService.ACTION_STOP
        }
        context.startService(intent)
        call.resolve()
    }
}
