import AVFoundation
import Foundation
import MediaPlayer
import SwiftUI
import UIKit
import WebKit

final class ProxyanMusicController: NSObject, ObservableObject, WKScriptMessageHandler {
    @Published var apiKey: String = SharedStore.youtubeApiKey
    @Published var searchQuery: String = ""
    @Published var selectedCategory: String = "radio"
    @Published var tracks: [MusicTrack] = SharedStore.defaultAdFreeRadioStations
    @Published var favorites: [MusicTrack] = SharedStore.loadMusicFavorites()
    @Published var recentTracks: [MusicTrack] = SharedStore.loadMusicRecent()
    @Published var playlists: [MusicPlaylist] = SharedStore.loadMusicPlaylists()
    @Published var queue: [MusicTrack] = SharedStore.defaultAdFreeRadioStations
    @Published var currentTrack: MusicTrack? = nil
    @Published var isPlaying: Bool = false
    @Published var isLoading: Bool = false
    @Published var errorMessage: String = ""
    @Published var repeatOne: Bool = false
    @Published var shuffleEnabled: Bool = false
    @Published var autoplayRelated: Bool = true
    @Published var stopAfterCurrentTrack: Bool = false
    @Published var playbackSpeed: Double = 1.0
    @Published var currentTimeSec: Double = 0
    @Published var durationSec: Double = 0

    // v7.0 Synced Lyrics & Playlist import
    @Published var lyricsResult: LyricsResult? = nil
    @Published var isLoadingLyrics: Bool = false
    @Published var lyricsError: String = ""
    @Published var showLyricsPanel: Bool = false
    @Published var isImportingPlaylist: Bool = false

    // Custom sleep timer (supports both minutes and hours)
    @Published var sleepRemainingSeconds: Int = 0
    @Published var customSleepAmount: String = "30"
    @Published var customSleepUnitHours: Bool = false
    private var sleepTimer: Timer?

    private var avPlayer: AVPlayer?
    private var audioSessionConfigured: Bool = false
    private var userRequestedPlay: Bool = false
    private var lastPlayRequestTime: TimeInterval = 0
    private var loadedVideoId: String = ""
    private var cachedArtworkUrl: String = ""
    private var cachedArtworkImage: UIImage? = nil
    private var remoteSetupDone = false
    private var lastNowPlayingTimeUpdate: TimeInterval = 0
    private var pausedByInterruption: Bool = false

