package com.example.harvis_mobile

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.drawable.Icon
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.KeyEvent
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

/**
 * Posts a second notification with Xiaomi's miui.focus.* extras so the phone
 * shows a Hyper Island (summary pill + expanded card) on HyperOS 3. On any
 * other phone status() returns not_xiaomi and nothing is posted.
 *
 * The actions (previous/toggle/next) are registered as native Notification
 * Actions on miui.focus.action_* and forwarded to the media session as media
 * key events, so audio_service's HarvisAudioHandler drives the real player.
 *
 * Unverified against a real device: the three-button expanded layout template.
 * hintInfo/actions cover the toggle and the media notification floats on its
 * own via the system MediaStyle. Previous/next are registered but not placed
 * in a custom three-button template yet (see TODO).
 */
object HyperIsland {
    private const val CHANNEL_NAME = "harvis/hyper_island"
    private const val NOTIF_CHANNEL = "harvis_island"
    private const val NOTIF_ID = 4201

    const val ACTION_PREV = "com.example.harvis_mobile.ISLAND_PREV"
    const val ACTION_TOGGLE = "com.example.harvis_mobile.ISLAND_TOGGLE"
    const val ACTION_NEXT = "com.example.harvis_mobile.ISLAND_NEXT"

    fun register(engine: FlutterEngine, ctx: Context) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL_NAME)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(status(ctx))
                    "show" -> {
                        if (status(ctx) == "ok") {
                            show(
                                ctx,
                                call.argument<String>("title") ?: "",
                                call.argument<String>("artist") ?: "",
                                call.argument<Boolean>("playing") ?: false,
                                call.argument<ByteArray>("art"),
                            )
                        }
                        result.success(null)
                    }
                    "hide" -> {
                        nm(ctx).cancel(NOTIF_ID)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun nm(ctx: Context) =
        ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    private fun status(ctx: Context): String {
        if (!Build.MANUFACTURER.equals("xiaomi", ignoreCase = true)) return "not_xiaomi"
        return if (hasFocusPermission(ctx)) "ok" else "no_focus_permission"
    }

    // Verified against Xiaomi's Development Guide (dev.mi.com detail?pId=2131):
    // content://miui.statusbar.notification.public -> canShowFocus(package).
    private fun hasFocusPermission(ctx: Context): Boolean = try {
        val extras = Bundle().apply { putString("package", ctx.packageName) }
        val res = ctx.contentResolver.call(
            Uri.parse("content://miui.statusbar.notification.public"),
            "canShowFocus", null, extras,
        )
        res?.getBoolean("canShowFocus", false) ?: false
    } catch (e: Exception) {
        false
    }

    private fun action(ctx: Context, name: String, androidDrawable: Int, label: String): Notification.Action {
        val pi = PendingIntent.getBroadcast(
            ctx, name.hashCode(),
            Intent(name).setPackage(ctx.packageName).addFlags(Intent.FLAG_RECEIVER_FOREGROUND),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return Notification.Action.Builder(
            Icon.createWithResource("android", androidDrawable), label, pi,
        ).build()
    }

    private fun show(ctx: Context, title: String, artist: String, playing: Boolean, art: ByteArray?) {
        val manager = nm(ctx)
        if (manager.getNotificationChannel(NOTIF_CHANNEL) == null) {
            manager.createNotificationChannel(
                NotificationChannel(NOTIF_CHANNEL, "HARVIS island", NotificationManager.IMPORTANCE_HIGH),
            )
        }

        val artIcon: Icon = art
            ?.let { BitmapFactory.decodeByteArray(it, 0, it.size) }
            ?.let { Icon.createWithBitmap(Bitmap.createScaledBitmap(it, 96, 96, true)) }
            ?: Icon.createWithResource(ctx, R.mipmap.ic_launcher)

        val t = JSONObject.quote(title)
        val a = JSONObject.quote(artist)
        // Fields follow Xiaomi's Development Guide. The three-button expanded
        // layout needs a template from Xiaomi's template library; until one is
        // found, play/pause uses hintInfo and previous/next stay registered as
        // actions but are not placed in a layout.
        val param = """
        {"param_v2":{
          "protocol":1,"business":"music","updatable":true,"enableFloat":true,
          "ticker":$t,"aodTitle":$t,
          "param_island":{"islandProperty":1,
            "bigIslandArea":{
              "imageTextInfoLeft":{"type":1,
                "picInfo":{"type":1,"pic":"miui.focus.pic_art"},
                "miui.focus.paramtextInfo":{"title":$t,"content":$a}},
              "picInfo":{"type":1,"pic":"miui.focus.pic_art"}},
            "smallIslandArea":{"picInfo":{"type":1,"pic":"miui.focus.pic_art"}}},
          "baseInfo":{"type":2,"title":$t,"content":$a},
          "hintInfo":{"type":1,"title":"${if (playing) "Pause" else "Play"}",
            "actionInfo":{"action":"miui.focus.action_toggle"}}
        }}""".trimIndent()

        val extras = Bundle().apply {
            putBundle("miui.focus.pics", Bundle().apply {
                putParcelable("miui.focus.pic_art", artIcon)
            })
            putBundle("miui.focus.actions", Bundle().apply {
                putParcelable("miui.focus.action_prev",
                    action(ctx, ACTION_PREV, android.R.drawable.ic_media_previous, "Previous"))
                putParcelable("miui.focus.action_toggle",
                    action(ctx, ACTION_TOGGLE,
                        if (playing) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
                        if (playing) "Pause" else "Play"))
                putParcelable("miui.focus.action_next",
                    action(ctx, ACTION_NEXT, android.R.drawable.ic_media_next, "Next"))
            })
        }

        val open = PendingIntent.getActivity(
            ctx, 0, ctx.packageManager.getLaunchIntentForPackage(ctx.packageName),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val n = Notification.Builder(ctx, NOTIF_CHANNEL)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(artist)
            .setContentIntent(open)
            .setOnlyAlertOnce(true)
            .setOngoing(true)
            .addExtras(extras)
            .build()
        n.extras.putString("miui.focus.param", param)
        manager.notify(NOTIF_ID, n)
    }
}

/**
 * Island buttons arrive here. Forwarded as media key events, which
 * audio_service's MediaSession turns into play, pause, skipToNext and
 * skipToPrevious on HarvisAudioHandler.
 */
class IslandActionReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        val key = when (intent.action) {
            HyperIsland.ACTION_PREV -> KeyEvent.KEYCODE_MEDIA_PREVIOUS
            HyperIsland.ACTION_TOGGLE -> KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE
            HyperIsland.ACTION_NEXT -> KeyEvent.KEYCODE_MEDIA_NEXT
            else -> return
        }
        val am = ctx.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        am.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, key))
        am.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_UP, key))
    }
}
