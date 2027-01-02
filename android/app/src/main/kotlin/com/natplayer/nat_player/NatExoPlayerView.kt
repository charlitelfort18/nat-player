package com.natplayer.nat_player

import android.content.Context
import android.graphics.Color
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.util.TypedValue
import android.view.View
import android.view.ViewGroup
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.CaptionStyleCompat
import androidx.media3.ui.PlayerView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

class NatExoPlayerViewFactory(
    private val messenger: BinaryMessenger,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        return NatExoPlayerView(context, messenger, viewId)
    }
}

/**
 * Native Android Media3 / ExoPlayer PlatformView rendering zero-copy directly
 * onto a hardware SurfaceView (identical to the official Jellyfin Android TV app).
 */
@OptIn(UnstableApi::class)
class NatExoPlayerView(
    private val context: Context,
    messenger: BinaryMessenger,
    viewId: Int,
) : PlatformView, MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private val methodChannel =
        MethodChannel(messenger, "com.natplayer.nat_player/exo_player_$viewId")
    private val eventChannel =
        EventChannel(messenger, "com.natplayer.nat_player/exo_player_events_$viewId")

    private val handler = Handler(Looper.getMainLooper())
    private var eventSink: EventChannel.EventSink? = null
    private var disposed = false

    private val playerView: PlayerView
    private val exoPlayer: ExoPlayer

    private val tickRunnable = object : Runnable {
        override fun run() {
            if (disposed) return
            emitState()
            handler.postDelayed(this, 500L)
        }
    }

    init {
        val renderersFactory = DefaultRenderersFactory(context)
            .setExtensionRendererMode(DefaultRenderersFactory.EXTENSION_RENDERER_MODE_PREFER)
            .setEnableDecoderFallback(true)

        // Firestick-safe 24 MB memory cap prevents OOM kills during 4K / fast seek
        val loadControl = DefaultLoadControl.Builder()
            .setBufferDurationsMs(15_000, 45_000, 1_500, 3_000)
            .setTargetBufferBytes(24 * 1024 * 1024)
            .setPrioritizeTimeOverSizeThresholds(false)
            .build()

        val httpFactory = DefaultHttpDataSource.Factory()
            .setAllowCrossProtocolRedirects(true)
            .setConnectTimeoutMs(15_000)
            .setReadTimeoutMs(20_000)
            .setUserAgent("NAT Player/2.7.0 (AndroidTV; Media3)")

        val dataSourceFactory = DefaultDataSource.Factory(context, httpFactory)

        exoPlayer = ExoPlayer.Builder(context, renderersFactory)
            .setLoadControl(loadControl)
            .setMediaSourceFactory(DefaultMediaSourceFactory(dataSourceFactory))
            .build()

        // PlayerView defaults to SurfaceView (zero-copy MediaCodec -> Surface)
        playerView = PlayerView(context).apply {
            layoutParams = ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            )
            useController = false
            keepScreenOn = true
            isFocusable = false
            isFocusableInTouchMode = false
            setBackgroundColor(Color.BLACK)
            setShutterBackgroundColor(Color.BLACK)
            resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
            subtitleView?.apply {
                setApplyEmbeddedStyles(false)
                setApplyEmbeddedFontSizes(false)
                setStyle(
                    CaptionStyleCompat(
                        Color.WHITE,
                        Color.TRANSPARENT,
                        Color.TRANSPARENT,
                        CaptionStyleCompat.EDGE_TYPE_DROP_SHADOW,
                        Color.BLACK,
                        null,
                    ),
                )
                setFixedTextSize(TypedValue.COMPLEX_UNIT_SP, 22f)
                setBottomPaddingFraction(0.08f)
            }
            player = exoPlayer
        }

        exoPlayer.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(playbackState: Int) {
                emitState()
            }

            override fun onIsPlayingChanged(isPlaying: Boolean) {
                emitState()
            }

            override fun onTracksChanged(tracks: Tracks) {
                emitState()
            }

            override fun onPlayerError(error: PlaybackException) {
                emitState(errorMessage = "${error.errorCodeName}: ${error.message ?: "Playback error"}")
            }
        })

        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
        handler.post(tickRunnable)
    }

    override fun getView(): View = playerView

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        emitState()
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (disposed) {
            result.success(null)
            return
        }
        try {
            when (call.method) {
                "open" -> {
                    val url = call.argument<String>("url") ?: ""
                    val startMs = (call.argument<Number>("startPositionMs")?.toLong() ?: 0L)
                        .coerceAtLeast(0L)
                    val extSubs =
                        call.argument<List<Map<String, Any?>>>("externalSubtitles") ?: emptyList()

                    val subConfigs = extSubs.mapNotNull { sub ->
                        val subUrl = sub["url"] as? String ?: return@mapNotNull null
                        val lang = sub["language"] as? String
                        val label = sub["label"] as? String
                        val mime = sub["mimeType"] as? String ?: MimeTypes.TEXT_VTT
                        MediaItem.SubtitleConfiguration.Builder(Uri.parse(subUrl))
                            .setMimeType(mime)
                            .setLanguage(lang)
                            .setLabel(label)
                            .build()
                    }

                    val mediaItemBuilder = MediaItem.Builder()
                        .setUri(Uri.parse(url))
                        .setSubtitleConfigurations(subConfigs)

                    // Explicitly hint HLS when URL points to Jellyfin's master.m3u8
                    if (url.contains(".m3u8", ignoreCase = true)) {
                        mediaItemBuilder.setMimeType(MimeTypes.APPLICATION_M3U8)
                    }

                    exoPlayer.setMediaItem(mediaItemBuilder.build(), startMs)
                    exoPlayer.prepare()
                    exoPlayer.playWhenReady = true
                    result.success(true)
                }

                "play" -> {
                    exoPlayer.play()
                    result.success(true)
                }

                "pause" -> {
                    exoPlayer.pause()
                    result.success(true)
                }

                "togglePlayPause" -> {
                    if (exoPlayer.isPlaying) exoPlayer.pause() else exoPlayer.play()
                    result.success(true)
                }

                "seekTo" -> {
                    val ms = (call.argument<Number>("positionMs")?.toLong() ?: 0L).coerceAtLeast(0L)
                    exoPlayer.seekTo(ms)
                    emitState()
                    result.success(true)
                }

                "setSpeed" -> {
                    val speed = (call.argument<Number>("speed")?.toFloat() ?: 1.0f)
                        .coerceIn(0.25f, 3.0f)
                    exoPlayer.playbackParameters = PlaybackParameters(speed)
                    result.success(true)
                }

                "setVolume" -> {
                    val vol = (call.argument<Number>("volume")?.toFloat() ?: 1.0f)
                        .coerceIn(0.0f, 1.0f)
                    exoPlayer.volume = vol
                    result.success(true)
                }

                "setFillScreen" -> {
                    val fill = call.argument<Boolean>("fill") ?: false
                    playerView.resizeMode = if (fill) {
                        AspectRatioFrameLayout.RESIZE_MODE_ZOOM
                    } else {
                        AspectRatioFrameLayout.RESIZE_MODE_FIT
                    }
                    result.success(true)
                }

                "selectAudioTrack" -> {
                    val groupIndex = call.argument<Int>("groupIndex") ?: -1
                    val trackIndex = call.argument<Int>("trackIndex") ?: 0
                    selectTrack(C.TRACK_TYPE_AUDIO, groupIndex, trackIndex)
                    result.success(true)
                }

                "selectSubtitleTrack" -> {
                    val groupIndex = call.argument<Int>("groupIndex") ?: -1
                    val trackIndex = call.argument<Int>("trackIndex") ?: 0
                    selectTrack(C.TRACK_TYPE_TEXT, groupIndex, trackIndex)
                    result.success(true)
                }

                "disableSubtitles" -> {
                    val params = exoPlayer.trackSelectionParameters
                        .buildUpon()
                        .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
                        .build()
                    exoPlayer.trackSelectionParameters = params
                    emitState()
                    result.success(true)
                }

                "stop" -> {
                    exoPlayer.stop()
                    result.success(true)
                }

                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("EXO_ERROR", e.message, null)
        }
    }

    private fun selectTrack(trackType: Int, targetGroupIndex: Int, targetTrackIndex: Int) {
        val groups = exoPlayer.currentTracks.groups
        if (targetGroupIndex < 0 || targetGroupIndex >= groups.size) return
        val group = groups[targetGroupIndex]
        if (group.type != trackType) return
        val safeTrack = targetTrackIndex.coerceIn(0, group.length - 1)
        val params = exoPlayer.trackSelectionParameters
            .buildUpon()
            .setTrackTypeDisabled(trackType, false)
            .clearOverridesOfType(trackType)
            .addOverride(TrackSelectionOverride(group.mediaTrackGroup, listOf(safeTrack)))
            .build()
        exoPlayer.trackSelectionParameters = params
        emitState()
    }

    private fun emitState(errorMessage: String? = null) {
        val sink = eventSink ?: return
        if (disposed) return

        val audioTracks = mutableListOf<Map<String, Any?>>()
        val subtitleTracks = mutableListOf<Map<String, Any?>>()
        val groups = exoPlayer.currentTracks.groups

        for (gIdx in 0 until groups.size) {
            val group = groups[gIdx]
            if (group.type != C.TRACK_TYPE_AUDIO && group.type != C.TRACK_TYPE_TEXT) continue
            for (tIdx in 0 until group.length) {
                val fmt = group.getTrackFormat(tIdx)
                val info = mapOf(
                    "groupIndex" to gIdx,
                    "trackIndex" to tIdx,
                    "id" to (fmt.id ?: "${gIdx}_$tIdx"),
                    "label" to (fmt.label ?: ""),
                    "language" to (fmt.language ?: ""),
                    "codec" to (fmt.sampleMimeType ?: fmt.codecs ?: ""),
                    "channels" to fmt.channelCount,
                    "selected" to group.isTrackSelected(tIdx),
                    "supported" to group.isTrackSupported(tIdx),
                )
                if (group.type == C.TRACK_TYPE_AUDIO) {
                    audioTracks.add(info)
                } else {
                    subtitleTracks.add(info)
                }
            }
        }

        val duration = exoPlayer.duration.let { if (it == C.TIME_UNSET || it < 0) 0L else it }
        val position = exoPlayer.currentPosition.coerceAtLeast(0L)
        val buffered = exoPlayer.bufferedPosition.coerceAtLeast(0L)

        val payload = hashMapOf<String, Any?>(
            "positionMs" to position,
            "durationMs" to duration,
            "bufferedPositionMs" to buffered,
            "isPlaying" to exoPlayer.isPlaying,
            "isBuffering" to (exoPlayer.playbackState == Player.STATE_BUFFERING),
            "isCompleted" to (exoPlayer.playbackState == Player.STATE_ENDED),
            "audioTracks" to audioTracks,
            "subtitleTracks" to subtitleTracks,
        )
        if (errorMessage != null) {
            payload["error"] = errorMessage
        }
        sink.success(payload)
    }

    override fun dispose() {
        if (disposed) return
        disposed = true
        handler.removeCallbacks(tickRunnable)
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
        eventSink = null
        playerView.player = null
        exoPlayer.stop()
        exoPlayer.release()
    }
}
