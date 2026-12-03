import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

struct LyricsView: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @Environment(\.mochyMotion) private var motion
    private var reduceMotion: Bool { !motion.enabled }
    @AppStorage(LyricMotionStyle.key) private var motionStyle = LyricMotionStyle.rise
    @AppStorage(LyricMotionStyle.translationKey) private var showTranslation = false
    @AppStorage(CustomisationPreference.elementBlur) private var elementBlur = true
    let track: Track
    @State private var lyrics: Lyrics?
    @State private var source: String?
    @State private var attribution: Catalog.LyricAttribution?
    @State private var busy = false
    @State private var failure: String?
    @State private var pickFile = false
    @State private var loadAttempt = 0
    @State private var manualScroll = false
    @State private var recenter: Task<Void, Never>?
    @State private var timingSheet = false
    @State private var timingDraft = 0.0
    @State private var aligning = false
    @State private var timingMessage: String?
    @State private var matchingLine = false
    @State private var skippedSource: String?
    @State private var retimed: Lyrics?
    @State private var translationUnavailable = false

    private var captionKey: String? { player.recordingID.map { track.id + "|" + $0 } }
    private var captionMap: SongVideoMap? { captionKey.flatMap { library.data.lyricCaptionMaps?[$0] } }
    private var translationLanguage: String {
        Locale.current.language.languageCode?.identifier == "zh" ?
            (Locale.current.language.script?.identifier == "Hant" ? "zh-TW" : "zh-CN") :
            Locale.current.language.languageCode?.identifier ?? "en"
    }
    private var translationKey: String? { captionKey.map { $0 + "|" + translationLanguage } }
    private var translated: [String?]? {
        guard showTranslation else { return nil }
        return translationKey.flatMap { library.data.lyricCaptionTranslations?[$0] }
    }
    private var offset: Double {
        if timingSheet { return timingDraft }
        return library.data.lyricOffsets?[track.id] ??
            (captionMap == nil ? captionKey.flatMap { library.data.lyricCaptionOffsets?[$0] } : nil) ?? 0
    }
    private var lyricTime: Double { player.position + offset }
    private var scrollMotion: Animation {
        motionStyle.rises ? .timingCurve(0.42, 0, 0.16, 1, duration: 0.95) : .timingCurve(0.5, 0.45, 0, 1, duration: 0.95)
    }
    private let rowMotion = Animation.timingCurve(0.4, 0, 0.2, 1, duration: 0.42)

    var body: some View {
        VStack(spacing: 0) {
            if matchingLine {
                HStack {
                    Text("Tap a line when you hear it start.").font(MochyUI.font(13))
                    Spacer()
                    Button("Cancel") { matchingLine = false }
                }.padding(.horizontal, 36).padding(.bottom, 9)
            }
            if busy && lyrics == nil {
                MochyLoadingDots(label: "Finding lyrics").frame(maxHeight: .infinity)
            } else if let lyrics {
                if lyrics.timingQuality == 0 { plain(lyrics.raw) }
                else { timed(retimed ?? lyrics) }
            } else {
                ContentUnavailableView("Lyrics unavailable", systemImage: "quote.bubble",
                    description: Text("Try another source or import a lyrics file."))
            }
            footer
        }
        .task(id: loadAttempt) { await load(refresh: loadAttempt > 0) }
        .task(id: CaptionRequest(recording: player.recordingID, text: lyrics?.raw)) {
            guard let lyrics, let recording = player.recordingID, let key = captionKey,
                  library.data.lyricOffsets?[track.id] == nil, library.data.lyricCaptionMaps?[key] == nil,
                  source != "Imported" else { return }
            if let map = await Catalog.lyricTimingMap(for: recording, lyrics: lyrics), !Task.isCancelled,
               library.data.lyrics[track.id] == lyrics.raw, library.data.lyricOffsets?[track.id] == nil {
                saveMap(map, key: key, resetManual: false)
            }
        }
        .onChange(of: RetimingInput(raw: lyrics?.raw, map: captionMap), initial: true) { _, value in
            retimed = value.map.flatMap { map in lyrics?.retimed(using: map) }
        }
        .task(id: CaptionRequest(recording: showTranslation ? translationKey : nil, text: lyrics?.raw)) {
            translationUnavailable = false
            guard showTranslation, let lyrics, let recording = player.recordingID, let key = translationKey,
                  library.data.lyricCaptionTranslations?[key] == nil else { return }
            if let lines = await Catalog.lyricTranslation(for: recording, language: translationLanguage,
                                                         lyrics: lyrics, map: captionMap), !Task.isCancelled,
               library.data.lyrics[track.id] == lyrics.raw {
                library.change {
                    var cached = $0.lyricCaptionTranslations ?? [:]
                    cached[key] = lines
                    $0.lyricCaptionTranslations = cached
                }
            } else if !Task.isCancelled {
                translationUnavailable = true
            }
        }
        .sheet(isPresented: $timingSheet) { timingControls }
        .onDisappear { recenter?.cancel() }
        .fileImporter(isPresented: $pickFile, allowedContentTypes: [.plainText, UTType(filenameExtension: "lrc") ?? .data]) { result in
            do {
                let url = try result.get()
                let secured = url.startAccessingSecurityScopedResource()
                defer { if secured { url.stopAccessingSecurityScopedResource() } }
                let contents = try Data(contentsOf: url)
                guard let text = (String(data: contents, encoding: .utf8) ??
                                  String(data: contents, encoding: .utf16))?.nonEmpty else { throw MusicError.invalidData }
                store(text, from: "Imported")
            } catch { failure = error.localizedDescription }
        }
        .alert("Lyrics", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(failure ?? "") }
    }

    private var footer: some View {
        HStack {
            if let attribution {
                VStack(alignment: .leading, spacing: 3) {
                    Link("Lyrics from Unison", destination: attribution.sourceURL)
                    if let contributor = attribution.contributor {
                        if let url = attribution.contributorURL { Link(contributor, destination: url) }
                        else { Text(contributor) }
                    }
                }.font(MochyUI.font(12)).foregroundStyle(MochyUI.secondary)
            } else if let source {
                Text(source).font(MochyUI.font(12)).foregroundStyle(MochyUI.secondary)
            }
            if showTranslation && translationUnavailable {
                Text("No uploaded translation").font(MochyUI.font(11)).foregroundStyle(MochyUI.secondary)
            }
            Spacer()
            Menu {
                if source != "Imported" {
                    Button(source == nil ? "Find lyrics again" : "Try another lyrics source") {
                        skippedSource = source
                        loadAttempt += 1
                    }
                }
                Button("Import lyrics") { pickFile = true }
                if let lyrics, lyrics.timingQuality > 0 {
                    if player.recordingID != nil {
                        Toggle("Translated video captions", isOn: $showTranslation)
                    }
                    Picker("Lyrics motion", selection: $motionStyle) {
                        ForEach(LyricMotionStyle.allCases, id: \.self) { style in
                            Text(style.rawValue).tag(style)
                        }
                    }
                    Button("Lyric timing") {
                        timingDraft = offset
                        timingMessage = nil
                        timingSheet = true
                    }
                }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 20, weight: .semibold))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.accessibilityLabel("Lyrics options")
        }
        .padding(.horizontal, 35)
    }

    private var timingControls: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Lyric timing").font(MochyUI.font(23, .bold))
                Spacer()
                Button("Done") {
                    saveOffset(timingDraft)
                    timingSheet = false
                }
            }
            HStack {
                Button { setTiming(timingDraft - 0.05) } label: { Image(systemName: "minus") }
                    .accessibilityLabel("Later 50 milliseconds")
                Spacer()
                Text(timingDraft, format: .number.sign(strategy: .always()).precision(.fractionLength(2)))
                    .monospacedDigit().accessibilityIdentifier("lyric-timing-value")
                Text("s")
                Spacer()
                Button { setTiming(timingDraft + 0.05) } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Earlier 50 milliseconds")
            }
            Slider(value: $timingDraft, in: -30...30, step: 0.01, onEditingChanged: { editing in
                if !editing { saveOffset(timingDraft) }
            }).accessibilityLabel("Lyric timing")
            HStack {
                Text("Later")
                Spacer()
                Text("Earlier")
            }.font(MochyUI.font(13)).foregroundStyle(MochyUI.secondary)
            HStack {
                Button("Reset") { setTiming(0) }
                Spacer()
                if player.recordingID != nil {
                    Button(aligning ? "Matching captions…" : "Sync to video captions") {
                        Task { await syncTiming() }
                    }.disabled(aligning)
                }
            }
            Button("Match a line as it starts") {
                matchingLine = true
                timingSheet = false
            }
            if let timingMessage { Text(timingMessage).font(MochyUI.font(13)).foregroundStyle(MochyUI.secondary) }
        }
        .padding(24)
        .presentationDetents([.height(320), .medium])
        .presentationDragIndicator(.visible)
    }

    private func plain(_ text: String) -> some View {
        ScrollView {
            Text(text).font(MochyUI.font(26, .bold, relative: .title2))
                .lineSpacing(8).frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 36).padding(.vertical, 19)
        }.scrollIndicators(.hidden)
    }

    private func timed(_ lyrics: Lyrics) -> some View {
        let index = if let highlighted = lyrics.highlightedIndex(at: lyricTime) {
            Optional(highlighted)
        } else if lyrics.activeIndex(at: lyricTime) == lyrics.lines.count - 1 {
            Optional(lyrics.lines.count)
        } else { nil as Int? }
        let gap = interlude(in: lyrics, index: lyrics.activeIndex(at: lyricTime))
        let active = gap?.id ?? index
        let firstVoice = lyrics.lines.first { $0.voice != nil }?.voice
        let secondVoice = lyrics.lines.first { $0.voice != nil && $0.voice != firstVoice }?.voice
        return GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if let gap, gap.id == -1 { interludeRow(gap).id(gap.id) }
                        ForEach(lyrics.lines) { line in
                            if line.text.isEmpty {
                                Color.clear.frame(height: 1).id(line.id)
                            } else {
                                row(line, index: index, interlude: gap != nil, right: line.voice != nil && line.voice == secondVoice)
                                    .id(line.id)
                            }
                            if let gap, gap.id == -2 - line.id { interludeRow(gap).id(gap.id) }
                        }
                    }
                    .padding(.horizontal, 36)
                    .padding(.top, max(72, geometry.size.height * 0.055))
                    .padding(.bottom, geometry.size.height * 0.58)
                }
                .scrollIndicators(.hidden)
                .mask {
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0), .init(color: .white, location: 0.09),
                        .init(color: .white, location: 0.85), .init(color: .clear, location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                }
                .simultaneousGesture(DragGesture(minimumDistance: 8)
                    .onChanged { drag in
                        guard abs(drag.translation.height) > abs(drag.translation.width) else { return }
                        recenter?.cancel()
                        manualScroll = true
                    }
                    .onEnded { _ in if manualScroll { resumeFollowing(after: 3.5) } })
                .onChange(of: active, initial: true) { previous, current in
                    if !manualScroll, let current, current < lyrics.lines.count {
                        withAnimation(previous == current ? nil : motion.animate(scrollMotion)) {
                            proxy.scrollTo(current, anchor: UnitPoint(x: 0.5, y: 0.18))
                        }
                    }
                }
                .onChange(of: manualScroll) { _, manual in
                    if !manual, let active, active < lyrics.lines.count {
                        withAnimation(motion.animate(scrollMotion)) {
                            proxy.scrollTo(active, anchor: UnitPoint(x: 0.5, y: 0.18))
                        }
                    }
                }
            }
        }
    }

    private func row(_ line: LyricLine, index: Int?, interlude: Bool, right: Bool) -> some View {
        let distance = line.id - (index ?? -1)
        let active = !interlude && distance == 0
        let opacity = manualScroll || active ? 1.0 : distance == 1 ? 0.64 : distance < 0 ? 0.40 : 0.47
        let blur = manualScroll || active || reduceMotion || !elementBlur ? 0 : abs(distance) <= 1 ? 0.65 : 1.6
        let frame: Alignment = line.background ? .center : right ? .trailing : .leading
        let translation = translated.flatMap { $0.indices.contains(line.id) ? $0[line.id] : nil }
        return Button {
            recenter?.cancel()
            if matchingLine {
                let time = player.engine.currentTime().seconds
                let shift = line.seconds - (time.isFinite ? time : player.position)
                if abs(shift) <= 30 {
                    saveOffset(shift)
                    matchingLine = false
                } else {
                    failure = "Choose a line within 30 seconds of the current playback position."
                }
            } else {
                player.seek(max(0, line.seconds - offset))
            }
            manualScroll = false
        } label: {
            VStack(alignment: line.background ? .center : right ? .trailing : .leading, spacing: 5) {
                Group {
                    if active && !line.words.isEmpty {
                        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !player.playing)) { _ in
                            let clock = player.playing ? player.engine.currentTime().seconds + offset : lyricTime
                            motionStyle.highlighted(line, at: clock.isFinite ? clock : lyricTime, reduced: reduceMotion)
                                .shadow(color: .white.opacity(motionStyle.glows && elementBlur && !reduceMotion ? 0.22 : 0), radius: 5)
                        }
                    } else {
                        Text(line.text).foregroundStyle(.white)
                    }
                }.font(MochyUI.font(line.background ? 21 : 31, .bold, relative: .title2)).tracking(-0.75)
                if let translation {
                    Text(translation).font(MochyUI.font(15)).foregroundStyle(.white.opacity(0.76))
                }
            }
            .multilineTextAlignment(line.background ? .center : right ? .trailing : .leading)
            .frame(maxWidth: .infinity, alignment: frame)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
            .opacity(opacity)
            .blur(radius: blur)
            .offset(y: motionStyle.rises && !manualScroll && !reduceMotion && distance > 0 ? min(CGFloat(distance) * 2, 12) : 0)
        }
        .buttonStyle(.plain)
        .animation(motion.animate(rowMotion.delay(motionStyle.rises && distance > 0 ? 0.055 * Double(min(distance, 5)) : 0)), value: index)
        .animation(motion.animate(rowMotion), value: manualScroll)
        .accessibilityLabel(translation.map { line.text + ", " + $0 } ?? line.text)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private struct Interlude {
        let id: Int
        let start: Double
        let end: Double
    }

    private func interlude(in lyrics: Lyrics, index: Int?) -> Interlude? {
        guard let index else {
            if let first = lyrics.lines.first, first.seconds >= 4 {
                return Interlude(id: -1, start: 0, end: first.seconds)
            }
            return nil
        }
        let line = lyrics.lines[index]
        let start = line.text.isEmpty ? line.seconds : line.words.last?.end
        guard let start, lyrics.lines.indices.contains(index + 1) else { return nil }
        let end = lyrics.lines[index + 1].seconds
        return lyricTime >= start && end - start >= 4 ? Interlude(id: -2 - index, start: start, end: end) : nil
    }

    private func interludeRow(_ gap: Interlude) -> some View {
        let schedule = AnimationTimelineSchedule.animation(minimumInterval: 1.0 / 30, paused: !player.playing)
        return TimelineView(schedule) { _ in
            let clock = player.playing ? player.engine.currentTime().seconds + offset : lyricTime
            let elapsed = (clock.isFinite ? clock : lyricTime) - gap.start
            let progress: Double = min(1, max(0, elapsed / (gap.end - gap.start)))
            HStack(spacing: 7) {
                ForEach(0..<3) { index in
                    interludeDot(index, progress: progress, elapsed: elapsed)
                }
            }
            .frame(height: 56)
        }.accessibilityLabel("Instrumental break")
    }

    private func interludeDot(_ index: Int, progress: Double, elapsed: Double) -> some View {
        let light: Double = min(1, max(0, (progress * 3 - Double(index)) / 0.55))
        let angle: Double = elapsed * motion.rate * (2 * Double.pi / 2.6) - Double(index) * 0.9
        let bob: CGFloat = reduceMotion ? 0 : CGFloat(1.8 * sin(angle))
        return Circle().fill(Color.white.opacity(0.3 + light * 0.7))
            .frame(width: 12, height: 12)
            .offset(y: bob)
            .shadow(color: Color.white.opacity(0.42 * light), radius: 5)
    }

    private func resumeFollowing(after delay: Double) {
        recenter?.cancel()
        recenter = Task {
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            manualScroll = false
        }
    }

    private func load(refresh: Bool) async {
        let cached = library.data.lyrics[track.id]
        if let cached {
            lyrics = Lyrics(cached)
            source = library.data.lyricSources?[track.id]
            attribution = library.data.lyricAttributions?[track.id]
            guard refresh, source != "Imported" else { return }
        }
        busy = true
        defer { busy = false }
        if let result = await Catalog.lyrics(for: track, excluding: refresh ? skippedSource : nil), !Task.isCancelled,
           library.data.lyrics[track.id] == cached {
            if refresh && result.source != source {
                library.change { $0.lyricOffsets?[track.id] = nil }
            }
            store(result.text, from: result.source, attribution: result.attribution)
        } else if refresh && !Task.isCancelled {
            failure = "No other lyrics source returned a match for this recording."
        }
    }

    private func store(_ text: String, from source: String, attribution: Catalog.LyricAttribution? = nil) {
        lyrics = Lyrics(text)
        self.source = source
        self.attribution = attribution
        library.storeLyrics(text, source: source, attribution: attribution, trackID: track.id)
    }

    private func setTiming(_ value: Double) {
        timingDraft = min(30, max(-30, value))
        saveOffset(timingDraft)
    }

    private func saveOffset(_ value: Double) {
        library.change {
            var offsets = $0.lyricOffsets ?? [:]
            offsets[track.id] = min(30, max(-30, value))
            $0.lyricOffsets = offsets
        }
    }

    private func syncTiming() async {
        guard let lyrics, let recording = player.recordingID, let key = captionKey, !aligning else { return }
        aligning = true
        defer { aligning = false }
        if let corrected = await Catalog.lyricTimingMap(for: recording, lyrics: lyrics),
           library.data.lyrics[track.id] == lyrics.raw, player.recordingID == recording {
            saveMap(corrected, key: key, resetManual: true)
            timingDraft = 0
            timingMessage = "Matched to this recording’s captions."
        } else {
            timingMessage = "No matching timed captions were available."
        }
    }

    private func saveMap(_ map: SongVideoMap, key: String, resetManual: Bool) {
        library.change {
            var maps = $0.lyricCaptionMaps ?? [:]
            maps[key] = map
            $0.lyricCaptionMaps = maps
            if resetManual { $0.lyricOffsets?[track.id] = nil }
        }
    }

    private struct CaptionRequest: Equatable {
        let recording: String?
        let text: String?
    }
}

