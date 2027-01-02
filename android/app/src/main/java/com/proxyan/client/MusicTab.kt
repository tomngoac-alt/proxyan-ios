package com.proxyan.client

import android.annotation.SuppressLint
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Typeface
import android.os.Handler
import android.os.Looper
import android.text.InputType
import android.util.LruCache
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

private object MusicThumbCache {
    private val cache = LruCache<String, Bitmap>(48)
    private val pool = Executors.newFixedThreadPool(3)
    private val main = Handler(Looper.getMainLooper())

    fun urlFor(track: MusicTrack): String {
        if (track.videoId.isNotBlank()) return "https://i.ytimg.com/vi/${track.videoId}/hqdefault.jpg"
        return track.thumbnailUrl.trim()
    }

    fun load(url: String, into: ImageView) {
        if (url.isBlank()) return
        into.tag = url
        cache.get(url)?.let {
            into.setImageBitmap(it)
            return
        }
        pool.execute {
            var conn: HttpURLConnection? = null
            try {
                conn = (URL(url).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 5000
                    readTimeout = 5000
                }
                if (conn.responseCode in 200..299) {
                    val bmp = BitmapFactory.decodeStream(conn.inputStream)
                    if (bmp != null) {
                        cache.put(url, bmp)
                        main.post {
                            if (into.tag == url) into.setImageBitmap(bmp)
                        }
                    }
                }
            } catch (_: Throwable) {
            } finally {
                try { conn?.disconnect() } catch (_: Throwable) {}
            }
        }
    }
}

private var showAndroidMusicVideo = false

@SuppressLint("SetJavaScriptEnabled")
fun MainActivity.ensureMusicWebView(): WebView {
    val existing = persistentMusicWebView
    if (existing != null) return existing
    val wv = WebView(this).apply {
        setBackgroundColor(AppColors.BG_DARK)
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        settings.mediaPlaybackRequiresUserGesture = false
        settings.cacheMode = WebSettings.LOAD_DEFAULT
        webChromeClient = WebChromeClient()
        webViewClient = WebViewClient()
        addJavascriptInterface(object {
            @JavascriptInterface
            fun onState(state: String) {
                runOnUiThread {
                    when {
                        state == "ended" -> MusicController.playNext(this@ensureMusicWebView, fromEnded = true)
                        state == "playing" -> {
                            MusicController.isPlaying = true
                            MusicController.notifyChanged()
                        }
                        state == "paused" -> {
                            MusicController.isPlaying = false
                            MusicController.notifyChanged()
                        }
                        state.startsWith("time|") -> {
                            val parts = state.split("|")
                            val ct = parts.getOrNull(1)?.toDoubleOrNull()
                            val dur = parts.getOrNull(2)?.toDoubleOrNull()
                            if (ct != null && dur != null && dur > 0.0) {
                                MusicController.currentTimeSec = ct
                                MusicController.durationSec = dur
                                MusicController.notifyChanged()
                            }
                        }
                    }
                }
            }
        }, "AndroidMusicBridge")
    }
    persistentMusicWebView = wv
    MusicController.webPlayCallback = { vid ->
        val safeId = vid.filter { it.isLetterOrDigit() || it == '_' || it == '-' }
        if (safeId.isNotEmpty()) {
            wv.onResume()
            wv.resumeTimers()
            val html = """
                <!DOCTYPE html>
                <html><head><meta name="viewport" content="width=device-width,initial-scale=1">
                <style>html,body,#player{margin:0;padding:0;width:100%;height:100%;background:#0B1324;overflow:hidden;}</style>
                <script>
                (function(){
                  try{
                    Object.defineProperty(document,'hidden',{get:function(){return false;},configurable:true});
                    Object.defineProperty(document,'visibilityState',{get:function(){return 'visible';},configurable:true});
                    document.addEventListener('visibilitychange',function(e){e.stopImmediatePropagation();},true);
                  }catch(err){}
                })();
                </script>
                </head><body><div id="player"></div>
                <script src="https://www.youtube.com/iframe_api"></script>
                <script>
                var ytPlayer;
                function onYouTubeIframeAPIReady(){
                  ytPlayer=new YT.Player('player',{
                    host:'https://www.youtube-nocookie.com',
                    videoId:'$safeId',
                    playerVars:{autoplay:1,playsinline:1,rel:0,modestbranding:1,enablejsapi:1},
                    events:{
                      onReady:function(e){try{if(${MusicController.playbackSpeed}!==1) e.target.setPlaybackRate(${MusicController.playbackSpeed});e.target.playVideo();}catch(err){}},
                      onStateChange:function(e){
                        try{
                          if(e.data===0) AndroidMusicBridge.onState('ended');
                          else if(e.data===1) AndroidMusicBridge.onState('playing');
                          else if(e.data===2) AndroidMusicBridge.onState('paused');
                        }catch(err){}
                      }
                    }
                  });
                  setInterval(function(){
                    try{
                      if(ytPlayer&&ytPlayer.getCurrentTime&&ytPlayer.getDuration){
                        var ct=ytPlayer.getCurrentTime()||0;
                        var dur=ytPlayer.getDuration()||0;
                        if(dur>0) AndroidMusicBridge.onState('time|'+ct.toFixed(1)+'|'+dur.toFixed(1));
                      }
                    }catch(err){}
                  },1000);
                }
                </script></body></html>
            """.trimIndent()
            wv.loadDataWithBaseURL("https://www.youtube-nocookie.com", html, "text/html", "utf-8", null)
        }
    }
    MusicController.webPauseCallback = {
        wv.evaluateJavascript("if(window.ytPlayer&&window.ytPlayer.pauseVideo){window.ytPlayer.pauseVideo();}", null)
    }
    MusicController.webResumeCallback = {
        wv.evaluateJavascript("if(window.ytPlayer&&window.ytPlayer.playVideo){window.ytPlayer.playVideo();}", null)
    }
    MusicController.webStopCallback = {
        wv.evaluateJavascript("if(window.ytPlayer&&window.ytPlayer.stopVideo){window.ytPlayer.stopVideo();}", null)
        wv.loadDataWithBaseURL(null, "<html><body style='background:#0B1324'></body></html>", "text/html", "utf-8", null)
    }
    MusicController.webSeekCallback = { sec ->
        wv.evaluateJavascript("if(window.ytPlayer&&window.ytPlayer.seekTo){window.ytPlayer.seekTo($sec,true);}", null)
    }
    MusicController.webSpeedCallback = { sp ->
        wv.evaluateJavascript("if(window.ytPlayer&&window.ytPlayer.setPlaybackRate){window.ytPlayer.setPlaybackRate($sp);}", null)
    }
    return wv
}

