import Foundation

extension String {
    var nonEmpty: String? {
        let cleaned = trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }
}

enum Source: String, Codable, CaseIterable, Identifiable {
    case local = "Files"
    case youtube = "YouTube Music"
    case monochrome = "Monochrome"
    case saavn = "JioSaavn"
    case link = "Direct link"
    case metadata = "Imported metadata"
    var id: Self { self }
}

struct PlayableMedia: Sendable {
    let url: URL
    var duration: Double? = nil
    var recordingID: String? = nil
}

enum PlaybackDuration {
    static func valid(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value > 0, value < 1e9 else { return nil }
        return value
    }

    static func close(_ lhs: Double, _ rhs: Double) -> Bool {
        abs(lhs - rhs) <= max(3, min(12, lhs * 0.05))
    }

    static func displayed(catalog: Double?, provider: Double?, item: Double?, local: Bool) -> Double {
        let catalog = valid(catalog)
        let provider = valid(provider)
        let item = valid(item)
        if local { return item ?? catalog ?? 0 }
        // Keep the catalog clock stable even when container timing varies within the same recording.
        return catalog ?? provider ?? item ?? 0
    }

    static func endBoundary(catalog: Double?, provider: Double?, item: Double?, local: Bool) -> Double? {
        guard !local, let item = valid(item), let reference = valid(provider) ?? valid(catalog),
              item > reference, !close(reference, item) else { return nil }
        // With only catalog metadata, override only a near-doubled timeline. That metadata
        // may describe another edition of the recording.
        if valid(provider) == nil && abs(item - reference * 2) > max(2, reference * 0.04) { return nil }
        return reference
    }
}

struct Track: Codable, Hashable, Identifiable {
    let id: String
    let source: Source
    var title: String
    var artist: String
    var album: String? = nil
    var duration: Double? = nil
    var artwork: URL? = nil
    var media: URL? = nil
    var filename: String? = nil
    var artistID: String? = nil
    var isrc: String? = nil

    var subtitle: String {
        [artist.isEmpty ? nil : artist, album].compactMap { $0 }.joined(separator: " · ")
    }

    var webPage: URL? {
        switch source {
        case .youtube:
            var components = URLComponents(string: "https://music.youtube.com/watch")
            components?.queryItems = [.init(name: "v", value: String(id.dropFirst(3)))]
            return components?.url
        case .link: return media
        default: return nil
        }
    }
}

struct Playlist: Codable, Identifiable {
    var id = UUID()
    var name: String
    var tracks: [String] = []
    var imported: Bool? = nil
}

enum CatalogFilter: String, CaseIterable, Identifiable {
    case all = "All", songs = "Songs", albums = "Albums", artists = "Artists", playlists = "Playlists", videos = "Videos"
    var id: Self { self }

    var parameter: String? {
        switch self {
        case .all: return nil
        case .songs: return "EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D"
        case .videos: return "EgWKAQIQAWoKEAkQChAFEAMQBA%3D%3D"
        case .albums: return "EgWKAQIYAWoKEAkQChAFEAMQBA%3D%3D"
        case .artists: return "EgWKAQIgAWoKEAkQChAFEAMQBA%3D%3D"
        case .playlists: return "EgeKAQQoAEABagoQAxAEEAoQCRAF"
        }
    }
}

struct CatalogCollection: Identifiable, Hashable, Codable {
    let id: String
    let title: String
    let detail: String
    let filter: CatalogFilter
    let artwork: URL?
    var params: String? = nil
}

extension CatalogFilter: Codable {}

enum CatalogEntry: Codable, Hashable, Identifiable {
    case track(Track)
    case collection(CatalogCollection)

    var id: String {
        switch self {
        case .track(let track): return track.id
        case .collection(let collection): return collection.id + (collection.params ?? "")
        }
    }
    var title: String {
        switch self {
        case .track(let track): return track.title
        case .collection(let collection): return collection.title
        }
    }
    var detail: String {
        switch self {
        case .track(let track): return track.artist
        case .collection(let collection): return collection.detail
        }
    }
    var artwork: URL? {
        switch self {
        case .track(let track): return track.artwork
        case .collection(let collection): return collection.artwork
        }
    }
    var track: Track? {
        if case .track(let track) = self { return track }
        return nil
    }
}

struct CatalogShelf: Codable, Identifiable {
    let id: Int
    let title: String
    let entries: [CatalogEntry]
}