private struct RetimingInput: Equatable {
    let raw: String?
    let map: SongVideoMap?
}

// The line rolls one card-row at a time, as in Android MiniLyricsTicker.kt.
struct MiniLyricsTicker: View {
    let track: Track
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @Environment(\.mochyMotion) private var motion
    @State private var lyrics: Lyrics?
    @State private var retimed: Lyrics?
    @State private var searched = false

    var body: some View {
        let key = player.recordingID.map { track.id + "|" + $0 }
        let map = key.flatMap { library.data.lyricCaptionMaps?[$0] }
        let auto = map == nil ? key.flatMap { library.data.lyricCaptionOffsets?[$0] } : nil
        let time = player.position + (library.data.lyricOffsets?[track.id] ?? auto ?? 0)
        let line = activeLine(at: time)
        ZStack(alignment: .leading) {
            if let line {
                Text(line.text).id(line.id)
                    .transition(.asymmetric(insertion: .offset(y: 20).combined(with: .opacity),
                                            removal: .offset(y: -20).combined(with: .opacity)))
            } else if !searched {
                MochyLoadingDots(label: "Finding lyrics")
            } else {
                Text("Lyrics").id(-1).transition(.opacity)
            }
        }
        .lineLimit(1)
        .font(MochyUI.font(14, .semibold))
        .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
        .clipped()
        .animation(motion.animate(.spring(response: 0.34, dampingFraction: 0.82)), value: line?.id)
        .accessibilityHidden(true)
        .task(id: track.id) {
            searched = false
            lyrics = nil
            if let cached = library.data.lyrics[track.id] {
                lyrics = Lyrics(cached)
            } else if let match = await Catalog.lyrics(for: track), !Task.isCancelled {
                if library.data.lyrics[track.id] == nil {
                    library.storeLyrics(match.text, source: match.source, attribution: match.attribution, trackID: track.id)
                }
                if let cached = library.data.lyrics[track.id] { lyrics = Lyrics(cached) }
            }
            if !Task.isCancelled { searched = true }
        }
        .onChange(of: library.data.lyrics[track.id]) { _, value in lyrics = value.map(Lyrics.init) }
        .onChange(of: RetimingInput(raw: lyrics?.raw, map: map), initial: true) { _, value in
            retimed = value.map.flatMap { map in lyrics?.retimed(using: map) }
        }
    }