    fileprivate lazy var persistentWebView: WKWebView = {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.allowsPictureInPictureMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        let ucc = WKUserContentController()
        ucc.add(self, name: "musicBridge")
        // Keep YouTube IFrame from pausing when screen locks / app backgrounds
        let bgScript = WKUserScript(
            source: """
            (function(){
              try {
                Object.defineProperty(document, 'hidden', { get: function(){ return false; }, configurable: true });
                Object.defineProperty(document, 'webkitHidden', { get: function(){ return false; }, configurable: true });
                Object.defineProperty(document, 'visibilityState', { get: function(){ return 'visible'; }, configurable: true });
                Object.defineProperty(document, 'webkitVisibilityState', { get: function(){ return 'visible'; }, configurable: true });
                var blockEvt = function(e){ e.stopImmediatePropagation(); };
                document.addEventListener('visibilitychange', blockEvt, true);
                document.addEventListener('webkitvisibilitychange', blockEvt, true);
                window.addEventListener('pagehide', blockEvt, true);
              } catch(err) {}
            })();
            """,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        ucc.addUserScript(bgScript)
        cfg.userContentController = ucc
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.isOpaque = false
        wv.backgroundColor = UIColor(red: 0.04, green: 0.05, blue: 0.08, alpha: 1)
        wv.scrollView.isScrollEnabled = false
        return wv
    }()

    override init() {
        super.init()
        configureAudioSessionIfNeeded()
        setupRemoteCommands()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAppDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioInterruption(_:)),
            name: AVAudioSession.interruptionNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioRouteChange(_:)),
            name: AVAudioSession.routeChangeNotification,
            object: nil
        )
        DispatchQueue.main.async {
            UIApplication.shared.beginReceivingRemoteControlEvents()
        }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        sleepTimer?.invalidate()
        avPlayer?.pause()
    }

    @objc private func handleAudioInterruption(_ note: Notification) {
        // Only apply AVAudioSession interruption handling to native AVPlayer radio streams.
        // WKWebView runs in its own WebKit media process and handles call interruptions natively;
        // pausing WebView here causes a self-interruption loop the moment YouTube starts playing.
        guard currentTrack?.isLiveRadio == true else { return }
        guard let info = note.userInfo,
              let typeRaw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
        DispatchQueue.main.async {
            if type == .began {
                if self.isPlaying {
                    self.pausedByInterruption = true
                    self.pausePlayback()
                }
            } else if type == .ended {
                let optRaw = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                let opts = AVAudioSession.InterruptionOptions(rawValue: optRaw)
                if self.pausedByInterruption && opts.contains(.shouldResume) {
                    self.pausedByInterruption = false
                    self.resumePlayback()
                }
            }
        }
    }

    @objc private func handleAudioRouteChange(_ note: Notification) {
        guard let info = note.userInfo,
              let reasonRaw = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw) else { return }
        if reason == .oldDeviceUnavailable {
            DispatchQueue.main.async {
                if self.isPlaying { self.pausePlayback() }
            }
        }
    }

    @objc private func handleAppDidEnterBackground() {
        guard userRequestedPlay, let cur = currentTrack, !cur.isLiveRadio else { return }
        updateNowPlayingInfo()
        let resumeJs = "if(window.ytPlayer && window.ytPlayer.playVideo){window.ytPlayer.playVideo();}"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self = self, self.userRequestedPlay else { return }
            self.persistentWebView.evaluateJavaScript(resumeJs, completionHandler: nil)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
            guard let self = self, self.userRequestedPlay else { return }
            self.persistentWebView.evaluateJavaScript(resumeJs, completionHandler: nil)
        }
    }

    func configureAudioSessionIfNeeded(force: Bool = false) {
        guard force || !audioSessionConfigured else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
            audioSessionConfigured = true
        } catch {
            // Non-fatal in simulator
        }
    }

    private func setupRemoteCommands() {
        guard !remoteSetupDone else { return }
        remoteSetupDone = true
        let cc = MPRemoteCommandCenter.shared()
        cc.playCommand.isEnabled = true
        cc.playCommand.addTarget { [weak self] _ in
            self?.resumePlayback()
            return .success
        }
        cc.pauseCommand.isEnabled = true
        cc.pauseCommand.addTarget { [weak self] _ in
            self?.pausePlayback()
            return .success
        }
        cc.togglePlayPauseCommand.isEnabled = true
        cc.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.togglePlayPause()
            return .success
        }
        cc.nextTrackCommand.isEnabled = true
        cc.nextTrackCommand.addTarget { [weak self] _ in
            self?.playNext()
            return .success
        }
        cc.previousTrackCommand.isEnabled = true
        cc.previousTrackCommand.addTarget { [weak self] _ in
            self?.playPrevious()
            return .success
        }
        cc.changePlaybackPositionCommand.isEnabled = true
        cc.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self?.seekTo(posEvent.positionTime)
            return .success
        }
    }

    func resolvedThumbnailURL(for track: MusicTrack) -> URL? {
        if !track.videoId.isEmpty {
            return URL(string: "https://i.ytimg.com/vi/\(track.videoId)/hqdefault.jpg")
        }
        let raw = track.thumbnailUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? nil : URL(string: raw)
    }

    private func updateNowPlayingInfo() {
        guard let track = currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.channel,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Float(playbackSpeed) : 0.0,
            MPNowPlayingInfoPropertyIsLiveStream: track.isLiveRadio
        ]
        if !track.isLiveRadio && durationSec > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = durationSec
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTimeSec
        }
        if sleepRemainingSeconds > 0 {
            info[MPMediaItemPropertyAlbumTitle] = "Hẹn giờ ngủ: \(formatCountdown(sleepRemainingSeconds))"
        } else if stopAfterCurrentTrack {
            info[MPMediaItemPropertyAlbumTitle] = "Sẽ tắt sau bài này"
        }
        if let thumbUrl = resolvedThumbnailURL(for: track) {
            let urlStr = thumbUrl.absoluteString
            if cachedArtworkUrl == urlStr, let img = cachedArtworkImage {
                info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
            } else {
                URLSession.shared.dataTask(with: thumbUrl) { [weak self] data, _, _ in
                    guard let self = self, let data = data, let img = UIImage(data: data) else { return }
                    DispatchQueue.main.async {
                        self.cachedArtworkUrl = urlStr
                        self.cachedArtworkImage = img
                        if self.currentTrack?.id == track.id {
                            self.updateNowPlayingInfo()
                        }
                    }
                }.resume()
            }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func saveApiKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        apiKey = trimmed
        SharedStore.youtubeApiKey = trimmed
        errorMessage = ""
    }

    func selectCategory(_ cat: String) {
        selectedCategory = cat
        errorMessage = ""
        switch cat {
        case "radio":
            tracks = SharedStore.defaultAdFreeRadioStations
            queue = tracks
        case "favorites":
            favorites = SharedStore.loadMusicFavorites()
            tracks = favorites
            queue = favorites
        case "recent":
            recentTracks = SharedStore.loadMusicRecent()
            tracks = recentTracks
            queue = recentTracks
        case "playlists":
            playlists = SharedStore.loadMusicPlaylists()
            tracks = playlists.first?.tracks ?? []
            queue = tracks
        case "trending":
            loadYoutube(query: nil)
        case "vpop":
            loadYoutube(query: "Nhạc trẻ V-Pop hot nhất audio")
        case "lofi":
            loadYoutube(query: "Lofi chill nhạc không lời thư giãn")
        case "usuk":
            loadYoutube(query: "US UK hits music audio")
        case "remix":
            loadYoutube(query: "Nhạc remix TikTok Việt Nam hay nhất")
        default:
            loadYoutube(query: searchQuery)
        }
    }

    func searchYoutube() {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        selectedCategory = q.isEmpty ? "trending" : "search"
        loadYoutube(query: q.isEmpty ? nil : q)
    }

    private func loadYoutube(query: String?) {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            errorMessage = "Hãy nhập YouTube Data API v3 Key ở ô phía trên để tìm nhạc YouTube (hoặc nghe mục Radio Không QC 24/7 miễn phí)."
            tracks = []
            return
        }
        isLoading = true
        errorMessage = ""
        NetworkChecker.fetchYoutubeMusic(apiKey: key, query: query) { [weak self] result in
            guard let self = self else { return }
            self.isLoading = false
            switch result {
            case .success(let list):
                self.tracks = list
                self.queue = list
                if list.isEmpty {
                    self.errorMessage = "Không tìm thấy bài hát phù hợp."
                }
            case .failure(let err):
                self.errorMessage = err.localizedDescription
            }
        }
    }

    func playTrack(_ track: MusicTrack, inList: [MusicTrack]? = nil) {
        configureAudioSessionIfNeeded()
        if let list = inList, !list.isEmpty {
            queue = list
        } else if !queue.contains(where: { $0.id == track.id }) {
            queue.append(track)
        }
        currentTrack = track
        userRequestedPlay = true
        lastPlayRequestTime = Date().timeIntervalSince1970
        isPlaying = true
        currentTimeSec = 0
        durationSec = 0
        errorMessage = ""
        SharedStore.recordMusicRecent(track)
        recentTracks = SharedStore.loadMusicRecent()

        if track.isLiveRadio {
            stopWebPlayer()
            avPlayer?.pause()
            if let url = URL(string: track.streamUrl) {
                let item = AVPlayerItem(url: url)
                avPlayer = AVPlayer(playerItem: item)
                avPlayer?.play()
            }
        } else {
            avPlayer?.pause()
            avPlayer = nil
            loadYoutubeInWebView(videoId: track.videoId, title: track.title, channel: track.channel)
        }
        if showLyricsPanel { loadLyricsForCurrent() } else { lyricsResult = nil; lyricsError = "" }
        updateNowPlayingInfo()
    }

    func togglePlayPause() {
        if isPlaying { pausePlayback() } else { resumePlayback() }
    }

    func pausePlayback() {
        userRequestedPlay = false
        isPlaying = false
        if currentTrack?.isLiveRadio == true {
            avPlayer?.pause()
        } else {
            persistentWebView.evaluateJavaScript("if(window.ytPlayer && window.ytPlayer.pauseVideo){window.ytPlayer.pauseVideo();}", completionHandler: nil)
        }
        updateNowPlayingInfo()
    }

    func resumePlayback() {
        guard let cur = currentTrack else {
            if let first = queue.first ?? tracks.first { playTrack(first) }
            return
        }
        configureAudioSessionIfNeeded()
        userRequestedPlay = true
        lastPlayRequestTime = Date().timeIntervalSince1970
        isPlaying = true
        if cur.isLiveRadio {
            avPlayer?.play()
        } else {
            persistentWebView.evaluateJavaScript("if(window.ytPlayer && window.ytPlayer.playVideo){window.ytPlayer.playVideo();}", completionHandler: nil)
        }
        updateNowPlayingInfo()
    }

    func stopAll() {
        userRequestedPlay = false
        isPlaying = false
        stopAfterCurrentTrack = false
        avPlayer?.pause()
        avPlayer = nil
        stopWebPlayer()
        cancelSleepTimer()
        updateNowPlayingInfo()
    }

    func seekTo(_ seconds: Double) {
        let clamped = max(0, seconds)
        currentTimeSec = clamped
        persistentWebView.evaluateJavaScript("if(window.ytPlayer && window.ytPlayer.seekTo){window.ytPlayer.seekTo(\(clamped), true);}", completionHandler: nil)
        updateNowPlayingInfo()
    }

    func setPlaybackSpeed(_ speed: Double) {
        playbackSpeed = speed
        persistentWebView.evaluateJavaScript("if(window.ytPlayer && window.ytPlayer.setPlaybackRate){window.ytPlayer.setPlaybackRate(\(speed));}", completionHandler: nil)
        updateNowPlayingInfo()
    }

    func addToPlayNext(_ track: MusicTrack) {
        queue.removeAll { $0.id == track.id }
        if let cur = currentTrack, let idx = queue.firstIndex(where: { $0.id == cur.id }) {
            queue.insert(track, at: min(idx + 1, queue.count))
        } else {
            queue.insert(track, at: 0)
        }
    }

    func loadLyricsForCurrent() {
        guard let cur = currentTrack else { return }
        isLoadingLyrics = true
        lyricsError = ""
        lyricsResult = nil
        NetworkChecker.fetchLyrics(title: cur.title, artist: cur.channel) { [weak self] res in
            guard let self = self else { return }
            self.isLoadingLyrics = false
            switch res {
            case .success(let lyr): self.lyricsResult = lyr
            case .failure(let err): self.lyricsError = err.localizedDescription
            }
        }
    }

    func importYoutubePlaylist(urlOrId: String, name: String) {
        guard !isImportingPlaylist else { return }
        isImportingPlaylist = true
        errorMessage = ""
        NetworkChecker.fetchYoutubePlaylist(apiKey: apiKey, playlistUrlOrId: urlOrId) { [weak self] res in
            guard let self = self else { return }
            self.isImportingPlaylist = false
            switch res {
            case .success(let list):
                guard !list.isEmpty else {
                    self.errorMessage = "Playlist trống hoặc không công khai."
                    return
                }
                let plName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "YouTube Playlist (\(list.count))" : name.trimmingCharacters(in: .whitespacesAndNewlines)
                let newPl = MusicPlaylist(name: plName, tracks: list)
                self.playlists.insert(newPl, at: 0)
                SharedStore.saveMusicPlaylists(self.playlists)
                self.tracks = list
                self.queue = list
            case .failure(let err):
                self.errorMessage = err.localizedDescription
            }
        }
    }

    func playNext(fromEnded: Bool = false) {
        if fromEnded && stopAfterCurrentTrack {
            stopAfterCurrentTrack = false
            stopAll()
            return
        }
        guard !queue.isEmpty else { return }
        if repeatOne, let cur = currentTrack {
            playTrack(cur)
            return
        }
        if shuffleEnabled && queue.count > 1 {
            let candidates = queue.filter { $0.id != currentTrack?.id }
            if let pick = candidates.randomElement() {
                playTrack(pick)
                return
            }
        }
        guard let cur = currentTrack, let idx = queue.firstIndex(where: { $0.id == cur.id }) else {
            playTrack(queue[0])
            return
        }
        let isLast = (idx == queue.count - 1)
        if fromEnded && isLast && autoplayRelated && !cur.isLiveRadio && !apiKey.isEmpty {
            let q = NetworkChecker.cleanSongQuery(title: cur.title, artist: cur.channel)
            NetworkChecker.fetchYoutubeMusic(apiKey: apiKey, query: q) { [weak self] res in
                guard let self = self else { return }
                if case .success(let related) = res {
                    let existingIds = Set(self.queue.map { $0.id })
                    let fresh = related.filter { !existingIds.contains($0.id) }
                    if let firstFresh = fresh.first {
                        self.queue.append(contentsOf: fresh.prefix(8))
                        self.playTrack(firstFresh)
                        return
                    }
                }
                self.playTrack(self.queue[0])
            }
            return
        }
        let nextIdx = (idx + 1) % queue.count
        playTrack(queue[nextIdx])
    }

    func createPlaylist(name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        playlists.insert(MusicPlaylist(name: clean), at: 0)
        SharedStore.saveMusicPlaylists(playlists)
    }

    func addTrack(_ track: MusicTrack, toPlaylistId pid: String) {
        guard let idx = playlists.firstIndex(where: { $0.id == pid }) else { return }
        if !playlists[idx].tracks.contains(where: { $0.id == track.id }) {
            playlists[idx].tracks.insert(track, at: 0)
            SharedStore.saveMusicPlaylists(playlists)
        }
    }

    func playPrevious() {
        guard !queue.isEmpty else { return }
        guard let cur = currentTrack, let idx = queue.firstIndex(where: { $0.id == cur.id }) else {
            playTrack(queue[0])
            return
        }
        let prevIdx = (idx - 1 + queue.count) % queue.count
        playTrack(queue[prevIdx])
    }

    func isFavorite(_ track: MusicTrack) -> Bool {
        favorites.contains(where: { $0.id == track.id })
    }

    func toggleFavorite(_ track: MusicTrack) {
        if let idx = favorites.firstIndex(where: { $0.id == track.id }) {
            favorites.remove(at: idx)
        } else {
            favorites.insert(track, at: 0)
        }
        SharedStore.saveMusicFavorites(favorites)
        if selectedCategory == "favorites" {
            tracks = favorites
            queue = favorites
        }
    }

    // MARK: - Custom Sleep Timer (Minutes or Hours)

    func startSleepTimer(minutes: Int) {
        let secs = max(60, min(minutes * 60, 24 * 3600))
        sleepTimer?.invalidate()
        sleepRemainingSeconds = secs
        sleepTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if self.sleepRemainingSeconds <= 1 {
                self.sleepRemainingSeconds = 0
                self.sleepTimer?.invalidate()
                self.sleepTimer = nil
                self.stopAll()
            } else {
                self.sleepRemainingSeconds -= 1
            }
        }
        updateNowPlayingInfo()
    }

    func startCustomSleepTimer() {
        let raw = customSleepAmount.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(raw), value > 0 else {
            errorMessage = "Nhập số phút hoặc giờ hợp lệ (> 0)."
            return
        }
        let mins = customSleepUnitHours ? Int((value * 60.0).rounded()) : Int(value.rounded())
        startSleepTimer(minutes: max(1, mins))
        errorMessage = ""
    }

    func cancelSleepTimer() {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepRemainingSeconds = 0
        updateNowPlayingInfo()
    }

    func formatCountdown(_ seconds: Int) -> String {
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        if h > 0 { return String(format: "%02d:%02d:%02d", h, m, s) }
        return String(format: "%02d:%02d", m, s)
    }

    // MARK: - Official YouTube IFrame Embed WebView Bridge

    private func stopWebPlayer() {
        loadedVideoId = ""
        persistentWebView.evaluateJavaScript("if(window.ytPlayer && window.ytPlayer.stopVideo){window.ytPlayer.stopVideo();}", completionHandler: nil)
        persistentWebView.loadHTMLString("<html><body style='background:#0B1324'></body></html>", baseURL: nil)
    }

    private func loadYoutubeInWebView(videoId: String, title: String = "", channel: String = "") {
        let safeId = videoId.filter { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
        guard !safeId.isEmpty else { return }
        if loadedVideoId == safeId {
            persistentWebView.evaluateJavaScript("if(window.ytPlayer && window.ytPlayer.playVideo){window.ytPlayer.playVideo();}", completionHandler: nil)
            return
        }
        loadedVideoId = safeId
        let safeTitle = title.replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "'", with: "")
        let safeChannel = channel.replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "'", with: "")
        let speedVal = playbackSpeed
        let html = """
        <!DOCTYPE html>
        <html>
        <head>
        <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
        <style>
        html,body,#player{margin:0;padding:0;width:100%;height:100%;background:#0B1324;overflow:hidden;}
        </style>
        </head>
        <body>
        <div id="player"></div>
        <script src="https://www.youtube.com/iframe_api"></script>
        <script>
        if ('mediaSession' in navigator) {
          try {
            navigator.mediaSession.metadata = new MediaMetadata({
              title: '\(safeTitle)',
              artist: '\(safeChannel)',
              artwork: [{ src: 'https://i.ytimg.com/vi/\(safeId)/hqdefault.jpg', sizes: '480x360', type: 'image/jpeg' }]
            });
            navigator.mediaSession.setActionHandler('play', function(){ if(window.ytPlayer && window.ytPlayer.playVideo) window.ytPlayer.playVideo(); });
            navigator.mediaSession.setActionHandler('pause', function(){ if(window.ytPlayer && window.ytPlayer.pauseVideo) window.ytPlayer.pauseVideo(); });
            navigator.mediaSession.setActionHandler('nexttrack', function(){ window.webkit.messageHandlers.musicBridge.postMessage('next'); });
            navigator.mediaSession.setActionHandler('previoustrack', function(){ window.webkit.messageHandlers.musicBridge.postMessage('prev'); });
            navigator.mediaSession.setActionHandler('seekto', function(d){ if(window.ytPlayer && window.ytPlayer.seekTo && d && d.seekTime != null) window.ytPlayer.seekTo(d.seekTime, true); });
          } catch(e){}
        }
        var ytPlayer;
        function onYouTubeIframeAPIReady() {
          ytPlayer = new YT.Player('player', {
            host: 'https://www.youtube-nocookie.com',
            videoId: '\(safeId)',
            playerVars: { autoplay: 1, playsinline: 1, rel: 0, modestbranding: 1, enablejsapi: 1 },
            events: {
              onReady: function(e) {
                try {
                  if (\(speedVal) !== 1) e.target.setPlaybackRate(\(speedVal));
                  e.target.playVideo();
                } catch(err){}
              },
              onStateChange: function(e) {
                try {
                  if (e.data === 0) {
                    if ('mediaSession' in navigator) navigator.mediaSession.playbackState = 'none';
                    window.webkit.messageHandlers.musicBridge.postMessage('ended');
                  } else if (e.data === 1) {
                    if ('mediaSession' in navigator) navigator.mediaSession.playbackState = 'playing';
                    window.webkit.messageHandlers.musicBridge.postMessage('playing');
                  } else if (e.data === 2) {
                    if ('mediaSession' in navigator) navigator.mediaSession.playbackState = 'paused';
                    window.webkit.messageHandlers.musicBridge.postMessage('paused');
                  }
                } catch(err){}
              }
            }
          });
          setInterval(function(){
            try {
              if (ytPlayer && ytPlayer.getCurrentTime && ytPlayer.getDuration) {
                var ct = ytPlayer.getCurrentTime() || 0;
                var dur = ytPlayer.getDuration() || 0;
                if (dur > 0) {
                  if ('mediaSession' in navigator && navigator.mediaSession.setPositionState) {
                    try { navigator.mediaSession.setPositionState({ duration: dur, playbackRate: \(speedVal), position: Math.min(ct, dur) }); } catch(pe){}
                  }
                  window.webkit.messageHandlers.musicBridge.postMessage('time|' + ct.toFixed(1) + '|' + dur.toFixed(1));
                }
              }
            } catch(err){}
          }, 1000);
        }
        </script>
        </body>
        </html>
        """
        persistentWebView.loadHTMLString(html, baseURL: URL(string: "https://www.youtube-nocookie.com"))
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let str = message.body as? String else { return }
        DispatchQueue.main.async {
            if str == "ended" {
                self.playNext(fromEnded: true)
            } else if str == "next" {
                self.playNext()
            } else if str == "prev" {
                self.playPrevious()
            } else if str == "playing" {
                self.isPlaying = true
                self.updateNowPlayingInfo()
            } else if str == "paused" {
                // When locking screen or during initial YouTube buffering, do NOT auto-cancel playback
                let appInBg = UIApplication.shared.applicationState != .active
                let justStarted = (Date().timeIntervalSince1970 - self.lastPlayRequestTime) < 2.5
                if self.userRequestedPlay && (appInBg || justStarted) {
                    self.persistentWebView.evaluateJavaScript("if(window.ytPlayer && window.ytPlayer.playVideo){window.ytPlayer.playVideo();}", completionHandler: nil)
                    return
                }
                self.isPlaying = false
                self.updateNowPlayingInfo()
            } else if str.hasPrefix("time|") {
                let parts = str.split(separator: "|")
                if parts.count == 3, let ct = Double(parts[1]), let dur = Double(parts[2]), dur > 0 {
                    let durChanged = abs(self.durationSec - dur) > 1.0
                    self.currentTimeSec = ct
                    self.durationSec = dur
                    let now = Date().timeIntervalSince1970
                    if durChanged || (now - self.lastNowPlayingTimeUpdate) >= 5.0 {
                        self.lastNowPlayingTimeUpdate = now
                        self.updateNowPlayingInfo()
                    }
                }
            }
        }
    }
}

