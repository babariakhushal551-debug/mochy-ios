import AVFoundation
import MediaPlayer
import UIKit

@MainActor
final class Player: ObservableObject {
    enum RepeatMode: String, CaseIterable { case off, all, one }

    @Published private(set) var queue: [Track] = []
    @Published private(set) var index: Int?
    @Published private(set) var position: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var recordingID: String?
    @Published private(set) var playing = false
    @Published private(set) var loading = false
    @Published private(set) var sleepUntil: Date?
    @Published var error: String?
    @Published var autoplay = true {
        didSet { UserDefaults.standard.set(autoplay, forKey: "autoplay") }
    }
    @Published var shuffle = false {
        didSet { UserDefaults.standard.set(shuffle, forKey: "shuffle") }
    }
    @Published var repeatMode = RepeatMode.off {
        didSet { UserDefaults.standard.set(repeatMode.rawValue, forKey: "repeatMode") }
    }
    @Published var speed: Float = 1 {
        didSet { if wantsPlay && engine.currentItem != nil { engine.rate = speed }; updateNowPlaying() }
    }

    var track: Track? { index.flatMap { queue.indices.contains($0) ? queue[$0] : nil } }
    let engine = AVPlayer()
    private let library: Library
    private var request: Task<Void, Never>?
    private var startupWatch: Task<Void, Never>?
    private var radioTask: Task<Void, Never>?
    private var stationSeed: Track?
    private var stationCursor: RadioCursor?
    private var advanceAfterRadio = false
    private var failedSources: Set<URL> = []
    private var currentSource: URL?
    private var automaticStart = false
    private var radioFailures = 0
    private var artworkTask: Task<Void, Never>?
    private var sleepTask: Task<Void, Never>?
    private var artwork: UIImage?
    private var generation = UUID()
    private var status: NSKeyValueObservation?
    private var itemDuration: NSKeyValueObservation?
    private var timeControl: NSKeyValueObservation?
    private var timeObserver: Any?
    private var playbackEnd: Double?
    private var handledEnd = false
    private var pendingSeek: UUID?
    private var notices: [NSObjectProtocol] = []
    private var wantsPlay = false
    private var didLogTrack = false
    private var lastCheckpoint = 0.0
    private var uncommittedListeningTime = 0.0
    private var shuffledBack: [Int] = []