struct CatalogMood: Identifiable, Codable {
    let collection: CatalogCollection
    let color: UInt32
    var group: String = "Moods & moments"
    var id: String { collection.id + (collection.params ?? "") }
}

struct CatalogPage {
    var sections: [CatalogShelf] = []
    var entries: [CatalogEntry] = []
}

struct Played: Codable, Identifiable {
    var id = UUID()
    let trackID: String
    let date: Date
}

struct ListeningSkip: Codable {
    let trackID: String
    let artist: String
    let date: Date
}

struct RadioCursor: Codable, Equatable {
    let videoID: String
    var playlistID: String?
    var params: String? = nil
    var continuation: String? = nil
}

struct RadioPage {
    var tracks: [Track]
    var cursor: RadioCursor?
}

struct LibraryData: Codable {
    var tracks: [String: Track] = [:]
    var saved: [String] = []
    var liked: [String] = []
    var playlists: [Playlist] = []
    var history: [Played] = []
    var lyrics: [String: String] = [:]
    var lyricSources: [String: String]? = nil
    var lyricOffsets: [String: Double]? = nil
    var lyricCaptionOffsets: [String: Double]? = nil
    var lyricAttributions: [String: Catalog.LyricAttribution]? = nil
    var downloads: [String: String] = [:]
    var queue: [String] = []
    var currentIndex: Int? = nil
    var position: Double = 0
    var stationSeed: String? = nil
    var stationCursor: RadioCursor? = nil
    var skips: [ListeningSkip]? = nil
    var hiddenTracks: Set<String>? = nil
    var listeningSeconds: Double? = nil

    mutating func save(_ track: Track) {
        tracks[track.id] = track
        if !saved.contains(track.id) { saved.insert(track.id, at: 0) }
    }

    mutating func like(_ track: Track) {
        tracks[track.id] = track
        if liked.contains(track.id) { liked.removeAll { $0 == track.id } }
        else { liked.insert(track.id, at: 0) }
    }
}

// The Android HomeRecommender's recent-listening decay, skip window and artist diversity,
// applied to the tracks a Mochy station supplies.
struct ListeningTaste {
    private var likes: Set<String>
    private var artists: [String: Double] = [:]
    private var latestPlay: [String: Double] = [:]
    private var songScores: [String: Double] = [:]
    private var hidden: Set<String>
    private var skipped: Set<String> = []
    private var avoidedArtists: Set<String> = []

    init(_ library: LibraryData, now: Date = Date()) {
        likes = Set(library.liked)
        hidden = library.hiddenTracks ?? []
        for play in library.history.prefix(1200) {
            let age = max(0, now.timeIntervalSince(play.date) / 86_400)
            guard age <= 90 else { continue }
            let weight = exp(-age / 14)
            latestPlay[play.trackID] = min(latestPlay[play.trackID] ?? age, age)
            songScores[play.trackID, default: 0] += weight
            if let track = library.tracks[play.trackID] {
                artists[Self.artist(track.artist), default: 0] += weight
            }
        }
        for id in library.liked.prefix(50) {
            songScores[id, default: 0] += 1.5
            if let track = library.tracks[id] { artists[Self.artist(track.artist), default: 0] += 1.5 }
        }
        var skipsByArtist: [String: Int] = [:]
        for skip in library.skips ?? [] where now.timeIntervalSince(skip.date) < 14 * 86_400 {
            skipped.insert(skip.trackID)
            let artist = Self.artist(skip.artist)
            if !artist.isEmpty { skipsByArtist[artist, default: 0] += 1 }
        }
        avoidedArtists = Set(skipsByArtist.filter { $0.value >= 3 }.keys)
    }

    func seeds(in library: LibraryData, limit: Int = 3) -> [Track] {
        var seen = Set<String>()
        return songScores.sorted {
            $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
        }.compactMap { library.tracks[$0.key] }.filter {
            $0.source == .youtube && allowed($0) && seen.insert(Self.artist($0.artist)).inserted
        }.prefix(limit).map { $0 }
    }

    func station(_ candidates: [Track], after existing: [Track], limit: Int = 25) -> [Track] {
        var seen = Set(existing.map(\.id))
        var recentArtists = existing.suffix(3).map { Self.artist($0.artist) }.filter { !$0.isEmpty }
        var pool = candidates.enumerated().filter { allowed($0.element) && seen.insert($0.element.id).inserted }
        var result: [Track] = []
        while !pool.isEmpty && result.count < limit {
            let best = pool.indices.max {
                score(pool[$0], recent: recentArtists) < score(pool[$1], recent: recentArtists)
            } ?? pool.startIndex
            let chosen = pool.remove(at: best).element
            result.append(chosen)
            let name = Self.artist(chosen.artist)
            if !name.isEmpty { recentArtists.append(name) }
            if recentArtists.count > 3 { recentArtists.removeFirst() }
        }
        return result
    }