struct FloatingMiniPlayerBar: View {
    @ObservedObject var music: ProxyanMusicController
    let onTapOpenMusic: () -> Void

    var body: some View {
        if let cur = music.currentTrack {
            HStack(spacing: 10) {
                Button(action: onTapOpenMusic) {
                    HStack(spacing: 10) {
                        ZStack {
                            if let url = music.resolvedThumbnailURL(for: cur) {
                                AsyncImage(url: url) { phase in
                                    if case .success(let img) = phase {
                                        img.resizable().aspectRatio(contentMode: .fill)
                                    } else {
                                        AppTheme.pillDark
                                    }
                                }
                            } else {
                                AppTheme.pillDark
                                Image(systemName: cur.isLiveRadio ? "radio.fill" : "music.note")
                                    .foregroundColor(.white)
                            }
                        }
                        .frame(width: 42, height: 36)
                        .clipShape(RoundedRectangle(cornerRadius: 7))

                        VStack(alignment: .leading, spacing: 1) {
                            Text(cur.title)
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Text(cur.channel)
                                .font(.system(size: 10.5))
                                .foregroundColor(AppTheme.textSub)
                                .lineLimit(1)
                        }
                        Spacer()
                    }
                }
                Button(action: { music.togglePlayPause() }) {
                    Image(systemName: music.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 34, height: 34)
                        .background(AppTheme.emerald)
                        .cornerRadius(8)
                }
                Button(action: { music.playNext() }) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 32, height: 34)
                        .background(AppTheme.pillDark)
                        .cornerRadius(8)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(AppTheme.cardDark.opacity(0.97))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppTheme.emerald.opacity(0.6), lineWidth: 1))
            .cornerRadius(12)
            .shadow(color: Color.black.opacity(0.45), radius: 8, x: 0, y: 4)
            .padding(.horizontal, 10)
            .padding(.bottom, 54)
        }
    }
}

