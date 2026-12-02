// Native adaptations of Mochy's InnerTube, Monochrome, JioSaavn and LRCLIB integrations.
import CommonCrypto
import Foundation

enum MusicError: LocalizedError {
    case badResponse(Int)
    case invalidData
    case noStream
    case missingFile
    case notDownloadable
    case invalidURL

    var errorDescription: String? {
        switch self {
        case .badResponse(let status): return "The service responded with HTTP \(status)."
        case .invalidData: return "The service returned a response Mochy couldn't read."
        case .noStream: return "No playable audio came back for this track. Try another source or open the original link."
        case .missingFile: return "This audio file is missing. Import it again from Files."
        case .notDownloadable: return "This provider only offered a streaming URL for this track."
        case .invalidURL: return "Enter a YouTube track link or a direct HTTPS audio URL."
        }
    }
}

enum Catalog {
    private static let monochrome = URL(string: "https://tracks.monochrome.st")!
    private static let music = URL(string: "https://music.youtube.com")!
    private static let youtube = URL(string: "https://www.youtube.com")!
    private static let saavn = URL(string: "https://www.jiosaavn.com/api.php")!
    private static let lrc = URL(string: "https://lrclib.net/api")!
    private static let desktopAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36"
    private static let session: URLSession = {
        let options = URLSessionConfiguration.ephemeral
        options.timeoutIntervalForRequest = 15
        options.timeoutIntervalForResource = 25
        return URLSession(configuration: options)
    }()

    private static func json(_ request: URLRequest) async throws -> [String: Any] {
        let (body, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw MusicError.badResponse(http.statusCode)
        }
        guard let root = try JSONSerialization.jsonObject(with: body) as? [String: Any] else { throw MusicError.invalidData }
        return root
    }

    private static func url(_ base: URL, _ items: [URLQueryItem]) -> URL {
        var components = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        components.queryItems = items
        return components.url!
    }

    private static func innerTube(
        _ base: URL, endpoint: String, client: String, version: String, id: String,
        agent: String, platform: [String: String] = [:], body: [String: Any]
    ) async throws -> [String: Any] {
        let endpoint = base.appending(path: "youtubei/v1/\(endpoint)")
        var request = URLRequest(url: url(endpoint, [.init(name: "prettyPrint", value: "false")]))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(agent, forHTTPHeaderField: "User-Agent")
        request.setValue(client == "IOS" ? "2" : "1", forHTTPHeaderField: "X-Goog-Api-Format-Version")
        if client == "WEB_REMIX" {
            request.setValue(base.absoluteString, forHTTPHeaderField: "Origin")
            request.setValue(base.absoluteString + "/", forHTTPHeaderField: "Referer")
        }
        request.setValue(id, forHTTPHeaderField: "X-Youtube-Client-Name")
        request.setValue(version, forHTTPHeaderField: "X-Youtube-Client-Version")
        var fields = body
        var context = ["clientName": client, "clientVersion": version,
                       "hl": Locale.current.language.languageCode?.identifier ?? "en",
                       "gl": Locale.current.region?.identifier ?? "US"]
        for (key, value) in platform { context[key] = value }
        fields["context"] = ["client": context]
        request.httpBody = try JSONSerialization.data(withJSONObject: fields)
        return try await json(request)
    }

