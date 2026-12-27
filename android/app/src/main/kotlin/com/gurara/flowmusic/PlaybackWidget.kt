package com.gurara.flowmusic

import android.app.Application
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Shader
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import com.ryanheise.audioservice.AudioService

// The launcher scales the cached bitmap into its 44 dp ImageView. Express
// the nested radius in bitmap pixels so the two arcs keep the same center.
internal fun sleeveRadius(bitmap: Float, size: Float, outer: Float, inset: Float): Float =
    bitmap * ((outer - inset) / size).coerceIn(0f, .5f)

/** Only this app's own session is ever observed. No notification access or polling. */
class FlowApplication : Application(), AudioService.SessionHost {
    internal val widgets by lazy { WidgetPlayback(this) }

    override fun onPlaybackSession(token: MediaSession.Token?) {
        widgets.bind(token)
    }
}

class PlaybackWidget : AppWidgetProvider() {
    private fun playback(context: Context) = (context.applicationContext as FlowApplication).widgets

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        playback(context).refresh()
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        id: Int,
        options: Bundle,
    ) {
        playback(context).refresh()
    }

    override fun onDisabled(context: Context) {
        playback(context).detach()
    }

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            PREVIOUS, TOGGLE, NEXT -> playback(context).dispatch(intent.action)
            else -> super.onReceive(context, intent)
        }
    }

    companion object {
        internal const val PREVIOUS = "com.gurara.flowmusic.widget.PREVIOUS"
        internal const val TOGGLE = "com.gurara.flowmusic.widget.TOGGLE"
        internal const val NEXT = "com.gurara.flowmusic.widget.NEXT"
    }
}

internal class WidgetPlayback(private val app: Application) {
    private val manager = AppWidgetManager.getInstance(app)
    private val component = ComponentName(app, PlaybackWidget::class.java)
    private val handler = Handler(Looper.getMainLooper())
    private var token: MediaSession.Token? = null
    private var controller: MediaController? = null
    private var thumbnail: Bitmap? = null
    private var imageId: String? = null
    private val refreshTask = Runnable { refresh() }
    private val callback = object : MediaController.Callback() {
        override fun onPlaybackStateChanged(state: PlaybackState?) = schedule()
        override fun onMetadataChanged(metadata: MediaMetadata?) {
            thumbnail = null
            schedule()
        }
        override fun onSessionDestroyed() = bind(null)
    }

    // A track change often sends metadata and playback events back-to-back.
    // Coalesce these into one RemoteViews binder transaction.
    private fun schedule() {
        handler.removeCallbacks(refreshTask)
        handler.postDelayed(refreshTask, 70)
    }

    fun bind(next: MediaSession.Token?) {
        if (token != next) detach()
        token = next
        refresh()
    }

    fun detach() {
        handler.removeCallbacks(refreshTask)
        controller?.unregisterCallback(callback)
        controller = null
        thumbnail = null
        imageId = null
    }

    fun dispatch(action: String?) {
        val session = controller
        if (session == null) {
            refresh()
            return
        }
        val controls = session.transportControls
        when (action) {
            PlaybackWidget.PREVIOUS -> controls.skipToPrevious()
            PlaybackWidget.NEXT -> controls.skipToNext()
            PlaybackWidget.TOGGLE ->
                if (isPlaying(session.playbackState)) controls.pause() else controls.play()
        }
    }

    private fun isPlaying(state: PlaybackState?) = when (state?.state) {
        PlaybackState.STATE_PLAYING, PlaybackState.STATE_BUFFERING,
        PlaybackState.STATE_CONNECTING -> true
        else -> false
    }