fun MainActivity.buildMusicTab(): View {
    val ctx = this
    val (scroll, root) = Ui.tabScroll(ctx)
    val webView = ensureMusicWebView()

    // Header + API Key toggle
    val headerRow = Ui.hRow(ctx)
    Ui.addRowItem(headerRow, Ui.text(ctx, "🎵 Proxyan Music", 20f, AppColors.TEXT_MAIN, bold = true), 1f)
    val hasKey = SharedStore.youtubeApiKey.isNotEmpty()
    val apiToggleBtn = Ui.smallButton(ctx, if (hasKey) "🔑 API Key ✓" else "🔑 Nhập API Key", AppColors.PILL_DARK, if (hasKey) AppColors.EMERALD else AppColors.AMBER, 30) {
        showMusicApiKeyBox = !showMusicApiKeyBox
        rebuildCurrentTab()
    }
    headerRow.addView(apiToggleBtn)
    root.addView(headerRow)

    // Collapsible YouTube Data API v3 Key Card (stored locally only)
    if (showMusicApiKeyBox) {
        val keyCard = Ui.card(ctx, 12)
        keyCard.addView(Ui.sectionTitle(ctx, "YOUTUBE DATA API V3 KEY (LƯU CỤC BỘ TRÊN MÁY)", AppColors.CYAN))
        keyCard.addView(Ui.text(
            ctx,
            "Khóa chỉ lưu trên máy bạn để tìm bài hát YouTube. Khuyên giới hạn khóa chỉ dùng cho YouTube Data API v3 trên Google Cloud.",
            10.5f,
            AppColors.TEXT_SUB
        ).apply { setPadding(0, Ui.dp(ctx, 4), 0, Ui.dp(ctx, 6)) })
        var draftKey = SharedStore.youtubeApiKey
        val keyRow = Ui.hRow(ctx)
        val keyEt = Ui.editText(ctx, draftKey, "AIzaSy...", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD) { v ->
            draftKey = v
        }
        Ui.addRowItem(keyRow, keyEt, 1f)
        val saveKeyBtn = Ui.smallButton(ctx, "Lưu", AppColors.EMERALD, AppColors.TEXT_MAIN, 38) {
            SharedStore.youtubeApiKey = draftKey.trim()
            MusicController.errorMessage = ""
            showMusicApiKeyBox = false
            toast("✓ Đã lưu YouTube API Key cục bộ")
            rebuildCurrentTab()
        }.apply { Ui.setMargins(this, 8, 0, 0, 0) }
        keyRow.addView(saveKeyBtn)
        keyCard.addView(keyRow)
        root.addView(keyCard)
    }

    fun loadYoutubeQuery(q: String?) {
        val key = SharedStore.youtubeApiKey
        if (key.isBlank()) {
            MusicController.errorMessage = "Hãy nhập YouTube Data API v3 Key ở nút phía trên để tìm nhạc YouTube (hoặc nghe mục Radio Không QC 24/7 miễn phí)."
            MusicController.tracks = emptyList()
            rebuildCurrentTab()
            return
        }
        MusicController.isLoading = true
        MusicController.errorMessage = ""
        rebuildCurrentTab()
        NetworkChecker.fetchYoutubeMusic(key, q) { res ->
            MusicController.isLoading = false
            res.onSuccess { list ->
                MusicController.tracks = list
                MusicController.queue = list
                if (list.isEmpty()) MusicController.errorMessage = "Không tìm thấy bài hát phù hợp."
            }.onFailure { err ->
                MusicController.errorMessage = err.localizedMessage ?: "Lỗi tìm kiếm YouTube API"
            }
            rebuildCurrentTab()
        }
    }

    fun selectMusicCategory(cat: String) {
        MusicController.selectedCategory = cat
        MusicController.errorMessage = ""
        when (cat) {
            "radio" -> {
                MusicController.tracks = SharedStore.defaultAdFreeRadioStations
                MusicController.queue = MusicController.tracks
                rebuildCurrentTab()
            }
            "favorites" -> {
                val favs = SharedStore.loadMusicFavorites()
                MusicController.tracks = favs
                MusicController.queue = favs
                rebuildCurrentTab()
            }
            "recent" -> {
                val rec = SharedStore.loadMusicRecent()
                MusicController.tracks = rec
                MusicController.queue = rec
                rebuildCurrentTab()
            }
            "playlists" -> {
                val pls = SharedStore.loadMusicPlaylists()
                val first = pls.firstOrNull()?.tracks ?: emptyList()
                MusicController.tracks = first
                MusicController.queue = first
                rebuildCurrentTab()
            }
            "trending" -> loadYoutubeQuery(null)
            "vpop" -> loadYoutubeQuery("Nhạc trẻ V-Pop hot nhất audio")
            "lofi" -> loadYoutubeQuery("Lofi chill nhạc không lời thư giãn")
            "usuk" -> loadYoutubeQuery("US UK hits music audio")
            "remix" -> loadYoutubeQuery("Nhạc remix TikTok Việt Nam hay nhất")
            else -> loadYoutubeQuery(MusicController.searchQuery.ifBlank { null })
        }
    }

    // Search Row
    val searchRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 10), 0, 0) }
    val searchEt = Ui.editText(ctx, MusicController.searchQuery, "Tìm bài hát, ca sĩ trên YouTube Music...", InputType.TYPE_CLASS_TEXT) { v ->
        MusicController.searchQuery = v
    }
    Ui.addRowItem(searchRow, searchEt, 1f)
    val searchBtn = Ui.smallButton(ctx, if (MusicController.isLoading) "⏳" else "🔍", AppColors.BLUE, AppColors.TEXT_MAIN, 40) {
        val q = MusicController.searchQuery.trim()
        MusicController.selectedCategory = if (q.isEmpty()) "trending" else "search"
        loadYoutubeQuery(q.ifEmpty { null })
    }.apply { Ui.setMargins(this, 8, 0, 0, 0) }
    searchRow.addView(searchBtn)
    root.addView(searchRow)

    // Category Chips
    val cats = listOf(
        "radio" to "📻 Radio Không QC",
        "trending" to "🔥 Thịnh hành VN",
        "vpop" to "🇻🇳 V-Pop",
        "lofi" to "🎧 Lofi Chill",
        "usuk" to "🌍 US-UK",
        "remix" to "⚡ Remix",
        "favorites" to "❤️ Yêu thích",
        "recent" to "🕘 Gần đây",
        "playlists" to "📂 Playlist"
    )
    val catChips = cats.map { (id, lbl) ->
        Ui.chip(ctx, lbl, MusicController.selectedCategory == id, AppColors.EMERALD) {
            selectMusicCategory(id)
        }
    }
    root.addView(Ui.horizontalChips(ctx, catChips).apply {
        (layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8)
    })

    // Player Card (v6.0 YouTube Music Style: Large Cover Artwork + Video Toggle)
    val playerCard = Ui.card(ctx, 14)
    val playerHead = Ui.hRow(ctx)
    val playerBadgeTv = Ui.sectionTitle(ctx, "🎵 YOUTUBE MUSIC (CHẠY NỀN)", AppColors.CYAN)
    Ui.addRowItem(playerHead, playerBadgeTv, 1f)
    if (MusicController.currentTrack != null && MusicController.currentTrack?.isLiveRadio == false) {
        playerHead.addView(Ui.smallButton(ctx, if (showAndroidMusicVideo) "🖼 Ảnh bìa" else "📺 Video", AppColors.PILL_DARK, AppColors.TEXT_MAIN, 26) {
            showAndroidMusicVideo = !showAndroidMusicVideo
            rebuildCurrentTab()
        }.apply { Ui.setMargins(this, 0, 0, 6, 0) })
    }
    val countdownTv = Ui.text(ctx, "", 11f, AppColors.AMBER, bold = true, mono = true).apply {
        gravity = Gravity.END
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT)
    }
    playerHead.addView(countdownTv)
    playerCard.addView(playerHead)

    // Attach persistent WebView safely into current tab
    (webView.parent as? ViewGroup)?.removeView(webView)
    val showYtVideo = MusicController.currentTrack != null && MusicController.currentTrack?.isLiveRadio == false && showAndroidMusicVideo
    webView.layoutParams = LinearLayout.LayoutParams(
        ViewGroup.LayoutParams.MATCH_PARENT,
        if (showYtVideo) Ui.dp(ctx, 195) else Ui.dp(ctx, 1)
    ).apply { topMargin = Ui.dp(ctx, 8) }
    playerCard.addView(webView)

    // Large YouTube Music Cover Artwork when in Cover Art mode
    val curTrackForArt = MusicController.currentTrack
    if (curTrackForArt != null && !showYtVideo) {
        val artUrl = MusicThumbCache.urlFor(curTrackForArt)
        if (artUrl.isNotEmpty()) {
            val coverIv = ImageView(ctx).apply {
                scaleType = ImageView.ScaleType.CENTER_CROP
                background = Ui.roundedBg(ctx, AppColors.PILL_DARK, 12)
                clipToOutline = true
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, Ui.dp(ctx, 195)).apply {
                    topMargin = Ui.dp(ctx, 6)
                }
            }
            MusicThumbCache.load(artUrl, coverIv)
            playerCard.addView(coverIv)
        }
    }

    val nowTitleTv = Ui.text(ctx, "", 16f, AppColors.TEXT_MAIN, bold = true).apply {
        setPadding(0, Ui.dp(ctx, 10), 0, 0)
    }
    val nowSubTv = Ui.text(ctx, "", 12.5f, AppColors.TEXT_SUB).apply {
        setPadding(0, Ui.dp(ctx, 2), 0, Ui.dp(ctx, 10))
    }
    playerCard.addView(nowTitleTv)
    playerCard.addView(nowSubTv)

    // v6.1 Live SeekBar + Time Labels
    val seekBox = LinearLayout(ctx).apply {
        orientation = LinearLayout.VERTICAL
        visibility = View.GONE
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            bottomMargin = Ui.dp(ctx, 8)
        }
    }
    val seekBar = android.widget.SeekBar(ctx).apply {
        max = 1000
        setOnSeekBarChangeListener(object : android.widget.SeekBar.OnSeekBarChangeListener {
            override fun onProgressChanged(sb: android.widget.SeekBar?, p: Int, fromUser: Boolean) {}
            override fun onStartTrackingTouch(sb: android.widget.SeekBar?) {}
            override fun onStopTrackingTouch(sb: android.widget.SeekBar?) {
                val dur = MusicController.durationSec
                if (dur > 0.0 && sb != null) {
                    MusicController.seekTo((sb.progress / 1000.0) * dur)
                }
            }
        })
    }
    val timeRow = Ui.hRow(ctx)
    val curTimeTv = Ui.text(ctx, "00:00", 10.5f, AppColors.TEXT_SUB, mono = true)
    val durTimeTv = Ui.text(ctx, "00:00", 10.5f, AppColors.TEXT_SUB, mono = true).apply { gravity = Gravity.END }
    Ui.addRowItem(timeRow, curTimeTv, 1f)
    Ui.addRowItem(timeRow, durTimeTv, 1f)
    seekBox.addView(seekBar)
    seekBox.addView(timeRow)
    playerCard.addView(seekBox)

    val ctrlRow = Ui.hRow(ctx)
    val shufBtn = Ui.actionButton(ctx, "🔀", if (MusicController.shuffleEnabled) AppColors.BLUE else AppColors.PILL_DARK, heightDp = 38, textSizeSp = 15f) {
        MusicController.shuffleEnabled = !MusicController.shuffleEnabled
        rebuildCurrentTab()
    }
    val prevBtn = Ui.actionButton(ctx, "⏮", AppColors.PILL_DARK, heightDp = 38, textSizeSp = 15f) {
        MusicController.playPrevious(ctx)
        rebuildCurrentTab()
    }
    val playBtn = Ui.actionButton(ctx, "▶ Phát", AppColors.EMERALD, heightDp = 38, textSizeSp = 12.5f) {
        MusicController.togglePlayPause(ctx)
        rebuildCurrentTab()
    }
    val nextBtn = Ui.actionButton(ctx, "⏭", AppColors.PILL_DARK, heightDp = 38, textSizeSp = 15f) {
        MusicController.playNext(ctx)
        rebuildCurrentTab()
    }
    val repBtn = Ui.actionButton(ctx, if (MusicController.repeatOne) "🔂" else "🔁", if (MusicController.repeatOne) AppColors.BLUE else AppColors.PILL_DARK, heightDp = 38, textSizeSp = 15f) {
        MusicController.repeatOne = !MusicController.repeatOne
        rebuildCurrentTab()
    }
    Ui.addRowItem(ctrlRow, shufBtn, 0.7f)
    Ui.addRowItem(ctrlRow, prevBtn, 0.7f, 5)
    Ui.addRowItem(ctrlRow, playBtn, 1.7f, 5)
    Ui.addRowItem(ctrlRow, nextBtn, 0.7f, 5)
    Ui.addRowItem(ctrlRow, repBtn, 0.7f, 5)
    playerCard.addView(ctrlRow)

    // v7.0 Synced Lyrics, Playback Speed & Autoplay Row
    val extraCtrlRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 8), 0, 0) }
    val lyrBtn = Ui.smallButton(ctx, if (MusicController.showLyricsPanel) "🎤 Ẩn lời" else "🎤 Lời bài hát", if (MusicController.showLyricsPanel) AppColors.EMERALD else AppColors.PILL_DARK, AppColors.TEXT_MAIN, 30) {
        MusicController.showLyricsPanel = !MusicController.showLyricsPanel
        if (MusicController.showLyricsPanel && MusicController.lyricsResult == null) MusicController.loadLyricsForCurrent()
        rebuildCurrentTab()
    }
    extraCtrlRow.addView(lyrBtn)
    val speedBtn = Ui.smallButton(ctx, String.format(java.util.Locale.US, "⏩ %.2gx", MusicController.playbackSpeed), AppColors.PILL_DARK, AppColors.CYAN, 30) {
        val speeds = listOf(0.75, 1.0, 1.25, 1.5, 2.0)
        val idx = speeds.indexOfFirst { kotlin.math.abs(it - MusicController.playbackSpeed) < 0.05 }
        val next = speeds[(idx + 1) % speeds.size]
        MusicController.applyPlaybackSpeed(next)
        rebuildCurrentTab()
    }.apply { Ui.setMargins(this, 6, 0, 0, 0) }
    extraCtrlRow.addView(speedBtn)
    val autoBtn = Ui.smallButton(ctx, if (MusicController.autoplayRelated) "∞ Autoplay ON" else "∞ Autoplay OFF", AppColors.PILL_DARK, if (MusicController.autoplayRelated) AppColors.EMERALD else AppColors.TEXT_SUB, 30) {
        MusicController.autoplayRelated = !MusicController.autoplayRelated
        rebuildCurrentTab()
    }.apply { Ui.setMargins(this, 6, 0, 0, 0) }
    extraCtrlRow.addView(autoBtn)
    playerCard.addView(extraCtrlRow)

    val lyrBox = LinearLayout(ctx).apply {
        orientation = LinearLayout.VERTICAL
        background = Ui.roundedBg(ctx, AppColors.BG_DARK, 9)
        setPadding(Ui.dp(ctx, 10), Ui.dp(ctx, 8), Ui.dp(ctx, 10), Ui.dp(ctx, 8))
        visibility = if (MusicController.showLyricsPanel) View.VISIBLE else View.GONE
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = Ui.dp(ctx, 8)
        }
    }
    playerCard.addView(lyrBox)
    fun renderLyricsBox() {
        lyrBox.visibility = if (MusicController.showLyricsPanel) View.VISIBLE else View.GONE
        if (!MusicController.showLyricsPanel) return
        lyrBox.removeAllViews()
        when {
            MusicController.isLoadingLyrics -> lyrBox.addView(Ui.text(ctx, "⏳ Đang tìm lời bài hát trên LRCLIB...", 11.5f, AppColors.CYAN))
            MusicController.lyricsResult != null -> {
                val lyr = MusicController.lyricsResult!!
                lyrBox.addView(Ui.text(ctx, if (lyr.isSynced) "🎤 LỜI ĐỒNG BỘ (SYNCED LYRICS)" else "🎤 LỜI BÀI HÁT", 10f, AppColors.EMERALD, bold = true))
                if (lyr.isSynced) {
                    val activeIdx = lyr.lines.indexOfLast { it.timeSec <= MusicController.currentTimeSec + 0.4 }
                    val start = maxOf(0, activeIdx - 2)
                    val end = minOf(lyr.lines.size, start + 8)
                    for (i in start until end) {
                        val ln = lyr.lines[i]
                        lyrBox.addView(Ui.text(ctx, ln.text, if (i == activeIdx) 13.5f else 11.5f, if (i == activeIdx) AppColors.EMERALD else AppColors.TEXT_SUB, bold = i == activeIdx).apply {
                            setPadding(0, Ui.dp(ctx, 3), 0, 0)
                        })
                    }
                } else {
                    lyrBox.addView(Ui.text(ctx, lyr.plainText.take(1500), 11.5f, AppColors.TEXT_MAIN).apply { setPadding(0, Ui.dp(ctx, 4), 0, 0) })
                }
            }
            MusicController.lyricsError.isNotEmpty() -> lyrBox.addView(Ui.text(ctx, MusicController.lyricsError, 11.5f, AppColors.AMBER))
        }
    }
    renderLyricsBox()
    liveUpdaters.add { renderLyricsBox() }

    // Custom Sleep Timer (Minutes or Hours)
    playerCard.addView(Ui.divider(ctx))
    val sleepHead = Ui.hRow(ctx)
    Ui.addRowItem(sleepHead, Ui.sectionTitle(ctx, "🌙 HẸN GIỜ NGỦ (TỰ TẮT NHẠC)", AppColors.EMERALD), 1f)
    val cancelSleepBtn = Ui.smallButton(ctx, "Hủy hẹn giờ", AppColors.PILL_DARK, AppColors.RED, 26) {
        MusicController.cancelSleepTimer()
        rebuildCurrentTab()
    }
    sleepHead.addView(cancelSleepBtn)
    playerCard.addView(sleepHead)

    val presetRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 8), 0, 0) }
    val presets = listOf("15 phút" to 15, "30 phút" to 30, "1 giờ" to 60)
    presets.forEachIndexed { idx, (lbl, mins) ->
        val b = Ui.actionButton(ctx, lbl, AppColors.PILL_DARK, heightDp = 30, textSizeSp = 11f, radiusDp = 7) {
            MusicController.startSleepTimer(ctx, mins)
            toast("🌙 Hẹn tắt nhạc sau $lbl")
        }
        Ui.addRowItem(presetRow, b, 1f, if (idx == 0) 0 else 6)
    }
    val endSongBtn = Ui.actionButton(ctx, if (MusicController.stopAfterCurrentTrack) "⏹ Hết bài ✓" else "⏹ Hết bài", if (MusicController.stopAfterCurrentTrack) AppColors.AMBER else AppColors.PILL_DARK, heightDp = 30, textSizeSp = 10.5f, radiusDp = 7) {
        MusicController.stopAfterCurrentTrack = !MusicController.stopAfterCurrentTrack
        rebuildCurrentTab()
    }
    Ui.addRowItem(presetRow, endSongBtn, 1.1f, 6)
    playerCard.addView(presetRow)

    val customSleepRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 8), 0, 0) }
    val amountEt = Ui.editText(
        ctx,
        MusicController.customSleepAmount,
        "Số",
        InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_FLAG_DECIMAL
    ) { v ->
        MusicController.customSleepAmount = v
    }
    Ui.addRowItem(customSleepRow, amountEt, 0.9f)
    val minUnitBtn = Ui.actionButton(ctx, "Phút", if (!MusicController.customSleepUnitHours) AppColors.BLUE else AppColors.PILL_DARK, heightDp = 36, textSizeSp = 11f, radiusDp = 7) {
        MusicController.customSleepUnitHours = false
        rebuildCurrentTab()
    }
    val hrUnitBtn = Ui.actionButton(ctx, "Giờ", if (MusicController.customSleepUnitHours) AppColors.BLUE else AppColors.PILL_DARK, heightDp = 36, textSizeSp = 11f, radiusDp = 7) {
        MusicController.customSleepUnitHours = true
        rebuildCurrentTab()
    }
    val setCustomBtn = Ui.actionButton(ctx, "Đặt giờ", AppColors.EMERALD, heightDp = 36, textSizeSp = 11f, radiusDp = 7) {
        MusicController.startCustomSleepTimer(ctx)
        rebuildCurrentTab()
    }
    Ui.addRowItem(customSleepRow, minUnitBtn, 0.8f, 6)
    Ui.addRowItem(customSleepRow, hrUnitBtn, 0.7f, 6)
    Ui.addRowItem(customSleepRow, setCustomBtn, 1.0f, 6)
    playerCard.addView(customSleepRow)

    fun updateMusicHeaderUi() {
        val cur = MusicController.currentTrack
        playerBadgeTv.text = if (cur?.isLiveRadio == true) "📻 RADIO KHÔNG QUẢNG CÁO (CHẠY NỀN)" else "▶ TRÌNH PHÁT NHẠC NỀN (TẮT MÀN HÌNH VẪN NGHE)"
        if (cur != null) {
            nowTitleTv.text = cur.title
            nowSubTv.text = cur.channel
        } else {
            nowTitleTv.text = "Chưa chọn bài hát"
            nowSubTv.text = "Chọn 1 đài Radio Không QC 24/7 bên dưới hoặc tìm bài hát YouTube để phát."
        }
        playBtn.text = if (MusicController.isPlaying) "⏸ Tạm dừng" else "▶ Tiếp tục"
        playBtn.background = Ui.roundedBg(ctx, if (MusicController.isPlaying) AppColors.AMBER else AppColors.EMERALD, 9)
        if (cur != null && !cur.isLiveRadio && MusicController.durationSec > 0.0) {
            seekBox.visibility = View.VISIBLE
            seekBar.progress = ((MusicController.currentTimeSec / MusicController.durationSec).coerceIn(0.0, 1.0) * 1000).toInt()
            curTimeTv.text = MusicController.formatCountdown(MusicController.currentTimeSec.toInt())
            durTimeTv.text = MusicController.formatCountdown(MusicController.durationSec.toInt())
        } else {
            seekBox.visibility = View.GONE
        }
        if (MusicController.sleepRemainingSeconds > 0) {
            countdownTv.text = "🌙 ${MusicController.formatCountdown(MusicController.sleepRemainingSeconds)}"
            countdownTv.visibility = View.VISIBLE
            cancelSleepBtn.visibility = View.VISIBLE
        } else {
            countdownTv.visibility = View.GONE
            cancelSleepBtn.visibility = View.GONE
        }
    }
    updateMusicHeaderUi()
    liveUpdaters.add { updateMusicHeaderUi() }
    root.addView(playerCard)

    if (MusicController.errorMessage.isNotEmpty()) {
        val errCard = Ui.card(ctx, 10)
        errCard.addView(Ui.text(ctx, MusicController.errorMessage, 11.5f, AppColors.AMBER, bold = true))
        root.addView(errCard)
    }

    // v6.1 Custom Playlists Card
    if (MusicController.selectedCategory == "playlists") {
        val plCard = Ui.card(ctx, 12)
        plCard.addView(Ui.sectionTitle(ctx, "📂 PLAYLIST CỦA BẠN", AppColors.CYAN))
        var draftPl = ""
        val addRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 6), 0, Ui.dp(ctx, 6)) }
        Ui.addRowItem(addRow, Ui.editText(ctx, "", "Tên playlist mới (vd: Nhạc ngủ, Gym)", InputType.TYPE_CLASS_TEXT) { draftPl = it }, 1f)
        addRow.addView(Ui.smallButton(ctx, "+ Tạo", AppColors.EMERALD, AppColors.TEXT_MAIN, 38) {
            val clean = draftPl.trim()
            if (clean.isNotEmpty()) {
                val pls = SharedStore.loadMusicPlaylists()
                pls.add(0, MusicPlaylist(name = clean))
                SharedStore.saveMusicPlaylists(pls)
                rebuildCurrentTab()
            }
        }.apply { Ui.setMargins(this, 8, 0, 0, 0) })
        plCard.addView(addRow)
        var ytPlUrl = ""
        val ytRow = Ui.hRow(ctx).apply { setPadding(0, 0, 0, Ui.dp(ctx, 6)) }
        Ui.addRowItem(ytRow, Ui.editText(ctx, "", "Dán link Playlist YouTube (?list=...)", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI) { ytPlUrl = it }, 1f)
        ytRow.addView(Ui.smallButton(ctx, if (MusicController.isImportingPlaylist) "⏳" else "📥 Nhập YT", AppColors.BLUE, AppColors.TEXT_MAIN, 38) {
            val u = ytPlUrl.trim()
            if (u.isNotEmpty() && !MusicController.isImportingPlaylist) {
                MusicController.isImportingPlaylist = true
                rebuildCurrentTab()
                NetworkChecker.fetchYoutubePlaylist(SharedStore.youtubeApiKey, u) { res ->
                    MusicController.isImportingPlaylist = false
                    res.onSuccess { list ->
                        if (list.isNotEmpty()) {
                            val pls = SharedStore.loadMusicPlaylists()
                            val n = draftPl.trim().ifEmpty { "YouTube Playlist (${list.size})" }
                            pls.add(0, MusicPlaylist(name = n, tracks = list.toMutableList()))
                            SharedStore.saveMusicPlaylists(pls)
                            MusicController.tracks = list
                            MusicController.queue = list
                            toast("✓ Đã nhập ${list.size} bài từ YouTube Playlist")
                        } else {
                            MusicController.errorMessage = "Playlist trống hoặc không công khai."
                        }
                    }.onFailure { err ->
                        MusicController.errorMessage = err.localizedMessage ?: "Lỗi nhập Playlist"
                    }
                    rebuildCurrentTab()
                }
            }
        }.apply { Ui.setMargins(this, 8, 0, 0, 0) })
        plCard.addView(ytRow)
        for (pl in SharedStore.loadMusicPlaylists()) {
            val row = Ui.hRow(ctx).apply {
                background = Ui.roundedBg(ctx, AppColors.PILL_DARK, 9)
                setPadding(Ui.dp(ctx, 10), Ui.dp(ctx, 8), Ui.dp(ctx, 8), Ui.dp(ctx, 8))
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    topMargin = Ui.dp(ctx, 6)
                }
                isClickable = true
                setOnClickListener {
                    MusicController.tracks = pl.tracks
                    MusicController.queue = pl.tracks
                    pl.tracks.firstOrNull()?.let { MusicController.playTrack(ctx, it, pl.tracks) }
                    rebuildCurrentTab()
                }
            }
            Ui.addRowItem(row, Ui.text(ctx, "📂 ${pl.name} (${pl.tracks.size} bài)", 12.5f, AppColors.TEXT_MAIN, bold = true), 1f)
            val cur = MusicController.currentTrack
            if (cur != null) {
                row.addView(Ui.smallButton(ctx, "+ Bài đang phát", AppColors.BG_DARK, AppColors.EMERALD, 28) {
                    val pls = SharedStore.loadMusicPlaylists()
                    val hit = pls.firstOrNull { it.id == pl.id }
                    if (hit != null && hit.tracks.none { it.id == cur.id }) {
                        hit.tracks.add(0, cur)
                        SharedStore.saveMusicPlaylists(pls)
                        toast("✓ Đã thêm vào ${pl.name}")
                        rebuildCurrentTab()
                    }
                })
            }
            plCard.addView(row)
        }
        root.addView(plCard)
    }

    // Track List
    val favIds = SharedStore.loadMusicFavorites().map { it.id }.toSet()
    root.addView(Ui.sectionTitle(
        ctx,
        if (MusicController.selectedCategory == "radio") "ĐÀI RADIO / LOFI KHÔNG QUẢNG CÁO 24/7" else "DANH SÁCH BÀI HÁT (${MusicController.tracks.size})",
        AppColors.TEXT_SUB
    ).apply { setPadding(0, Ui.dp(ctx, 12), 0, Ui.dp(ctx, 6)) })

    for (track in MusicController.tracks) {
        val isCur = MusicController.currentTrack?.id == track.id
        val isFav = favIds.contains(track.id)
        val rowCard = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = Ui.roundedBg(ctx, AppColors.CARD_DARK, 11, if (isCur) AppColors.EMERALD else AppColors.BORDER_DARK, if (isCur) 2 else 1)
            setPadding(Ui.dp(ctx, 10), Ui.dp(ctx, 9), Ui.dp(ctx, 8), Ui.dp(ctx, 9))
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                bottomMargin = Ui.dp(ctx, 7)
            }
            isClickable = true
            setOnClickListener {
                MusicController.playTrack(ctx, track, MusicController.tracks)
                rebuildCurrentTab()
            }
        }
        val thumbUrl = MusicThumbCache.urlFor(track)
        if (thumbUrl.isNotEmpty()) {
            val thumbIv = ImageView(ctx).apply {
                scaleType = ImageView.ScaleType.CENTER_CROP
                background = Ui.roundedBg(ctx, AppColors.PILL_DARK, 8)
                clipToOutline = true
                layoutParams = LinearLayout.LayoutParams(Ui.dp(ctx, 56), Ui.dp(ctx, 42)).apply { rightMargin = Ui.dp(ctx, 10) }
            }
            MusicThumbCache.load(thumbUrl, thumbIv)
            rowCard.addView(thumbIv)
        } else {
            val iconBadge = TextView(ctx).apply {
                text = if (track.isLiveRadio) "📻" else if (isCur) "🔊" else "🎵"
                gravity = Gravity.CENTER
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f)
                background = Ui.roundedBg(ctx, if (isCur) AppColors.EMERALD else AppColors.PILL_DARK, 8)
                layoutParams = LinearLayout.LayoutParams(Ui.dp(ctx, 44), Ui.dp(ctx, 42)).apply { rightMargin = Ui.dp(ctx, 10) }
            }
            rowCard.addView(iconBadge)
        }
        val col = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
        col.addView(Ui.text(ctx, track.title, 13f, if (isCur) AppColors.EMERALD else AppColors.TEXT_MAIN, bold = true))
        col.addView(Ui.text(ctx, track.channel, 11f, AppColors.TEXT_SUB))
        Ui.addRowItem(rowCard, col, 1f)
        rowCard.addView(TextView(ctx).apply {
            text = "⏭+"
            gravity = Gravity.CENTER
            setTextColor(AppColors.CYAN)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            setTypeface(Typeface.DEFAULT, Typeface.BOLD)
            setPadding(Ui.dp(ctx, 6), Ui.dp(ctx, 4), Ui.dp(ctx, 4), Ui.dp(ctx, 4))
            isClickable = true
            setOnClickListener {
                MusicController.addToPlayNext(track)
                toast("⏭ Đã xếp \"${track.title}\" phát tiếp theo")
            }
        })
        val favBtn = TextView(ctx).apply {
            text = if (isFav) "❤️" else "🤍"
            gravity = Gravity.CENTER
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f)
            setPadding(Ui.dp(ctx, 8), Ui.dp(ctx, 4), Ui.dp(ctx, 4), Ui.dp(ctx, 4))
            isClickable = true
            setOnClickListener {
                val curFavs = SharedStore.loadMusicFavorites()
                val idx = curFavs.indexOfFirst { it.id == track.id }
                if (idx >= 0) curFavs.removeAt(idx) else curFavs.add(0, track)
                SharedStore.saveMusicFavorites(curFavs)
                if (MusicController.selectedCategory == "favorites") {
                    MusicController.tracks = curFavs
                    MusicController.queue = curFavs
                }
                rebuildCurrentTab()
            }
        }
        rowCard.addView(favBtn)
        root.addView(rowCard)
    }

    return scroll
}