    static func search(_ query: String, source: Source, filter: CatalogFilter = .songs) async throws -> [Track] {
        switch source {
        case .youtube:
            let root = try await musicRequest("search", body: ["query": query, "params": filter.parameter])
            return youtubeTracks(root)
        case .monochrome:
            var request = URLRequest(url: url(monochrome.appending(path: "search/tracks"),
                [.init(name: "q", value: query), .init(name: "limit", value: "24")]))
            request.setValue(desktopAgent, forHTTPHeaderField: "User-Agent")
            return monochromeTracks(try await json(request))
        case .saavn:
            let fields = ["__call": "search.getResults", "_format": "json", "_marker": "0",
                          "api_version": "4", "ctx": "android", "p": "1", "n": "24", "q": query]
            var request = URLRequest(url: url(saavn, fields.sorted { $0.key < $1.key }
                .map { URLQueryItem(name: $0.key, value: $0.value) }))
            request.setValue(desktopAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            return saavnTracks(try await json(request))
        default: return []
        }
    }

    private static func musicRequest(_ endpoint: String, body: [String: Any]) async throws -> [String: Any] {
        try await innerTube(music, endpoint: endpoint, client: "WEB_REMIX", version: "1.20260707.12.00",
                            id: "67", agent: desktopAgent, body: body)
    }

    static func collections(_ query: String, filter: CatalogFilter) async throws -> [CatalogCollection] {
        let root = try await musicRequest("search", body: ["query": query, "params": filter.parameter])
        return youtubeCollections(root, filter: filter)
    }

    static func browse(_ collection: CatalogCollection) async throws -> [Track] {
        let root = try await musicRequest("browse", body: ["browseId": collection.id])
        return youtubeTracks(root).map { track in
            var track = track
            if collection.filter == .albums {
                track.album = collection.title
                track.artwork = track.artwork ?? collection.artwork
            }
            return track
        }
    }

    static func monochromeTracks(_ root: [String: Any]) -> [Track] {
        (root["tracks"] as? [[String: Any]] ?? []).compactMap { item in
            guard item["playable"] as? Bool != false,
                  let id = string(item["trackId"] ?? item["id"]), id.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let title = item["title"] as? String else { return nil }
            let duration = string(item["duration"]).flatMap(Double.init)
            return Track(id: "mono:\(id)", source: .monochrome, title: title,
                         artist: (item["artistNames"] as? [String] ?? []).joined(separator: ", "),
                         album: (item["albumTitle"] ?? item["releaseTitle"]) as? String,
                         duration: duration.map { $0 > 10_000 ? $0 / 1000 : $0 },
                         artwork: secureURL((item["artwork"] as? String).flatMap(URL.init(string:))),
                         media: monochrome.appending(path: "track/\(id)"))
        }
    }

    static func saavnTracks(_ root: [String: Any]) -> [Track] {
        (root["results"] as? [[String: Any]] ?? []).compactMap { item in
            guard let id = item["id"] as? String, let title = item["title"] as? String,
                  let details = item["more_info"] as? [String: Any],
                  let encrypted = details["encrypted_media_url"] as? String,
                  let media = saavnURL(encrypted) else { return nil }
            let artists = (details["artistMap"] as? [String: Any])?["primary_artists"] as? [[String: Any]] ?? []
            return Track(id: "saavn:\(id)", source: .saavn, title: unescape(title),
                         artist: artists.compactMap { ($0["name"] as? String).map(unescape) }.joined(separator: ", "),
                         album: (details["album"] as? String).map(unescape),
                         duration: string(details["duration"]).flatMap(Double.init),
                         artwork: secureURL((item["image"] as? String).flatMap(URL.init(string:))),
                         media: media)
        }
    }

    private static func saavnURL(_ value: String) -> URL? {
        guard let input = Data(base64Encoded: value, options: .ignoreUnknownCharacters), !input.isEmpty else { return nil }
        // Public wire-format constant from the upstream JioSaavn module. It is shared by all clients.
        let key = Data("38346591".utf8)
        var output = Data(count: input.count + kCCBlockSizeDES)
        let capacity = output.count
        var length = 0
        let status = output.withUnsafeMutableBytes { out in
            input.withUnsafeBytes { source in
                key.withUnsafeBytes { keyBytes in
                    CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmDES),
                            CCOptions(kCCOptionECBMode | kCCOptionPKCS7Padding), keyBytes.baseAddress, key.count,
                            nil, source.baseAddress, input.count, out.baseAddress, capacity, &length)
                }
            }
        }
        guard status == kCCSuccess, let decoded = String(data: output.prefix(length), encoding: .utf8),
              var parts = URLComponents(string: decoded.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = parts.host?.lowercased(), host == "saavncdn.com" || host.hasSuffix(".saavncdn.com") else { return nil }
        parts.scheme = "https"
        return secureURL(parts.url)
    }

    static func youtubeTracks(_ root: [String: Any]) -> [Track] {
        var seen = Set<String>()
        return youtubeItems(root).compactMap(youtubeTrack).filter { seen.insert($0.id).inserted }
    }