    private func allowed(_ track: Track) -> Bool {
        !hidden.contains(track.id) && !skipped.contains(track.id) && !avoidedArtists.contains(Self.artist(track.artist))
    }

    private func score(_ candidate: (offset: Int, element: Track), recent: [String]) -> Double {
        let track = candidate.element
        let name = Self.artist(track.artist)
        let historyBoost = min(artists[name] ?? 0, 6) * 0.12
        let repeatPenalty = max(0, 1 - (latestPlay[track.id] ?? 3) / 3) * 0.8
        let artistPenalty = Double(recent.filter { $0 == name }.count) * 0.66
        return 2 - Double(candidate.offset) * 0.06 + (likes.contains(track.id) ? 0.3 : 0)
            + historyBoost - repeatPenalty - artistPenalty
    }

    private static func artist(_ text: String) -> String {
        String(text.split(separator: ",").first ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

// Port of modules/api/TrackMatcher.kt. Provider results can be different editions of one recording.
enum RecordingMatcher {
    private static let versions = ["remix", "live", "acoustic", "instrumental", "karaoke", "sped up", "slowed",
                                   "nightcore", "demo", "cover", "edit", "mix", "version", "unplugged", "orchestral", "piano"]

    static func core(_ title: String) -> String {
        var value = title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        let patterns = [
            #"[(\[](?:feat|ft|with|prod|from)\.?\s[^)\]]*[)\]]"#,
            #"\s[-–]\s.*\b(?:remaster(?:ed)?|official|video|audio|lyrics?|visuali[sz]er|mv)\b.*$"#,
            #"[(\[][^)\]]*\b(?:remaster(?:ed)?|official|video|audio|lyrics?|visuali[sz]er|mv|explicit|clean)\b[^)\]]*[)\]]"#,
            #"\b(?:feat|ft)\.?\s.*$"#
        ]
        for pattern in patterns {
            value = value.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        return words(value).joined(separator: " ")
    }

    static func score(_ track: Track, _ candidate: Track) -> Double {
        if let first = track.isrc, let second = candidate.isrc, !first.isEmpty,
           first.caseInsensitiveCompare(second) == .orderedSame { return 1 }
        let left = core(track.title)
        let right = core(candidate.title)
        guard !left.isEmpty && !right.isEmpty else { return 0 }
        let leftWords = Set(words(left))
        let rightWords = Set(words(right))
        let similarity = left == right ? 1 : Double(leftWords.intersection(rightWords).count) /
            Double(max(1, leftWords.union(rightWords).count))
        let joinedArtists = Set(words(candidate.artist))
        let artist = track.artist.split(separator: ",")
            .map { Set(words(String($0))) }
            .filter { !$0.isEmpty }
            .map { Double($0.intersection(joinedArtists).count) / Double($0.count) }.max() ?? 0
        guard similarity >= 0.55 && artist >= 0.5 else { return 0 }
        let duration: Double
        if let a = track.duration, let b = candidate.duration {
            duration = max(0, 1 - max(0, abs(a - b) - 2) / 13)
        } else { duration = 0.6 }
        let mismatch = versions.filter { version in
            let pattern = "\\b" + NSRegularExpression.escapedPattern(for: version) + "\\b"
            let left = track.title.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
            let right = candidate.title.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
            return left != right
        }.count
        return max(0, min(1, 0.5 * similarity + 0.3 * artist + 0.2 * duration - 0.25 * Double(mismatch)))
    }

    private static func words(_ value: String) -> [String] {
        value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.union(.nonBaseCharacters).inverted)
            .filter { !$0.isEmpty && $0 != "the" && $0 != "and" }
    }
}

struct LyricLine: Identifiable, Equatable {
    let id: Int
    let seconds: Double
    let text: String
    let words: [LyricWord]
    let voice: String?
    let background: Bool
}

struct LyricWord: Equatable {
    let text: String
    let start: Double
    let end: Double?
}

struct Lyrics {
    let raw: String
    let lines: [LyricLine]
    var timingQuality: Int {
        if lines.contains(where: { !$0.words.isEmpty }) { return 2 }
        return lines.contains(where: { !$0.text.isEmpty }) ? 1 : 0
    }

    private static let lineStamp = try! NSRegularExpression(pattern: #"^\s*(?:\[\d+:\d{2}(?:[.:]\d{1,3})?\])+"#)
    private static let timestamp = try! NSRegularExpression(pattern: #"(\d+):(\d{2}(?:[.:]\d{1,3})?)"#)
    private static let wordStamp = try! NSRegularExpression(pattern: #"<(\d+:\d{2}(?:[.:]\d{1,3})?)>"#)
    private static let offsetPattern = try! NSRegularExpression(pattern: #"\[offset:\s*([+-]?\d+)\]"#, options: .caseInsensitive)

    init(_ raw: String) {
        self.raw = raw
        var offset = 0.0
        if let match = Self.offsetPattern.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
           let range = Range(match.range(at: 1), in: raw), let milliseconds = Double(raw[range]) {
            offset = milliseconds / 1000
        }
        var entries: [LyricLine] = []
        for line in raw.components(separatedBy: .newlines) {
            let text = line as NSString
            guard let prefix = Self.lineStamp.firstMatch(in: line, range: NSRange(location: 0, length: text.length)) else { continue }
            let stamps = Self.timestamp.matches(in: line, range: prefix.range).compactMap {
                Self.seconds(text.substring(with: $0.range))
            }
            guard let first = stamps.first else { continue }
            var body = text.substring(from: NSMaxRange(prefix.range)).trimmingCharacters(in: .whitespaces)
            let background = body.hasPrefix("{bg}")
            if background { body.removeFirst(4) }
            var voice: String?
            if body.hasPrefix("{agent:"), let close = body.firstIndex(of: "}") {
                voice = String(body[body.index(body.startIndex, offsetBy: 7)..<close])
                body = String(body[body.index(after: close)...])
            }
            let enhanced = Self.words(body)
            for stamp in stamps {
                let shift = stamp - first - offset
                let words = enhanced.words.map {
                    LyricWord(text: $0.text, start: max(0, $0.start + shift), end: $0.end.map { max(0, $0 + shift) })
                }
                entries.append(LyricLine(id: entries.count, seconds: max(0, stamp - offset), text: enhanced.text,
                                         words: words, voice: voice, background: background))
            }
        }
        lines = entries.sorted { $0.seconds == $1.seconds ? $0.id < $1.id : $0.seconds < $1.seconds }
            .enumerated().map { index, entry in
                LyricLine(id: index, seconds: entry.seconds, text: entry.text, words: entry.words,
                          voice: entry.voice, background: entry.background)
            }
    }

    private static func words(_ body: String) -> (text: String, words: [LyricWord]) {
        let ns = body as NSString
        let matches = wordStamp.matches(in: body, range: NSRange(location: 0, length: ns.length))
        guard let first = matches.first else { return (body, []) }
        let prefix = ns.substring(to: first.range.location)
        let words = matches.enumerated().compactMap { index, stamp -> LyricWord? in
            let next = matches.indices.contains(index + 1) ? matches[index + 1] : nil
            let start = NSMaxRange(stamp.range)
            let text = ns.substring(with: NSRange(location: start, length: (next?.range.location ?? ns.length) - start))
            guard !text.isEmpty, let time = seconds(ns.substring(with: stamp.range(at: 1))) else { return nil }
            let end = next.flatMap { seconds(ns.substring(with: $0.range(at: 1))) }
            return LyricWord(text: text, start: time, end: end)
        }
        return (prefix + words.map(\.text).joined(), words)
    }

    private static func seconds(_ stamp: String) -> Double? {
        let pieces = stamp.split(separator: ":", maxSplits: 1)
        guard pieces.count == 2, let minutes = Double(pieces[0]),
              let seconds = Double(pieces[1].replacingOccurrences(of: ":", with: ".")) else { return nil }
        return minutes * 60 + seconds
    }

    static func stamp(milliseconds: Int, word: Bool = false) -> String {
        let value = min(86_400_000, max(0, milliseconds))
        let time = String(format: "%02d:%02d.%03d", value / 60000, value / 1000 % 60, value % 1000)
        return word ? "<\(time)>" : "[\(time)]"
    }

    func activeIndex(at position: Double) -> Int? {
        var first = 0
        var last = lines.count
        while first < last {
            let middle = (first + last) / 2
            if lines[middle].seconds <= position { first = middle + 1 }
            else { last = middle }
        }
        return first > 0 ? first - 1 : nil
    }

    func highlightedIndex(at position: Double) -> Int? {
        guard let last = lines.last, position < (last.words.last?.end ?? last.seconds + 5) else { return nil }
        return activeIndex(at: position + 0.3)
    }
}

// The constant-offset case of Android's CaptionAligner.kt. It only applies a shift
// when independent, ordered lyric lines agree on that shift.
enum CaptionTiming {
    struct Cue: Sendable { let time: Double; let text: String }

    static func offset(lyrics: Lyrics, cues: [Cue]) -> Double? {
        let lines = lyrics.lines.prefix(240).filter { !$0.background && !$0.text.isEmpty }
        guard lines.count >= 4 else { return nil }
        let fragments = cues.prefix(5_000).compactMap { cue -> (Double, String)? in
            guard cue.time.isFinite, (0...86_400).contains(cue.time),
                  !cue.text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("[") else { return nil }
            let text = normalize(cue.text)
            return text.isEmpty ? nil : (cue.time, text)
        }
        var text = ""
        var times: [Double] = []
        for (time, fragment) in fragments {
            text += fragment
            times.append(contentsOf: repeatElement(time, count: fragment.utf16.count))
        }
        let words = text as NSString
        guard words.length > 0 else { return nil }
        var offsets: [(line: Int, seconds: Double)] = []
        for line in lines {
            let phrase = normalize(line.text)
            guard phrase.count >= 9, phrase.utf16.count <= words.length else { continue }
            var start = 0
            while start < words.length {
                let found = words.range(of: phrase, options: .literal,
                                        range: NSRange(location: start, length: words.length - start))
                guard found.location != NSNotFound else { break }
                let offset = line.seconds - times[found.location]
                if abs(offset) <= 30 { offsets.append((line.id, offset)) }
                start = NSMaxRange(found)
            }
        }
        guard !offsets.isEmpty else { return nil }
        let sorted = offsets.sorted { $0.seconds < $1.seconds }
        var best: [(line: Int, seconds: Double)] = []
        var lower = 0
        for upper in sorted.indices {
            while sorted[upper].seconds - sorted[lower].seconds > 1.35 { lower += 1 }
            if upper - lower + 1 > best.count { best = Array(sorted[lower...upper]) }
        }
        let distinct = Set(best.map(\.line))
        guard distinct.count >= max(4, Int(Double(lines.count) * 0.18)),
              best.count <= distinct.count * 2,
              let first = distinct.min(), let last = distinct.max(),
              lyrics.lines[last].seconds - lyrics.lines[first].seconds >= 10 else { return nil }
        let median = best[best.count / 2].seconds
        let rival = sorted.filter { abs($0.seconds - median) > 1.5 }
        let competing = rival.contains { anchor in
            Set(rival.filter { abs($0.seconds - anchor.seconds) <= 0.67 }.map(\.line)).count >= distinct.count
        }
        return competing ? nil : (median * 100).rounded() / 100
    }

    private static func normalize(_ input: String) -> String {
        let normalized = input.precomposedStringWithCompatibilityMapping
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return String(normalized.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }
}

// Timed paragraphs and spans used by the Android Better Lyrics and Unison providers.
final class TTMLLyrics: NSObject, XMLParserDelegate {
    private struct Word {
        let start: Int
        let end: Int?
        let depth: Int
        var text = ""
    }
    private struct Line {
        let start: Int
        let voice: String?
        var plain = ""
        var encoded = ""
    }
    private var lines: [String] = []
    private var line: Line?
    private var word: Word?
    private var depth = 0
    private var inBody = false

    static func convert(_ xml: String) -> String? {
        guard xml.utf8.count <= 2_000_000 else { return nil }
        let delegate = TTMLLyrics()
        let parser = XMLParser(data: Data(xml.utf8))
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        guard parser.parse() else { return nil }
        return delegate.lines.joined(separator: "\n").nonEmpty
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        depth += 1
        if elementName == "body" { inBody = true }
        guard inBody else { return }
        if elementName == "p", let start = Self.milliseconds(attributes["begin"]) {
            let voice = attributes.first { $0.key.hasSuffix(":agent") }?.value
            line = Line(start: start, voice: voice)
        }
        if elementName == "span", word == nil, line != nil, let start = Self.milliseconds(attributes["begin"]) {
            word = Word(start: start, end: Self.milliseconds(attributes["end"]), depth: depth)
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard line != nil else { return }
        line?.plain += string
        if word != nil { word?.text += string }
        else if string.allSatisfy(\.isWhitespace), line?.encoded.isEmpty == false { line?.encoded += " " }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        if let word, word.depth == depth {
            if !word.text.isEmpty {
                line?.encoded += Lyrics.stamp(milliseconds: word.start, word: true) + word.text
                if let end = word.end, end > word.start { line?.encoded += Lyrics.stamp(milliseconds: end, word: true) }
            }
            self.word = nil
        }
        if elementName == "p", let line {
            let encodedText = line.encoded.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            let comparable: (String) -> String = { $0.filter { !$0.isWhitespace } }
            let text = !encodedText.isEmpty && comparable(encodedText) == comparable(line.plain)
                ? line.encoded : line.plain.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                let agent = line.voice.map { "{agent:\($0.replacingOccurrences(of: "}", with: ""))}" } ?? ""
                lines.append(Lyrics.stamp(milliseconds: line.start) + agent + text)
            }
            self.line = nil
        }
        if elementName == "body" { inBody = false }
        depth -= 1
    }

    private static func milliseconds(_ raw: String?) -> Int? {
        guard let raw else { return nil }
        let value: Double
        if raw.hasSuffix("ms"), let ms = Double(raw.dropLast(2)) { value = ms }
        else if raw.hasSuffix("s"), let seconds = Double(raw.dropLast()) { value = seconds * 1000 }
        else {
            let parts = raw.split(separator: ":")
            let numbers = parts.compactMap { Double($0) }
            guard parts.count == numbers.count, (2...3).contains(parts.count) else { return nil }
            value = numbers.reduce(0.0) { $0 * 60 + $1 } * 1000
        }
        guard (0...86_400_000).contains(value) else { return nil }
        return Int(value.rounded())
    }
}

// The Android thumbnail resize rules request the original provider's larger rendition.
enum ArtworkRenditions {
    static func candidates(_ original: URL, pixels: Int) -> [URL] {
        guard pixels >= 240, let host = original.host?.lowercased(),
              var parts = URLComponents(url: original, resolvingAgainstBaseURL: false) else { return [original] }
        let path = parts.percentEncodedPath
        if host == "i.ytimg.com" {
            let upgraded = pixels >= 900 ? "maxresdefault.jpg" : "hqdefault.jpg"
            parts.percentEncodedPath = path.replacingOccurrences(
                of: #"/(?:default|mqdefault|hqdefault|sddefault|maxresdefault)\.jpg$"#,
                with: "/" + upgraded, options: .regularExpression)
        } else if host.range(of: #"^lh\d+\.googleusercontent\.com$"#, options: .regularExpression) != nil
                    || (host.hasSuffix(".googleusercontent.com") && path.contains("=w")) {
            let key = path.replacingOccurrences(of: #"=(?:w\d+|s\d+)[^/]*$"#, with: "", options: .regularExpression)
            parts.percentEncodedPath = "\(key)=w\(pixels)-h\(pixels)-p-l90-rj"
        } else if host == "yt3.ggpht.com" {
            let key = path.replacingOccurrences(of: #"=(?:w\d+|s\d+)[^/]*$"#, with: "", options: .regularExpression)
            parts.percentEncodedPath = "\(key)=s\(pixels)"
        } else { return [original] }
        guard let candidate = parts.url, candidate != original else { return [original] }
        return [candidate, original]
    }
}

func secureURL(_ url: URL?) -> URL? {
    guard let url, url.scheme?.lowercased() == "https", url.host?.isEmpty == false,
          url.user == nil, url.password == nil else { return nil }
    return url
}

func youtubeID(_ value: String) -> String? {
    let raw = value.trimmingCharacters(in: .whitespacesAndNewlines)
    var candidate = raw
    if let url = URLComponents(string: raw), let host = url.host?.lowercased() {
        let parts = url.path.split(separator: "/")
        if host == "youtu.be" { candidate = parts.first.map(String.init) ?? "" }
        else if host == "youtube.com" || host.hasSuffix(".youtube.com") {
            if let id = url.queryItems?.first(where: { $0.name == "v" })?.value { candidate = id }
            else if parts.count == 2, ["shorts", "embed", "live"].contains(String(parts[0])) {
                candidate = String(parts[1])
            } else { return nil }
        } else { return nil }
    }
    return candidate.range(of: #"^[a-zA-Z0-9_-]{11}$"#, options: .regularExpression) != nil ? candidate : nil
}
