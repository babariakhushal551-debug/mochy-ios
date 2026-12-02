import Foundation

enum Source: String, Codable, CaseIterable, Identifiable {
    case local = "Files"
    case youtube = "YouTube Music"
    case monochrome = "Monochrome"
    case saavn = "JioSaavn"
    case link = "Direct link"
    case metadata = "Imported metadata"
    var id: Self { self }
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

struct LibraryData: Codable {
    var tracks: [String: Track] = [:]
    var saved: [String] = []
    var liked: [String] = []
    var playlists: [Playlist] = []
    var history: [Played] = []
    var lyrics: [String: String] = [:]
    var downloads: [String: String] = [:]
    var queue: [String] = []
    var currentIndex: Int? = nil
    var position: Double = 0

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

struct LyricLine: Identifiable, Equatable {
    let id: Int
    let seconds: Double
    let text: String
}

struct Lyrics {
    let raw: String
    let lines: [LyricLine]

    init(_ raw: String) {
        self.raw = raw
        let timestamp = try! NSRegularExpression(pattern: #"\[(\d+):(\d{2}(?:[.:]\d{1,3})?)\]"#)
        let offsetPattern = try! NSRegularExpression(pattern: #"\[offset:([+-]?\d+)\]"#, options: .caseInsensitive)
        var offset = 0.0
        if let match = offsetPattern.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
           let range = Range(match.range(at: 1), in: raw), let milliseconds = Double(raw[range]) {
            offset = milliseconds / 1000
        }
        var entries: [(Double, String)] = []
        for line in raw.components(separatedBy: .newlines) {
            let text = line as NSString
            let matches = timestamp.matches(in: line, range: NSRange(location: 0, length: text.length))
            guard let last = matches.last else { continue }
            let lyric = text.substring(from: NSMaxRange(last.range)).trimmingCharacters(in: .whitespaces)
            for match in matches {
                let minutes = Double(text.substring(with: match.range(at: 1))) ?? 0
                let seconds = Double(text.substring(with: match.range(at: 2)).replacingOccurrences(of: ":", with: ".")) ?? 0
                entries.append((max(0, minutes * 60 + seconds - offset), lyric))
            }
        }
        lines = entries.enumerated().sorted {
            $0.element.0 == $1.element.0 ? $0.offset < $1.offset : $0.element.0 < $1.element.0
        }.enumerated().map { index, entry in
            LyricLine(id: index, seconds: entry.element.0, text: entry.element.1)
        }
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