    static func youtubeCollections(_ root: [String: Any], filter: CatalogFilter) -> [CatalogCollection] {
        var seen = Set<String>()
        return youtubeItems(root).compactMap { item in
            let columns = item["flexColumns"] as? [[String: Any]] ?? []
            let cardTitle = (item["title"] as? [String: Any])?["runs"] as? [[String: Any]]
            let title = columns.first.map(runs) ?? cardTitle ?? []
            let navigation = (item["navigationEndpoint"] ?? title.first?["navigationEndpoint"]) as? [String: Any]
            let browse = navigation?["browseEndpoint"] as? [String: Any]
            guard let id = browse?["browseId"] as? String, !id.isEmpty, seen.insert(id).inserted else { return nil }
            let label = title.compactMap { $0["text"] as? String }.joined()
            guard !label.isEmpty else { return nil }
            let shade = columns.dropFirst().flatMap(runs)
            let subtitle = shade.isEmpty ? (item["subtitle"] as? [String: Any])?["runs"] as? [[String: Any]] ?? [] : shade
            return CatalogCollection(id: id, title: label, detail: subtitle.compactMap { $0["text"] as? String }.joined(),
                                     filter: filter, artwork: artwork(item))
        }
    }

    private static func youtubeItems(_ root: [String: Any]) -> [[String: Any]] {
        var items: [[String: Any]] = []
        func walk(_ node: Any) {
            if let dictionary = node as? [String: Any] {
                if let entry = (dictionary["musicResponsiveListItemRenderer"] ?? dictionary["musicTwoRowItemRenderer"]) as? [String: Any] {
                    items.append(entry)
                    return
                }
                for key in dictionary.keys.sorted() where key != "menu" {
                    if let value = dictionary[key] { walk(value) }
                }
            } else if let list = node as? [Any] {
                for item in list { walk(item) }
            }
        }
        walk(root["contents"] ?? root)
        return items
    }

    private static func runs(_ column: [String: Any]) -> [[String: Any]] {
        let renderer = (column["musicResponsiveListItemFlexColumnRenderer"]
                        ?? column["musicResponsiveListItemFixedColumnRenderer"]) as? [String: Any]
        return (renderer?["text"] as? [String: Any])?["runs"] as? [[String: Any]] ?? []
    }