    fun refresh() {
        val ids = manager.getAppWidgetIds(component)
        if (ids.isEmpty()) {
            detach()
            return
        }
        if (controller == null) {
            controller = token?.let { MediaController(app, it) }
            controller?.registerCallback(callback, handler)
        }
        val state = controller?.playbackState
        val data = controller?.metadata?.takeIf {
            state != null && state.state != PlaybackState.STATE_NONE
        }
        val id = data?.getString(MediaMetadata.METADATA_KEY_MEDIA_ID)
        if (id != imageId || thumbnail == null) {
            thumbnail = data?.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART)?.let(::sleeve)
            imageId = id
        }
        for (widgetId in ids) {
            val options = manager.getAppWidgetOptions(widgetId)
            val narrow = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 280)
            val wide = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, narrow)
            val portrait = card(narrow, state, data)
            val views = if (wide == narrow) portrait else RemoteViews(card(wide, state, data), portrait)
            manager.updateAppWidget(widgetId, views)
        }
    }

    private fun intent(action: String) = PendingIntent.getBroadcast(
        app, 0, Intent(app, PlaybackWidget::class.java).setAction(action),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    private fun card(width: Int, state: PlaybackState?, data: MediaMetadata?): RemoteViews {
        val views = RemoteViews(app.packageName, R.layout.widget_player)
        val open = PendingIntent.getActivity(
            app, 0, Intent(app, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
                action = Intent.ACTION_MAIN
                addCategory(Intent.CATEGORY_LAUNCHER)
            }, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        views.setOnClickPendingIntent(R.id.widget_card, open)
        fun show(id: Int, enabled: Boolean) =
            views.setViewVisibility(id, if (enabled) View.VISIBLE else View.GONE)

        val active = state != null && data != null
        show(R.id.widget_prev, active && width >= 272)
        show(R.id.widget_next, active && width >= 185)
        show(R.id.widget_art, width >= 242 || (!active && width >= 200))
        show(R.id.widget_clock, active && width >= 392)
        if (thumbnail == null) views.setImageViewResource(R.id.widget_art, R.drawable.ic_stat_flow)
        if (data == null || state == null) {
            views.setTextViewText(R.id.widget_title, app.getString(R.string.widget_idle))
            views.setTextViewText(R.id.widget_artist, app.getString(R.string.widget_open))
            views.setImageViewResource(R.id.widget_toggle, R.drawable.widget_play)
            views.setChronometer(R.id.widget_clock, SystemClock.elapsedRealtime(), null, false)
            views.setOnClickPendingIntent(R.id.widget_toggle, open)
            views.setContentDescription(R.id.widget_toggle, app.getString(R.string.widget_open))
            return views
        }
        views.setTextViewText(R.id.widget_title, data.getString(MediaMetadata.METADATA_KEY_TITLE))
        views.setTextViewText(R.id.widget_artist, data.getString(MediaMetadata.METADATA_KEY_ARTIST))
        thumbnail?.let { views.setImageViewBitmap(R.id.widget_art, it) }
        val playing = isPlaying(state)
        val label = if (playing) R.string.widget_pause else R.string.widget_play
        val symbol = if (playing) R.drawable.widget_pause else R.drawable.widget_play
        views.setContentDescription(R.id.widget_toggle, app.getString(label))
        views.setImageViewResource(R.id.widget_toggle, symbol)
        views.setOnClickPendingIntent(R.id.widget_prev, intent(PlaybackWidget.PREVIOUS))
        views.setOnClickPendingIntent(R.id.widget_toggle, intent(PlaybackWidget.TOGGLE))
        views.setOnClickPendingIntent(R.id.widget_next, intent(PlaybackWidget.NEXT))

        // The launcher advances the elapsed label itself. No wake-ups from
        // Dart, timers, foreground workers or repeated bitmap uploads.
        val now = SystemClock.elapsedRealtime()
        val running = state.state == PlaybackState.STATE_PLAYING
        val elapsed = if (running) {
            ((now - state.lastPositionUpdateTime) * state.playbackSpeed).toLong()
        } else 0L
        views.setChronometer(
            R.id.widget_clock, now - (state.position + elapsed).coerceAtLeast(0L),
            null, running && width >= 392,
        )
        return views
    }

    private fun sleeve(image: Bitmap): Bitmap {
        val res = app.resources
        val size = res.getDimensionPixelSize(R.dimen.widget_cover_size).toFloat()
        val side = maxOf(144f, size)
        val radius = sleeveRadius(
            side,
            size,
            res.getDimension(R.dimen.widget_corner),
            res.getDimensionPixelSize(R.dimen.widget_inset).toFloat(),
        )
        val target = Bitmap.createBitmap(side.toInt(), side.toInt(), Bitmap.Config.ARGB_8888)
        val scale = side / minOf(image.width, image.height)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        paint.shader = BitmapShader(image, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP).apply {
            setLocalMatrix(Matrix().apply {
                setScale(scale, scale)
                postTranslate((side - image.width * scale) / 2f, (side - image.height * scale) / 2f)
            })
        }
        Canvas(target).drawRoundRect(0f, 0f, side, side, radius, radius, paint)
        return target
    }
}