    private func activeLine(at time: Double) -> LyricLine? {
        guard let lyrics = retimed ?? lyrics else { return nil }
        if let index = lyrics.highlightedIndex(at: time), !lyrics.lines[index].text.isEmpty { return lyrics.lines[index] }
        return nil
    }
}

enum LyricMotionStyle: String, CaseIterable {
    static let key = "lyricMotionStyle"
    static let translationKey = "translatedVideoLyrics"

    case rise = "Style 1"
    case wave = "Style 2"
    case simpleRise = "Boring"
    case plainSweep = "Plain"

    var rises: Bool { self == .rise || self == .simpleRise }
    var glows: Bool { self == .rise || self == .wave }

    func highlighted(_ line: LyricLine, at time: Double, reduced: Bool) -> Text {
        let fullText = line.words.map(\.text).joined()
        let leading = line.text.hasSuffix(fullText) ? String(line.text.dropLast(fullText.count)) : ""
        var styled = Text(leading)
        for word in line.words {
            let span = max(0.09, (word.end ?? word.start + 0.65) - word.start)
            let progress = min(1, max(0, (time - word.start) / span))
            if rises || reduced {
                let rise = reduced ? 0 : 3 * sin(progress * Double.pi * 0.72)
                styled = styled + Text(word.text)
                    .foregroundColor(Color.white.opacity(0.37 + progress * 0.63))
                    .baselineOffset(CGFloat(rise))
            } else {
                let width = Double(max(1, word.text.count))
                for (index, letter) in word.text.enumerated() {
                    let sweep = min(1, max(0, progress * width - Double(index)))
                    let wave = glows ? 2 * sin(sweep * Double.pi) : 0
                    styled = styled + Text(String(letter))
                        .foregroundColor(Color.white.opacity(0.37 + sweep * 0.63))
                        .baselineOffset(CGFloat(wave))
                }
            }
        }
        return styled
    }
}