    private static func artwork(_ item: [String: Any]) -> URL? {
        let container = (item["thumbnail"] ?? item["thumbnailRenderer"]) as? [String: Any]
        let renderer = container?["musicThumbnailRenderer"] as? [String: Any]
        let thumbnails = (renderer?["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
        return secureURL((thumbnails?.last?["url"] as? String).flatMap(URL.init(string:)))
    }

    private static func youtubeTrack(_ item: [String: Any]) -> Track? {
        let columns = item["flexColumns"] as? [[String: Any]] ?? []
        let cardTitle = (item["title"] as? [String: Any])?["runs"] as? [[String: Any]]
        let titleRuns = columns.first.map(runs) ?? cardTitle ?? []
        let title = titleRuns.compactMap { $0["text"] as? String }.joined()
        let titleNav = titleRuns.first?["navigationEndpoint"] as? [String: Any]
        let watch = titleNav?["watchEndpoint"] as? [String: Any]
        let playlist = item["playlistItemData"] as? [String: Any]
        let navigation = (item["navigationEndpoint"] as? [String: Any])?["watchEndpoint"] as? [String: Any]
        guard let rawID = (playlist?["videoId"] ?? watch?["videoId"] ?? navigation?["videoId"]) as? String,
              let id = youtubeID(rawID), !title.isEmpty else { return nil }
        let second = columns.dropFirst().flatMap(runs)
        let details = second.isEmpty ? (item["subtitle"] as? [String: Any])?["runs"] as? [[String: Any]] ?? [] : second
        func detail(_ prefix: String) -> [String] {
            details.compactMap { run in
                let endpoint = run["navigationEndpoint"] as? [String: Any]
                let browse = endpoint?["browseEndpoint"] as? [String: Any]
                guard (browse?["browseId"] as? String)?.hasPrefix(prefix) == true else { return nil }
                return run["text"] as? String
            }
        }
        let artists = detail("UC")
        let artist = artists.isEmpty ? details.first?["text"] as? String ?? "" : artists.joined(separator: ", ")
        let timeRuns = (item["fixedColumns"] as? [[String: Any]] ?? []).flatMap(runs) + details
        let time = timeRuns.compactMap { $0["text"] as? String }.compactMap(duration).last
        return Track(id: "yt:\(id)", source: .youtube, title: title, artist: artist,
                     album: detail("MPRE").first, duration: time, artwork: artwork(item))
    }

    static func stream(for track: Track) async throws -> URL {
        if let media = secureURL(track.media) { return media }
        if track.source == .metadata {
            var hadResponse = false
            for source in [Source.youtube, .monochrome, .saavn] {
                try Task.checkCancellation()
                let items: [Track]
                do { items = try await search("\(track.title) \(track.artist)", source: source) }
                catch { continue }
                hadResponse = true
                if let match = items.first(where: { sameRecording($0, track) }), let media = try? await stream(for: match) {
                    return media
                }
            }
            if !hadResponse { throw URLError(.cannotConnectToHost) }
            throw MusicError.noStream
        }
        guard track.source == .youtube, let id = youtubeID(String(track.id.dropFirst(3))) else { throw MusicError.noStream }
        let response = try await innerTube(
            youtube, endpoint: "player", client: "IOS", version: "21.03.1", id: "5",
            agent: "com.google.ios.youtube/21.03.1 (iPhone16,2; U; CPU iOS 18_2 like Mac OS X;)",
            platform: ["deviceMake": "Apple", "deviceModel": "iPhone16,2", "osName": "iPhone", "osVersion": "18.2.22C152"],
            body: ["videoId": id, "contentCheckOk": true, "racyCheckOk": true]
        )
        guard let stream = response["streamingData"] as? [String: Any] else { throw MusicError.noStream }
        let formats = (stream["adaptiveFormats"] as? [[String: Any]] ?? []).filter {
            ($0["mimeType"] as? String)?.hasPrefix("audio/mp4") == true
        }.sorted { ($0["bitrate"] as? Int ?? 0) > ($1["bitrate"] as? Int ?? 0) }
        if let url = formats.compactMap(streamURL).first { return url }
        if let m3u = stream["hlsManifestUrl"] as? String, let media = secureURL(URL(string: m3u)) { return media }
        if let url = (stream["formats"] as? [[String: Any]] ?? []).compactMap(streamURL).first { return url }
        throw MusicError.noStream
    }

    static func lyrics(for track: Track) async throws -> String? {
        guard !track.artist.isEmpty else { return nil }
        var fields = [URLQueryItem(name: "track_name", value: track.title),
                      URLQueryItem(name: "artist_name", value: track.artist)]
        if let album = track.album { fields.append(.init(name: "album_name", value: album)) }
        if let duration = track.duration, duration.isFinite && duration > 0 && duration < 1e9 {
            fields.append(.init(name: "duration", value: String(Int(duration.rounded()))))
        }
        var request = URLRequest(url: url(lrc.appending(path: "get"), fields))
        request.setValue("Mochy iOS (+https://github.com/realidkroo/mochy-music)", forHTTPHeaderField: "User-Agent")
        do {
            let value = try await json(request)
            return value["syncedLyrics"] as? String ?? value["plainLyrics"] as? String
        } catch MusicError.badResponse(404) {
            return nil
        }
    }

    private static func sameRecording(_ candidate: Track, _ target: Track) -> Bool {
        func normalize(_ value: String) -> String {
            value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
        }
        guard normalize(candidate.title) == normalize(target.title),
              let artist = target.artist.split(separator: ",").first else { return false }
        let match = normalize(String(artist))
        guard !match.isEmpty, (" " + normalize(candidate.artist) + " ").contains(" " + match + " ") else { return false }
        if let left = candidate.duration, let right = target.duration, abs(left - right) > 8 { return false }
        return true
    }

    private static func streamURL(_ item: [String: Any]) -> URL? {
        secureURL((item["url"] as? String).flatMap(URL.init(string:)))
    }

    private static func duration(_ text: String) -> Double? {
        guard text.range(of: #"^\d{1,3}(:\d{2}){1,2}$"#, options: .regularExpression) != nil else { return nil }
        return text.split(separator: ":").compactMap { Double($0) }.reduce(0) { $0 * 60 + $1 }
    }

    private static func string(_ object: Any?) -> String? {
        (object as? String) ?? (object as? NSNumber)?.stringValue
    }

    private static func unescape(_ input: String) -> String {
        input.replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&#039;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'").replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&amp;", with: "&")
    }
}