private struct MusicWebPlayerView: UIViewRepresentable {
    @ObservedObject var controller: ProxyanMusicController

    func makeUIView(context: Context) -> WKWebView {
        return controller.persistentWebView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
    }
}

struct MusicTabView: View {
    @ObservedObject var music: ProxyanMusicController
    @State private var showApiKeyBox: Bool = false
    @State private var draftApiKey: String = ""
    @State private var showVideoPlayer: Bool = false
    @State private var newPlaylistName: String = ""
    @State private var importYtPlaylistUrl: String = ""
    @State private var isDraggingSlider: Bool = false
    @State private var dragSliderValue: Double = 0

    private let categories: [(id: String, label: String)] = [
        ("radio", "📻 Radio Không QC"),
        ("trending", "🔥 Thịnh hành VN"),
        ("vpop", "🇻🇳 V-Pop"),
        ("lofi", "🎧 Lofi Chill"),
        ("usuk", "🌍 US-UK"),
        ("remix", "⚡ Remix"),
        ("favorites", "❤️ Yêu thích"),
        ("recent", "🕘 Gần đây"),
        ("playlists", "📂 Playlist")
    ]

    var body: some View {
        ZStack {
            AppTheme.bgDark.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("🎵 Proxyan Music")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(.white)
                        Spacer()
                        Button(action: {
                            draftApiKey = music.apiKey
                            showApiKeyBox.toggle()
                        }) {
                            Text(music.apiKey.isEmpty ? "🔑 Nhập API Key" : "🔑 API Key ✓")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(music.apiKey.isEmpty ? AppTheme.amber : AppTheme.emerald)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(AppTheme.pillDark)
                                .cornerRadius(8)
                        }
                    }

                    if showApiKeyBox {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("YOUTUBE DATA API V3 KEY (TỰ ĐỘNG LƯU KEYCHAIN)")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundColor(AppTheme.cyanAccent)
                            Text("🔐 Tự động sao lưu an toàn vào iOS Keychain trên máy — kể cả khi bạn xóa app và cài IPA phiên bản mới qua TrollStore, app vẫn tự nhớ API Key không cần nhập lại!")
                                .font(.system(size: 10.5))
                                .foregroundColor(AppTheme.textSub)
                            HStack(spacing: 8) {
                                SecureField("AIzaSy...", text: $draftApiKey)
                                    .autocapitalization(.none)
                                    .disableAutocorrection(true)
                                    .padding(9)
                                    .background(AppTheme.pillDark)
                                    .cornerRadius(8)
                                    .foregroundColor(.white)
                                Button("Lưu") {
                                    music.saveApiKey(draftApiKey)
                                    showApiKeyBox = false
                                }
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 14)
                                .frame(height: 36)
                                .background(AppTheme.emerald)
                                .cornerRadius(8)
                            }
                        }
                        .padding(12)
                        .background(AppTheme.cardDark)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppTheme.borderDark, lineWidth: 1))
                        .cornerRadius(12)
                    }

                    // Search Bar
                    HStack(spacing: 8) {
                        TextField("Tìm bài hát, ca sĩ trên YouTube Music...", text: $music.searchQuery, onCommit: {
                            music.searchYoutube()
                        })
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .padding(10)
                        .background(AppTheme.pillDark)
                        .cornerRadius(10)
                        .foregroundColor(.white)

                        Button(action: { music.searchYoutube() }) {
                            Text(music.isLoading ? "⏳" : "🔍")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(.white)
                                .frame(width: 44, height: 40)
                                .background(AppTheme.primaryBlue)
                                .cornerRadius(10)
                        }
                        .disabled(music.isLoading)
                    }

                    // Category Chips
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(categories, id: \.id) { cat in
                                let active = music.selectedCategory == cat.id
                                Button(action: { music.selectCategory(cat.id) }) {
                                    Text(cat.label)
                                        .font(.system(size: 11.5, weight: .bold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 7)
                                        .background(active ? AppTheme.emerald : AppTheme.pillDark)
                                        .cornerRadius(9)
                                }
                            }
                        }
                    }

                    // Active Player Card (v6.0 YouTube Music Style: Blurred Cover Art + Large Artwork / Video Toggle)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(music.currentTrack?.isLiveRadio == true ? "📻 RADIO KHÔNG QUẢNG CÁO (CHẠY NỀN)" : "🎵 YOUTUBE MUSIC (CHẠY NỀN)")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundColor(AppTheme.cyanAccent)
                            Spacer()
                            if let cur = music.currentTrack, !cur.isLiveRadio {
                                Button(action: { showVideoPlayer.toggle() }) {
                                    Text(showVideoPlayer ? "🖼 Ảnh bìa" : "📺 Video")
                                        .font(.system(size: 10.5, weight: .bold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(Color.black.opacity(0.45))
                                        .cornerRadius(7)
                                }
                            }
                            if music.sleepRemainingSeconds > 0 {
                                Text("🌙 \(music.formatCountdown(music.sleepRemainingSeconds))")
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundColor(AppTheme.amber)
                            }
                        }

                        // Keep persistent WebView at full media size (195pt) behind cover art so iOS WebKit recognizes real media for Lock Screen Now Playing
                        let showWeb = (music.currentTrack != nil && music.currentTrack?.isLiveRadio == false && showVideoPlayer)
                        ZStack {
                            MusicWebPlayerView(controller: music)
                                .frame(maxWidth: .infinity)
                                .frame(height: (music.currentTrack != nil && music.currentTrack?.isLiveRadio == false) ? 195 : 1)
                                .cornerRadius(14)
                                .clipped()
                                .allowsHitTesting(showWeb)

                            if let cur = music.currentTrack, !showWeb {
                                // Large YouTube Music Cover Artwork layered over full-size WebView
                                ZStack {
                                    if let artUrl = music.resolvedThumbnailURL(for: cur) {
                                        AsyncImage(url: artUrl) { phase in
                                            switch phase {
                                            case .success(let image):
                                                image
                                                    .resizable()
                                                    .aspectRatio(contentMode: .fill)
                                            default:
                                                LinearGradient(colors: [AppTheme.primaryBlue.opacity(0.6), AppTheme.cardDark], startPoint: .topLeading, endPoint: .bottomTrailing)
                                                    .overlay(Image(systemName: cur.isLiveRadio ? "radio.fill" : "music.note").font(.system(size: 44)).foregroundColor(.white.opacity(0.85)))
                                            }
                                        }
                                    } else {
                                        LinearGradient(colors: [AppTheme.emerald.opacity(0.55), AppTheme.primaryBlue.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing)
                                            .overlay(Image(systemName: cur.isLiveRadio ? "radio.fill" : "music.note").font(.system(size: 44)).foregroundColor(.white.opacity(0.9)))
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 195)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.16), lineWidth: 1))
                                .shadow(color: Color.black.opacity(0.45), radius: 10, x: 0, y: 6)
                            }
                        }

                        if let cur = music.currentTrack {

                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(cur.title)
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundColor(.white)
                                        .lineLimit(2)
                                    Text(cur.channel)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundColor(Color.white.opacity(0.78))
                                        .lineLimit(1)
                                }
                                Spacer()
                                Button(action: { music.toggleFavorite(cur) }) {
                                    Image(systemName: music.isFavorite(cur) ? "heart.fill" : "heart")
                                        .font(.system(size: 20))
                                        .foregroundColor(music.isFavorite(cur) ? .red : .white.opacity(0.8))
                                }
                            }
                            .padding(.top, 2)

                            // v6.1/v7.1 Live Seek Bar (01:23 / 03:45) — seeks only on user drag release
                            if !cur.isLiveRadio && music.durationSec > 0 {
                                VStack(spacing: 2) {
                                    Slider(
                                        value: Binding(
                                            get: { isDraggingSlider ? dragSliderValue : min(music.currentTimeSec, music.durationSec) },
                                            set: { dragSliderValue = $0 }
                                        ),
                                        in: 0...max(1, music.durationSec),
                                        onEditingChanged: { editing in
                                            if editing {
                                                dragSliderValue = min(music.currentTimeSec, music.durationSec)
                                                isDraggingSlider = true
                                            } else {
                                                isDraggingSlider = false
                                                music.seekTo(dragSliderValue)
                                            }
                                        }
                                    )
                                    .accentColor(AppTheme.emerald)
                                    HStack {
                                        Text(music.formatCountdown(Int(isDraggingSlider ? dragSliderValue : music.currentTimeSec)))
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundColor(Color.white.opacity(0.8))
                                        Spacer()
                                        Text(music.formatCountdown(Int(music.durationSec)))
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundColor(Color.white.opacity(0.8))
                                    }
                                }
                            }

                            HStack(spacing: 8) {
                                Button(action: { music.shuffleEnabled.toggle() }) {
                                    Text("🔀")
                                        .font(.system(size: 15))
                                        .frame(width: 40, height: 38)
                                        .background(music.shuffleEnabled ? AppTheme.primaryBlue : AppTheme.pillDark)
                                        .cornerRadius(9)
                                }
                                Button(action: { music.playPrevious() }) {
                                    Text("⏮")
                                        .font(.system(size: 16))
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 38)
                                        .background(AppTheme.pillDark)
                                        .cornerRadius(9)
                                }
                                Button(action: { music.togglePlayPause() }) {
                                    Text(music.isPlaying ? "⏸ Tạm dừng" : "▶ Tiếp tục")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 38)
                                        .background(music.isPlaying ? AppTheme.amber : AppTheme.emerald)
                                        .cornerRadius(9)
                                }
                                Button(action: { music.playNext() }) {
                                    Text("⏭")
                                        .font(.system(size: 16))
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 38)
                                        .background(AppTheme.pillDark)
                                        .cornerRadius(9)
                                }
                                Button(action: { music.repeatOne.toggle() }) {
                                    Text(music.repeatOne ? "🔂" : "🔁")
                                        .font(.system(size: 16))
                                        .frame(width: 44, height: 38)
                                        .background(music.repeatOne ? AppTheme.primaryBlue : AppTheme.pillDark)
                                        .cornerRadius(9)
                                }
                            }

                            // v7.0 Playback Speed, Synced Lyrics & Autoplay Row
                            HStack(spacing: 6) {
                                Button(action: {
                                    music.showLyricsPanel.toggle()
                                    if music.showLyricsPanel && music.lyricsResult == nil {
                                        music.loadLyricsForCurrent()
                                    }
                                }) {
                                    Text(music.showLyricsPanel ? "🎤 Ẩn lời" : "🎤 Lời bài hát")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 10)
                                        .frame(height: 30)
                                        .background(music.showLyricsPanel ? AppTheme.emerald : Color.black.opacity(0.45))
                                        .cornerRadius(8)
                                }
                                if !cur.isLiveRadio {
                                    Menu {
                                        ForEach([0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { sp in
                                            Button(String(format: "%.2gx", sp)) { music.setPlaybackSpeed(sp) }
                                        }
                                    } label: {
                                        Text(String(format: "⏩ %.2gx", music.playbackSpeed))
                                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                                            .foregroundColor(AppTheme.cyanAccent)
                                            .padding(.horizontal, 9)
                                            .frame(height: 30)
                                            .background(Color.black.opacity(0.45))
                                            .cornerRadius(8)
                                    }
                                }
                                Spacer()
                                Button(action: { music.autoplayRelated.toggle() }) {
                                    Text(music.autoplayRelated ? "∞ Autoplay ON" : "∞ Autoplay OFF")
                                        .font(.system(size: 10.5, weight: .bold))
                                        .foregroundColor(music.autoplayRelated ? AppTheme.emerald : AppTheme.textSub)
                                        .padding(.horizontal, 8)
                                        .frame(height: 30)
                                        .background(Color.black.opacity(0.45))
                                        .cornerRadius(8)
                                }
                            }

                            if music.showLyricsPanel {
                                VStack(alignment: .leading, spacing: 6) {
                                    if music.isLoadingLyrics {
                                        Text("⏳ Đang tìm lời bài hát trên LRCLIB...")
                                            .font(.system(size: 11.5))
                                            .foregroundColor(AppTheme.cyanAccent)
                                    } else if let lyr = music.lyricsResult {
                                        Text(lyr.isSynced ? "🎤 LỜI ĐỒNG BỘ (SYNCED LYRICS)" : "🎤 LỜI BÀI HÁT")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundColor(AppTheme.emerald)
                                        ScrollView {
                                            VStack(alignment: .leading, spacing: 5) {
                                                if lyr.isSynced {
                                                    let activeIdx = lyr.lines.lastIndex(where: { $0.timeSec <= music.currentTimeSec + 0.4 }) ?? -1
                                                    ForEach(Array(lyr.lines.enumerated()), id: \.offset) { idx, ln in
                                                        Text(ln.text)
                                                            .font(.system(size: idx == activeIdx ? 14 : 12, weight: idx == activeIdx ? .bold : .regular))
                                                            .foregroundColor(idx == activeIdx ? AppTheme.emerald : Color.white.opacity(0.68))
                                                    }
                                                } else {
                                                    Text(lyr.plainText)
                                                        .font(.system(size: 12))
                                                        .foregroundColor(.white.opacity(0.9))
                                                }
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                        .frame(maxHeight: 170)
                                    } else if !music.lyricsError.isEmpty {
                                        Text(music.lyricsError)
                                            .font(.system(size: 11.5))
                                            .foregroundColor(AppTheme.amber)
                                    }
                                }
                                .padding(10)
                                .background(Color.black.opacity(0.5))
                                .cornerRadius(10)
                            }
                        } else {
                            Text("Chọn 1 đài Radio Không QC 24/7 bên dưới hoặc tìm bài hát YouTube để bắt đầu phát nhạc nền.")
                                .font(.system(size: 12))
                                .foregroundColor(AppTheme.textSub)
                        }

                        Divider().background(AppTheme.borderDark)

                        // Custom Sleep Timer (Minutes or Hours)
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("🌙 HẸN GIỜ NGỦ (TỰ TẮT NHẠC)")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundColor(AppTheme.emerald)
                                Spacer()
                                if music.sleepRemainingSeconds > 0 {
                                    Button("Hủy hẹn giờ") {
                                        music.cancelSleepTimer()
                                    }
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(.red)
                                }
                            }

                            HStack(spacing: 6) {
                                sleepPresetBtn("15 phút", mins: 15)
                                sleepPresetBtn("30 phút", mins: 30)
                                sleepPresetBtn("1 giờ", mins: 60)
                                Button(action: { music.stopAfterCurrentTrack.toggle() }) {
                                    Text(music.stopAfterCurrentTrack ? "⏹ Hết bài ✓" : "⏹ Hết bài")
                                        .font(.system(size: 10.5, weight: .bold))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 30)
                                        .background(music.stopAfterCurrentTrack ? AppTheme.amber : AppTheme.pillDark)
                                        .cornerRadius(7)
                                }
                            }

                            HStack(spacing: 8) {
                                TextField("Tùy chỉnh", text: $music.customSleepAmount)
                                    .keyboardType(.decimalPad)
                                    .padding(8)
                                    .frame(width: 82)
                                    .background(AppTheme.pillDark)
                                    .cornerRadius(8)
                                    .foregroundColor(.white)

                                Button(action: { music.customSleepUnitHours = false }) {
                                    Text("Phút")
                                        .font(.system(size: 11.5, weight: .bold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 10)
                                        .frame(height: 34)
                                        .background(!music.customSleepUnitHours ? AppTheme.primaryBlue : AppTheme.pillDark)
                                        .cornerRadius(7)
                                }
                                Button(action: { music.customSleepUnitHours = true }) {
                                    Text("Giờ")
                                        .font(.system(size: 11.5, weight: .bold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 10)
                                        .frame(height: 34)
                                        .background(music.customSleepUnitHours ? AppTheme.primaryBlue : AppTheme.pillDark)
                                        .cornerRadius(7)
                                }
                                Button(action: { music.startCustomSleepTimer() }) {
                                    Text("Đặt giờ")
                                        .font(.system(size: 11.5, weight: .bold))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 34)
                                        .background(AppTheme.emerald)
                                        .cornerRadius(7)
                                }
                            }
                        }
                    }
                    .padding(14)
                    .background(
                        ZStack {
                            AppTheme.cardDark
                            if let cur = music.currentTrack, let artUrl = music.resolvedThumbnailURL(for: cur) {
                                AsyncImage(url: artUrl) { phase in
                                    if case .success(let img) = phase {
                                        img
                                            .resizable()
                                            .aspectRatio(contentMode: .fill)
                                            .blur(radius: 26)
                                            .opacity(0.45)
                                    }
                                }
                                LinearGradient(
                                    colors: [Color.black.opacity(0.35), AppTheme.cardDark.opacity(0.92)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            }
                        }
                        .clipped()
                    )
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(16)

                    if !music.errorMessage.isEmpty {
                        Text(music.errorMessage)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(AppTheme.amber)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(AppTheme.cardDark)
                            .cornerRadius(10)
                    }

                    // v6.1 Custom Playlists Bar when "playlists" category selected
                    if music.selectedCategory == "playlists" {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("📂 PLAYLIST CỦA BẠN")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(AppTheme.cyanAccent)
                            HStack(spacing: 8) {
                                TextField("Tên playlist mới (vd: Nhạc ngủ, Gym)", text: $newPlaylistName)
                                    .padding(9)
                                    .background(AppTheme.pillDark)
                                    .cornerRadius(8)
                                    .foregroundColor(.white)
                                Button("+ Tạo") {
                                    music.createPlaylist(name: newPlaylistName)
                                    newPlaylistName = ""
                                }
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 12)
                                .frame(height: 36)
                                .background(AppTheme.emerald)
                                .cornerRadius(8)
                            }
                            HStack(spacing: 8) {
                                TextField("Dán link Playlist YouTube (?list=...)", text: $importYtPlaylistUrl)
                                    .autocapitalization(.none)
                                    .disableAutocorrection(true)
                                    .padding(9)
                                    .background(AppTheme.pillDark)
                                    .cornerRadius(8)
                                    .foregroundColor(.white)
                                Button(music.isImportingPlaylist ? "⏳" : "📥 Nhập YT") {
                                    music.importYoutubePlaylist(urlOrId: importYtPlaylistUrl, name: newPlaylistName)
                                    importYtPlaylistUrl = ""
                                    newPlaylistName = ""
                                }
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 10)
                                .frame(height: 36)
                                .background(AppTheme.primaryBlue)
                                .cornerRadius(8)
                                .disabled(music.isImportingPlaylist || importYtPlaylistUrl.trimmingCharacters(in: .whitespaces).isEmpty)
                            }
                            ForEach(music.playlists) { pl in
                                HStack {
                                    Button(action: {
                                        music.tracks = pl.tracks
                                        music.queue = pl.tracks
                                        if let first = pl.tracks.first { music.playTrack(first, inList: pl.tracks) }
                                    }) {
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text("📂 \(pl.name)")
                                                .font(.system(size: 13, weight: .bold))
                                                .foregroundColor(.white)
                                            Text("\(pl.tracks.count) bài hát")
                                                .font(.system(size: 10.5))
                                                .foregroundColor(AppTheme.textSub)
                                        }
                                    }
                                    Spacer()
                                    if let cur = music.currentTrack {
                                        Button("+ Bài đang phát") {
                                            music.addTrack(cur, toPlaylistId: pl.id)
                                        }
                                        .font(.system(size: 10.5, weight: .bold))
                                        .foregroundColor(AppTheme.emerald)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 5)
                                        .background(AppTheme.bgDark)
                                        .cornerRadius(7)
                                    }
                                }
                                .padding(9)
                                .background(AppTheme.pillDark)
                                .cornerRadius(9)
                            }
                        }
                        .padding(12)
                        .background(AppTheme.cardDark)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppTheme.borderDark, lineWidth: 1))
                        .cornerRadius(12)
                    }

                    // Track List
                    VStack(alignment: .leading, spacing: 8) {
                        Text(music.selectedCategory == "radio" ? "ĐÀI RADIO / LOFI KHÔNG QUẢNG CÁO 24/7" : "DANH SÁCH BÀI HÁT (\(music.tracks.count))")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.textSub)

                        ForEach(music.tracks) { track in
                            let isCur = music.currentTrack?.id == track.id
                            HStack(spacing: 10) {
                                Button(action: { music.playTrack(track, inList: music.tracks) }) {
                                    HStack(spacing: 10) {
                                        ZStack {
                                            if let thumbUrl = music.resolvedThumbnailURL(for: track) {
                                                AsyncImage(url: thumbUrl) { phase in
                                                    switch phase {
                                                    case .success(let img):
                                                        img.resizable().aspectRatio(contentMode: .fill)
                                                    default:
                                                        RoundedRectangle(cornerRadius: 8)
                                                            .fill(isCur ? AppTheme.emerald : AppTheme.pillDark)
                                                            .overlay(Image(systemName: "music.note").foregroundColor(.white))
                                                    }
                                                }
                                            } else {
                                                RoundedRectangle(cornerRadius: 8)
                                                    .fill(isCur ? AppTheme.emerald : AppTheme.pillDark)
                                                    .overlay(Image(systemName: track.isLiveRadio ? "radio.fill" : "music.note").foregroundColor(.white))
                                            }
                                            if isCur {
                                                Color.black.opacity(0.35)
                                                Image(systemName: music.isPlaying ? "waveform" : "pause.fill")
                                                    .font(.system(size: 15, weight: .bold))
                                                    .foregroundColor(AppTheme.emerald)
                                            }
                                        }
                                        .frame(width: 56, height: 42)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(track.title)
                                                .font(.system(size: 13, weight: .bold))
                                                .foregroundColor(isCur ? AppTheme.emerald : .white)
                                                .lineLimit(2)
                                                .multilineTextAlignment(.leading)
                                            Text(track.channel)
                                                .font(.system(size: 11))
                                                .foregroundColor(AppTheme.textSub)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                    }
                                }
                                Button(action: { music.addToPlayNext(track) }) {
                                    Text("⏭+")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(AppTheme.cyanAccent)
                                        .padding(6)
                                }
                                Button(action: { music.toggleFavorite(track) }) {
                                    Image(systemName: music.isFavorite(track) ? "heart.fill" : "heart")
                                        .font(.system(size: 15))
                                        .foregroundColor(music.isFavorite(track) ? .red : AppTheme.textSub)
                                        .padding(6)
                                }
                            }
                            .padding(10)
                            .background(AppTheme.cardDark)
                            .overlay(RoundedRectangle(cornerRadius: 11).stroke(isCur ? AppTheme.emerald : AppTheme.borderDark, lineWidth: isCur ? 1.4 : 1))
                            .cornerRadius(11)
                        }
                    }
                }
                .padding(14)
            }
        }
    }

    private func sleepPresetBtn(_ label: String, mins: Int) -> some View {
        Button(action: { music.startSleepTimer(minutes: mins) }) {
            Text(label)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 30)
                .background(AppTheme.pillDark)
                .cornerRadius(7)
        }
    }
}