    init(library: Library) {
        self.library = library
        autoplay = UserDefaults.standard.object(forKey: "autoplay") as? Bool ?? true
        shuffle = UserDefaults.standard.bool(forKey: "shuffle")
        repeatMode = UserDefaults.standard.string(forKey: "repeatMode").flatMap(RepeatMode.init(rawValue:)) ?? .off
        for id in library.data.queue {
            if let track = library.data.tracks[id] { queue.append(track) }
        }
        stationSeed = library.data.stationSeed.flatMap { library.data.tracks[$0] }
        stationCursor = library.data.stationCursor
        if let index = library.data.currentIndex, queue.indices.contains(index) {
            self.index = index
            position = max(0, library.data.position)
            duration = PlaybackDuration.valid(track?.duration) ?? 0
        }
        engine.allowsExternalPlayback = true
        engine.actionAtItemEnd = .pause
        timeControl = engine.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                self.playing = self.engine.timeControlStatus == .playing
                if self.playing { self.loading = false }
                self.updateNowPlaying()
            }
        }
        timeObserver = engine.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.066, preferredTimescale: 600), queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.clock(self.engine.currentTime())
            }
        }
        observeNotices()
        installRemoteCommands()
    }

    func start(_ track: Track, in tracks: [Track] = []) {
        stationSeed = nil
        stationCursor = nil
        radioFailures = 0
        queue = tracks.isEmpty ? [track] : tracks
        if let first = queue.firstIndex(where: { $0.id == track.id }) { index = first }
        else { queue.insert(track, at: 0); index = 0 }
        shuffledBack = []
        loadCurrent()
    }

    func startRadio(_ track: Track) {
        start(track)
        stationSeed = track
        checkpoint()
        requestRadio(advance: false)
    }

    func append(_ track: Track, next: Bool = false) {
        if next, let index { queue.insert(track, at: index + 1) }
        else { queue.append(track) }
        if index == nil { index = 0; position = 0 }
        checkpoint()
    }

    func remove(at offsets: IndexSet) {
        guard !offsets.isEmpty else { return }
        let selected = index
        queue = queue.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        shuffledBack = []
        guard let selected else { checkpoint(); return }
        let adjusted = selected - offsets.filter { $0 < selected }.count
        if queue.isEmpty {
            index = nil
            loadCurrent()
        } else if offsets.contains(selected) {
            index = min(adjusted, queue.count - 1)
            loadCurrent(autoPlay: wantsPlay)
        } else {
            index = adjusted
            checkpoint()
        }
    }

    func select(_ index: Int) {
        guard queue.indices.contains(index) else { return }
        recordSkipIfNeeded()
        self.index = index
        shuffledBack = []
        loadCurrent()
    }

    func next(automatic: Bool = false) {
        guard let index else { return }
        if !automatic { recordSkipIfNeeded() }
        if automatic && repeatMode == .one { seek(0); resume(); return }
        if shuffle && queue.count > 1 {
            let pool = queue.indices.filter { $0 != index && !shuffledBack.contains($0) }
            if let next = pool.randomElement() {
                shuffledBack.append(index)
                self.index = next
                loadCurrent(automatic: automatic)
                return
            }
            if repeatMode == .all {
                shuffledBack = [index]
                self.index = queue.indices.filter { $0 != index }.randomElement()
                loadCurrent(automatic: automatic)
            } else if !requestRadio(advance: true), automatic { finishQueue() }
            return
        }
        if queue.indices.contains(index + 1) { self.index = index + 1; loadCurrent(automatic: automatic) }
        else if repeatMode == .all { self.index = 0; loadCurrent(automatic: automatic) }
        else if !requestRadio(advance: true), automatic { finishQueue() }
    }

    @discardableResult
    private func requestRadio(advance: Bool) -> Bool {
        guard (!advance || autoplay), let seed = track, seed.source != .local else { return false }
        if radioTask != nil {
            if advance { advanceAfterRadio = true; loading = true }
            return true
        }
        if stationSeed == nil || (advance && stationCursor == nil && queue.count > 1) { stationSeed = seed }
        guard let stationSeed else { return false }
        let cursor = stationCursor
        let token = generation
        advanceAfterRadio = advance
        if advance { loading = true }
        radioTask = Task {
            var nextCursor = cursor
            var nextTracks: [Track] = []
            for _ in 0..<3 {
                guard !Task.isCancelled else { return }
                guard let page = try? await Catalog.station(stationSeed, cursor: nextCursor) else { break }
                nextCursor = page.cursor
                nextTracks = ListeningTaste(library.data).station(page.tracks, after: queue, limit: 50)
                if !nextTracks.isEmpty || nextCursor == nil { break }
            }
            guard token == generation, !Task.isCancelled else { return }
            radioTask = nil
            stationCursor = nextCursor
            let advance = advanceAfterRadio
            advanceAfterRadio = false
            if !nextTracks.isEmpty {
                let nextIndex = queue.count
                queue.append(contentsOf: nextTracks)
                if advance {
                    index = nextIndex
                    loadCurrent(automatic: true)
                }
                else { checkpoint() }
            } else if advance {
                loading = false
                finishQueue()
            }
        }
        return true
    }

    private func finishQueue() {
        seek(0)
        pause()
    }

    func previous() {
        guard let index else { return }
        if position > 3 { seek(0); return }
        if shuffle, let previous = shuffledBack.popLast() { self.index = previous; loadCurrent() }
        else if index > 0 { self.index = index - 1; loadCurrent() }
        else { seek(0) }
    }

    func toggle() { wantsPlay ? pause() : resume() }

    func pause() {
        startupWatch?.cancel()
        if advanceAfterRadio {
            advanceAfterRadio = false
            if engine.currentItem != nil { loading = false }
        }
        wantsPlay = false
        engine.pause()
        if engine.currentItem?.status == .readyToPlay { loading = false }
        playing = false
        updateNowPlaying()
        checkpoint()
    }

    func resume() {
        guard track != nil else { return }
        if loading { wantsPlay = true; return }
        guard let item = engine.currentItem, item.status != .failed else {
            loadCurrent(startAt: position)
            return
        }
        do {
            try activateAudio()
            if handledEnd, !advanceAfterRadio { handledEnd = false }
            wantsPlay = true
            engine.playImmediately(atRate: speed)
            watchForStartup()
        } catch { self.error = error.localizedDescription }
    }

    func seek(_ seconds: Double) {
        guard seconds.isFinite, track != nil else { return }
        position = min(max(0, seconds), duration > 0 ? duration : max(0, seconds))
        if let item = engine.currentItem {
            let operation = UUID()
            pendingSeek = operation
            let target = CMTime(seconds: position, preferredTimescale: 600)
            engine.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] completed in
                Task { @MainActor in
                    guard let self, self.pendingSeek == operation, self.engine.currentItem === item else { return }
                    self.pendingSeek = nil
                    if completed { self.clock(self.engine.currentTime()) }
                }
            }
        }
        updateNowPlaying()
        checkpoint()
    }

    func setSleepTimer(_ minutes: Int?) {
        sleepTask?.cancel()
        sleepUntil = minutes.map { Date().addingTimeInterval(Double($0) * 60) }
        guard let minutes else { return }
        sleepTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(Double(minutes) * 60)) } catch { return }
            self?.pause()
            self?.sleepUntil = nil
        }
    }

    func checkpoint() {
        lastCheckpoint = position
        let elapsed = uncommittedListeningTime
        let saved = library.change {
            for track in queue where $0.tracks[track.id] == nil { $0.tracks[track.id] = track }
            $0.queue = queue.map(\.id)
            $0.currentIndex = index
            $0.position = position.isFinite ? position : 0
            $0.stationSeed = stationSeed?.id
            $0.stationCursor = stationCursor
            if elapsed > 0 { $0.listeningSeconds = ($0.listeningSeconds ?? 0) + elapsed }
        }
        if saved { uncommittedListeningTime = 0 }
    }

    private func activateAudio() throws {
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.playback, mode: .default)
        try audio.setActive(true)
    }

    private func loadCurrent(startAt: Double = 0, autoPlay: Bool = true, automatic: Bool = false) {
        request?.cancel()
        startupWatch?.cancel()
        radioTask?.cancel()
        radioTask = nil
        advanceAfterRadio = false
        artworkTask?.cancel()
        generation = UUID()
        let token = generation
        status = nil
        itemDuration = nil
        playbackEnd = nil
        handledEnd = false
        pendingSeek = nil
        recordingID = nil
        engine.pause()
        engine.replaceCurrentItem(with: nil)
        wantsPlay = autoPlay
        playing = false
        loading = false
        didLogTrack = false
        automaticStart = automatic
        currentSource = nil
        failedSources = []
        error = nil
        artwork = nil
        position = startAt
        duration = PlaybackDuration.valid(track?.duration) ?? 0
        checkpoint()
        updateNowPlaying()
        guard let track else { wantsPlay = false; return }
        loading = true
        resolve(track, token: token)
        if let index, stationCursor != nil, queue.count - index <= 4, autoplay { requestRadio(advance: false) }
        if let local = track.filename.flatMap({ library.fileURL($0 + ".cover") }) {
            artwork = UIImage(contentsOfFile: local.path)
            updateNowPlaying()
        } else if let url = track.artwork {
            artworkTask = Task {
                guard let image = await ArtworkLoader.image(for: url, pixels: 900),
                      token == generation, !Task.isCancelled else { return }
                artwork = image
                updateNowPlaying()
            }
        }
    }

    private func resolve(_ track: Track, token: UUID) {
        request = Task {
            do {
                let media = try await library.playableMedia(track, excluding: failedSources)
                guard token == generation, !Task.isCancelled else { return }
                let url = media.url
                currentSource = url
                recordingID = media.recordingID
                let local = url.isFileURL
                let asset = AVURLAsset(url: url, options: local ? [AVURLAssetPreferPreciseDurationAndTimingKey: true] : nil)
                let item = AVPlayerItem(asset: asset)
                duration = PlaybackDuration.displayed(catalog: track.duration, provider: media.duration, item: nil, local: local)
                itemDuration = item.observe(\.duration, options: [.new]) { [weak self] item, _ in
                    Task { @MainActor in
                        guard let self, token == self.generation, self.engine.currentItem === item else { return }
                        self.refreshDuration(item, track: track, media: media)
                    }
                }
                status = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
                    Task { @MainActor in
                        guard let self, token == self.generation, self.engine.currentItem === item else { return }
                        if item.status == .readyToPlay {
                            if !self.wantsPlay { self.loading = false }
                            self.refreshDuration(item, track: track, media: media)
                            self.updateNowPlaying()
                        } else if item.status == .failed {
                            self.retryStream(item.error ?? MusicError.noStream)
                        }
                    }
                }
                engine.replaceCurrentItem(with: item)
                if position > 0 {
                    await engine.seek(to: CMTime(seconds: position, preferredTimescale: 600))
                    guard token == generation, !Task.isCancelled else { return }
                }
                if wantsPlay {
                    try activateAudio()
                    engine.playImmediately(atRate: speed)
                    watchForStartup()
                }
            } catch {
                guard token == generation, !Task.isCancelled else { return }
                finishFailure(error)
            }
        }
    }

    private func refreshDuration(_ item: AVPlayerItem, track: Track, media: PlayableMedia) {
        let boundary = PlaybackDuration.endBoundary(catalog: track.duration, provider: media.duration,
                                                    item: item.duration.seconds, local: media.url.isFileURL)
        if playbackEnd != boundary {
            playbackEnd = boundary
            item.forwardPlaybackEndTime = boundary.map { CMTime(seconds: $0, preferredTimescale: 600) } ?? .invalid
        }
        let value = PlaybackDuration.displayed(catalog: track.duration, provider: media.duration,
                                              item: item.duration.seconds, local: media.url.isFileURL)
        guard duration != value else { return }
        duration = value
        updateNowPlaying()
    }

    private func retryStream(_ error: Error) {
        guard let track, let source = currentSource, failedSources.count < 3,
              track.source != .local && track.source != .link else { finishFailure(error); return }
        currentSource = nil
        failedSources.insert(source)
        startupWatch?.cancel()
        request?.cancel()
        status = nil
        itemDuration = nil
        playbackEnd = nil
        handledEnd = false
        pendingSeek = nil
        recordingID = nil
        engine.replaceCurrentItem(with: nil)
        loading = true
        resolve(track, token: generation)
    }

    private func watchForStartup() {
        startupWatch?.cancel()
        guard let source = currentSource, source.isFileURL == false else { return }
        let token = generation
        let startedAt = position
        startupWatch = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(14)) } catch { return }
            guard let self, self.generation == token, self.currentSource == source, self.wantsPlay,
                  self.position < startedAt + 0.5 else { return }
            self.retryStream(MusicError.noStream)
        }
    }

    private func finishFailure(_ error: Error) {
        if automaticStart && wantsPlay && radioFailures < 3, let index, queue.indices.contains(index + 1) {
            radioFailures += 1
            self.index = index + 1
            loadCurrent(automatic: true)
        } else {
            fail(error)
        }
    }

    private func recordSkipIfNeeded() {
        guard let track, wantsPlay, position >= 1, position < 25,
              duration <= 0 || position < duration * 0.35 else { return }
        library.change {
            var skips = $0.skips ?? []
            skips.append(ListeningSkip(trackID: track.id, artist: track.artist, date: Date()))
            $0.skips = Array(skips.suffix(200))
        }
    }

    private func fail(_ error: Error) {
        startupWatch?.cancel()
        wantsPlay = false
        loading = false
        playing = false
        engine.pause()
        self.error = error.localizedDescription
        updateNowPlaying()
    }

    private func clock(_ time: CMTime) {
        guard let item = engine.currentItem, item.status == .readyToPlay, time.seconds.isFinite,
              !handledEnd, pendingSeek == nil else { return }
        let played = playbackEnd.map { min($0, time.seconds) } ?? time.seconds
        let delta = played - position
        if playing && delta > 0 && delta <= 1.6 {
            uncommittedListeningTime += delta / max(0.5, Double(speed))
        }
        position = max(0, played)
        if let limit = sleepUntil, Date() >= limit { pause(); setSleepTimer(nil) }
        if let track, playing, !didLogTrack, position > 1 {
            radioFailures = 0
            didLogTrack = true
            library.change {
                $0.tracks[track.id] = track
                $0.history.insert(Played(trackID: track.id, date: Date()), at: 0)
                if $0.history.count > 5000 { $0.history.removeLast($0.history.count - 5000) }
            }
        }
        if abs(position - lastCheckpoint) >= 15 { checkpoint() }
        if let playbackEnd, time.seconds >= playbackEnd { finishItem(item) }
    }

    private func finishItem(_ item: AVPlayerItem) {
        guard engine.currentItem === item, wantsPlay, !handledEnd, pendingSeek == nil else { return }
        handledEnd = true
        startupWatch?.cancel()
        engine.pause()
        if repeatMode == .one {
            let token = generation
            position = 0
            Task {
                await engine.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
                guard generation == token, engine.currentItem === item else { return }
                handledEnd = false
                if wantsPlay { resume() }
                updateNowPlaying()
            }
        } else {
            next(automatic: true)
        }
    }

    private func updateNowPlaying() {
        guard let track else { MPNowPlayingInfoCenter.default().nowPlayingInfo = nil; return }
        var fields: [String: Any] = [MPMediaItemPropertyTitle: track.title,
                                     MPMediaItemPropertyArtist: track.artist,
                                     MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
                                     MPNowPlayingInfoPropertyPlaybackRate: playing ? speed : 0,
                                     MPNowPlayingInfoPropertyDefaultPlaybackRate: speed]
        if duration > 0 { fields[MPMediaItemPropertyPlaybackDuration] = duration }
        if let album = track.album { fields[MPMediaItemPropertyAlbumTitle] = album }
        if let image = artwork {
            fields[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = fields
    }

    private func observeNotices() {
        let center = NotificationCenter.default
        notices.append(center.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] notice in
            Task { @MainActor in
                guard let self, let item = notice.object as? AVPlayerItem else { return }
                self.finishItem(item)
            }
        })
        notices.append(center.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: nil, queue: .main) { [weak self] notice in
            Task { @MainActor in
                guard let self, notice.object as? AVPlayerItem === self.engine.currentItem else { return }
                self.retryStream(notice.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error ?? MusicError.noStream)
            }
        })
        notices.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] notice in
            Task { @MainActor in
                guard let self, let kind = notice.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt else { return }
                if kind == AVAudioSession.InterruptionType.ended.rawValue,
                   let options = notice.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt,
                   AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume), self.wantsPlay {
                    self.resume()
                }
            }
        })
        notices.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] notice in
            Task { @MainActor in
                if notice.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                    self?.pause()
                }
            }
        })
    }

    private func installRemoteCommands() {
        let commands = MPRemoteCommandCenter.shared()
        commands.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.resume() }; return .success }
        commands.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.pause() }; return .success }
        commands.togglePlayPauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.toggle() }; return .success }
        commands.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.next() }; return .success }
        commands.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.previous() }; return .success }
        commands.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(event.positionTime) }
            return .success
        }
    }
}
