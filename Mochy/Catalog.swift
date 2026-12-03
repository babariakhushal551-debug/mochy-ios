// Native adaptations of Mochy's InnerTube, Monochrome, JioSaavn and LRCLIB integrations.
import CommonCrypto
import Foundation
import NaturalLanguage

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
        case .noStream: return "This recording is unavailable right now. Try again or play another track."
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
    private static let lyricsPlus = URL(string: "https://lyricsplus.prjktla.my.id/v2/lyrics/get")!
    private static let lyricsPlusMirror = URL(string: "https://lyricsplus.binimum.org/v2/lyrics/get")!
    private static let simpMusic = URL(string: "https://api-lyrics.simpmusic.org/v1")!
    private static let betterLyrics = URL(string: "https://lyrics-api.boidu.dev/getLyrics")!
    private static let unison = URL(string: "https://unison.betterlyrics.org")!
    private static let desktopAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36"
    private static let visionVisitor = VisitorSession()
    private static let lyricRequests = LyricRequests()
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
        agent: String, platform: [String: String] = [:], visitor: String? = nil, body: [String: Any]
    ) async throws -> [String: Any] {
        let endpoint = base.appending(path: "youtubei/v1/\(endpoint)")
        var request = URLRequest(url: url(endpoint, [.init(name: "prettyPrint", value: "false")]))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(agent, forHTTPHeaderField: "User-Agent")
        request.setValue(client == "WEB_REMIX" ? "1" : "2", forHTTPHeaderField: "X-Goog-Api-Format-Version")
        if client == "WEB_REMIX" {
            request.setValue(base.absoluteString, forHTTPHeaderField: "Origin")
            request.setValue(base.absoluteString + "/", forHTTPHeaderField: "Referer")
        }
        request.setValue(id, forHTTPHeaderField: "X-Youtube-Client-Name")
        request.setValue(version, forHTTPHeaderField: "X-Youtube-Client-Version")
        if let visitor { request.setValue(visitor, forHTTPHeaderField: "X-Goog-Visitor-Id") }
        var fields = body
        var context = ["clientName": client, "clientVersion": version,
                       "hl": Locale.current.language.languageCode?.identifier ?? "en",
                       "gl": Locale.current.region?.identifier ?? "US"]
        for (key, value) in platform { context[key] = value }
        var clientContext: [String: Any] = context
        if client == "VISIONOS" { clientContext["utcOffsetMinutes"] = 0 }
        clientContext["visitorData"] = visitor
        fields["context"] = ["client": clientContext]
        request.httpBody = try JSONSerialization.data(withJSONObject: fields)
        return try await json(request)
    }

    static func search(_ query: String, source: Source, filter: CatalogFilter = .songs) async throws -> [Track] {
        switch source {
        case .youtube:
            let root = try await searchResponse(query, filter: filter)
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

    struct SearchSuggestions {
        var queries: [String] = []
        var recommendations: [CatalogEntry] = []
    }

    static func suggestions(for input: String) async throws -> SearchSuggestions {
        let result = try await musicRequest("music/get_search_suggestions", body: ["input": input])
        return parseSuggestions(result)
    }

    static func parseSuggestions(_ root: [String: Any]) -> SearchSuggestions {
        var seen = Set<String>()
        let queries = renderers(root, keys: ["searchSuggestionRenderer"])
            .map { displayText($0["suggestion"]) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
        return SearchSuggestions(queries: queries, recommendations: youtubeEntries(root))
    }

    private static func searchResponse(_ query: String, filter: CatalogFilter) async throws -> [String: Any] {
        var body = ["query": query]
        body["params"] = filter.parameter
        return try await musicRequest("search", body: body)
    }

    static func find(_ query: String, filter: CatalogFilter) async throws -> [CatalogEntry] {
        let root: [String: Any]
        do { root = try await searchResponse(query, filter: filter) }
        catch {
            try Task.checkCancellation()
            if filter == .all || filter == .songs {
                let tracks = try await search(query, source: .saavn)
                return tracks.map(CatalogEntry.track)
            }
            throw error
        }
        let entries = youtubeEntries(root, filter: filter)
        if entries.isEmpty && filter == .all {
            return youtubeTracks(try await searchResponse(query, filter: .songs)).map(CatalogEntry.track)
        }
        return entries
    }

    static func discovery(explore: Bool) async throws -> [CatalogShelf] {
        let id = explore ? "FEmusic_explore" : "FEmusic_home"
        let root = try await musicRequest("browse", body: ["browseId": id])
        return youtubeShelves(root)
    }

    static func moods() async throws -> [CatalogMood] {
        let root = try await musicRequest("browse", body: ["browseId": "FEmusic_moods_and_genres"])
        return youtubeMoods(root)
    }

    static func browsePage(_ collection: CatalogCollection) async throws -> CatalogPage {
        var body = ["browseId": collection.id]
        body["params"] = collection.params
        let root = try await musicRequest("browse", body: body)
        let sections = youtubeShelves(root)
        let entries = youtubeEntries(root).map { entry in
            guard case .track(var track) = entry, collection.filter == .albums else { return entry }
            track.album = collection.title
            track.artwork = track.artwork ?? collection.artwork
            return CatalogEntry.track(track)
        }
        return CatalogPage(sections: sections, entries: entries)
    }

    static func radio(_ track: Track) async throws -> [Track] {
        try await station(track).tracks
    }

    // Adapted from Mochy's Android YouTubeQueue and InnerTube next-page handling.
    static func station(_ track: Track, cursor: RadioCursor? = nil) async throws -> RadioPage {
        if let cursor {
            let response = try await nextResponse(cursor)
            return radioPage(response, for: cursor)
        }
        guard track.source == .youtube, let id = youtubeID(String(track.id.dropFirst(3))) else {
            guard !track.artist.isEmpty else { return RadioPage(tracks: []) }
            if let artist = try await youtubeArtist(for: track) {
                return RadioPage(tracks: try await browsePage(artist).entries.compactMap(\.track).filter { $0.id != track.id })
            }
            return RadioPage(tracks: [])
        }
        let initial = RadioCursor(videoID: id, playlistID: "RDAMVM" + id)
        for endpoint in [initial, RadioCursor(videoID: id, playlistID: nil)] {
            try Task.checkCancellation()
            guard let response = try? await nextResponse(endpoint) else { continue }
            var page = radioPage(response, for: endpoint)
            if let automix = automixCursor(response, seed: id),
               let mix = try? await nextResponse(automix) {
                let mixed = radioPage(mix, for: automix)
                if mixed.tracks.count > page.tracks.count { page = mixed }
            }
            if !page.tracks.isEmpty { return page }
            if let related = try? await relatedTracks(response), !related.isEmpty {
                return RadioPage(tracks: related.filter { $0.id != track.id })
            }
        }
        if let artist = try await youtubeArtist(for: track) {
            return RadioPage(tracks: try await browsePage(artist).entries.compactMap(\.track).filter { $0.id != track.id })
        }
        return RadioPage(tracks: [])
    }

    static func related(to track: Track) async throws -> [Track] {
        if track.source == .youtube, let id = youtubeID(String(track.id.dropFirst(3))),
           let response = try? await nextResponse(RadioCursor(videoID: id, playlistID: nil)),
           let tracks = try? await relatedTracks(response), !tracks.isEmpty {
            return tracks.filter { $0.id != track.id }
        }
        return try await radio(track)
    }

    private static func youtubeArtist(for track: Track) async throws -> CatalogCollection? {
        if let id = track.artistID {
            return CatalogCollection(id: id, title: track.artist, detail: "", filter: .artists, artwork: nil)
        }
        guard let first = track.artist.split(separator: ",").first else { return nil }
        let name = String(first).trimmingCharacters(in: .whitespacesAndNewlines)
        let entries = try await find(name, filter: .artists)
        return entries.compactMap { entry -> CatalogCollection? in
            if case .collection(let collection) = entry,
               collection.title.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame {
                return collection
            }
            return nil
        }.first
    }

    private static func nextResponse(_ cursor: RadioCursor) async throws -> [String: Any] {
        var body: [String: Any] = ["videoId": cursor.videoID, "isAudioOnly": true]
        body["playlistId"] = cursor.playlistID
        body["params"] = cursor.params
        body["continuation"] = cursor.continuation
        return try await musicRequest("next", body: body)
    }

    private static func relatedTracks(_ response: [String: Any]) async throws -> [Track] {
        let endpoints = renderers(response, keys: ["tabRenderer"])
            .compactMap { ($0["endpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any] }
        guard let endpoint = endpoints.first(where: { ($0["browseId"] as? String)?.hasPrefix("MPTR") == true }),
              let id = endpoint["browseId"] as? String else { return [] }
        var body = ["browseId": id]
        body["params"] = endpoint["params"] as? String
        return youtubeTracks(try await musicRequest("browse", body: body))
    }

    private static func automixCursor(_ response: [String: Any], seed: String) -> RadioCursor? {
        guard let mix = renderers(response, keys: ["automixPlaylistVideoRenderer"]).first,
              let action = mix["navigationEndpoint"] as? [String: Any],
              let endpoint = action["watchPlaylistEndpoint"] as? [String: Any],
              let id = endpoint["playlistId"] as? String else { return nil }
        return RadioCursor(videoID: seed, playlistID: id, params: endpoint["params"] as? String)
    }

    static func radioPage(_ root: [String: Any], for original: RadioCursor) -> RadioPage {
        let panel = renderers(root, keys: ["playlistPanelRenderer", "playlistPanelContinuation"]).first
        let data = panel?["continuations"] as? [[String: Any]] ?? []
        let fields = data.first?["nextRadioContinuationData"] ?? data.first?["nextContinuationData"]
        let token = (fields as? [String: Any])?["continuation"] as? String
        var cursor = original
        cursor.playlistID = panel?["playlistId"] as? String ?? cursor.playlistID
        cursor.continuation = token == original.continuation ? nil : token
        return RadioPage(tracks: radioTracks(root).filter { $0.id != "yt:" + original.videoID },
                         cursor: cursor.continuation == nil ? nil : cursor)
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
                         media: monochrome.appending(path: "track/\(id)"), isrc: item["isrc"] as? String)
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
        youtubeEntries(root, filter: filter).compactMap { entry in
            if case .collection(let result) = entry { return result }
            return nil
        }
    }

    static func youtubeEntries(_ root: [String: Any], filter: CatalogFilter = .all) -> [CatalogEntry] {
        var seen = Set<String>()
        let entries: [CatalogEntry] = youtubeItems(root).compactMap { item in
            if let track = youtubeTrack(item), filter == .all || filter == .songs || filter == .videos { return .track(track) }
            guard let collection = youtubeCollection(item),
                  filter == .all || filter == collection.filter else { return nil }
            return .collection(collection)
        }
        return entries.filter { seen.insert($0.id).inserted }
    }

    private static func youtubeCollection(_ item: [String: Any]) -> CatalogCollection? {
        let columns = item["flexColumns"] as? [[String: Any]] ?? []
        let title = columns.first.map(runs) ?? textRuns(item["title"])
        let navigation = (item["navigationEndpoint"] ?? title.first?["navigationEndpoint"]) as? [String: Any]
        guard let browse = navigation?["browseEndpoint"] as? [String: Any],
              let id = browse["browseId"] as? String else { return nil }
        let config = browse["browseEndpointContextSupportedConfigs"] as? [String: Any]
        let musicConfig = config?["browseEndpointContextMusicConfig"] as? [String: Any]
        let kind = musicConfig?["pageType"] as? String
        let filter: CatalogFilter
        if kind == "MUSIC_PAGE_TYPE_ALBUM" || id.hasPrefix("MPRE") { filter = .albums }
        else if kind == "MUSIC_PAGE_TYPE_ARTIST" || kind == "MUSIC_PAGE_TYPE_USER_CHANNEL" || id.hasPrefix("UC") { filter = .artists }
        else if kind == "MUSIC_PAGE_TYPE_PLAYLIST" || id.hasPrefix("VL") { filter = .playlists }
        else { return nil }
        let label = title.compactMap { $0["text"] as? String }.joined()
        guard !label.isEmpty else { return nil }
        let secondary = columns.dropFirst().flatMap(runs)
        let subtitle = secondary.isEmpty ? textRuns(item["subtitle"]) : secondary
        return CatalogCollection(id: id, title: label, detail: subtitle.compactMap { $0["text"] as? String }.joined(),
                                 filter: filter, artwork: artwork(item), params: browse["params"] as? String)
    }

    static func youtubeShelves(_ root: [String: Any]) -> [CatalogShelf] {
        let keys = ["musicCarouselShelfRenderer", "musicShelfRenderer", "musicDescriptionShelfRenderer"]
        return renderers(root["contents"] ?? root, keys: keys).enumerated().compactMap { index, shelf in
            let header = (shelf["header"] as? [String: Any])?["musicCarouselShelfBasicHeaderRenderer"] as? [String: Any]
            let title = displayText(header?["title"] ?? shelf["title"])
            guard !title.isEmpty, let contents = shelf["contents"] else { return nil }
            let entries = youtubeEntries(["contents": contents])
            return entries.isEmpty ? nil : CatalogShelf(id: index, title: title, entries: entries)
        }
    }

    static func youtubeMoods(_ root: [String: Any]) -> [CatalogMood] {
        let contents = root["contents"] ?? root
        let grids = renderers(contents, keys: ["gridRenderer"])
        if !grids.isEmpty {
            return grids.flatMap { grid in
                let header = (grid["header"] as? [String: Any])?["gridHeaderRenderer"] as? [String: Any]
                let label = displayText(header?["title"])
                return moodItems(grid["items"] ?? [], group: label.isEmpty ? "Moods & moments" : label)
            }
        }
        return moodItems(contents, group: "Moods & moments")
    }

    private static func moodItems(_ root: Any, group: String) -> [CatalogMood] {
        var seen = Set<String>()
        return renderers(root, keys: ["musicNavigationButtonRenderer"]).compactMap { item in
            guard let command = item["clickCommand"] as? [String: Any],
                  let browse = command["browseEndpoint"] as? [String: Any],
                  let id = browse["browseId"] as? String,
                  let params = browse["params"] as? String, seen.insert(params).inserted else { return nil }
            let title = displayText(item["buttonText"])
            guard !title.isEmpty else { return nil }
            let color = ((item["solid"] as? [String: Any])?["leftStripeColor"] as? NSNumber)?.uint32Value ?? 0xFF7F61C3
            return CatalogMood(collection: CatalogCollection(id: id, title: title, detail: "", filter: .all,
                                                               artwork: nil, params: params), color: color, group: group)
        }
    }

    static func radioTracks(_ root: [String: Any]) -> [Track] {
        var seen = Set<String>()
        let source = root["continuationContents"] ?? root["contents"] ?? root
        return renderers(source, keys: ["playlistPanelVideoRenderer"]).compactMap { item in
            guard let raw = item["videoId"] as? String, let id = youtubeID(raw), seen.insert(id).inserted else { return nil }
            let title = displayText(item["title"])
            guard !title.isEmpty, item["unplayableText"] == nil else { return nil }
            let first = textRuns(item["longBylineText"] ?? item["shortBylineText"]).first
            let artist = first?["text"] as? String ?? ""
            let artistID = ((first?["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any])?["browseId"] as? String
            let image = (item["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
            return Track(id: "yt:\(id)", source: .youtube, title: title, artist: artist,
                         duration: duration(displayText(item["lengthText"])),
                         artwork: largestArtwork(image), artistID: artistID)
        }
    }

    private static func textRuns(_ value: Any?) -> [[String: Any]] {
        (value as? [String: Any])?["runs"] as? [[String: Any]] ?? []
    }

    private static func displayText(_ value: Any?) -> String {
        if let text = (value as? [String: Any])?["simpleText"] as? String { return text }
        return textRuns(value).compactMap { $0["text"] as? String }.joined()
    }

    private static func youtubeItems(_ root: [String: Any]) -> [[String: Any]] {
        renderers(root["contents"] ?? root, keys: ["musicResponsiveListItemRenderer", "musicTwoRowItemRenderer",
                                                    "musicCardShelfRenderer"])
    }

    private static func renderers(_ root: Any, keys: [String]) -> [[String: Any]] {
        var items: [[String: Any]] = []
        func walk(_ node: Any) {
            if let dictionary = node as? [String: Any] {
                if let entry = keys.lazy.compactMap({ dictionary[$0] as? [String: Any] }).first {
                    items.append(entry)
                    if let contents = entry["contents"], dictionary["musicCardShelfRenderer"] != nil { walk(contents) }
                    return
                }
                for key in dictionary.keys.sorted() where key != "menu" {
                    if let value = dictionary[key] { walk(value) }
                }
            } else if let list = node as? [Any] {
                for item in list { walk(item) }
            }
        }
        walk(root)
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
        return largestArtwork(thumbnails)
    }

    private static func largestArtwork(_ thumbnails: [[String: Any]]?) -> URL? {
        thumbnails?.reversed().compactMap { item -> (URL, Double)? in
            guard let url = secureURL((item["url"] as? String).flatMap(URL.init(string:))) else { return nil }
            let width = (item["width"] as? NSNumber)?.doubleValue ?? 0
            let height = (item["height"] as? NSNumber)?.doubleValue ?? 0
            return (url, width * height)
        }.max { $0.1 < $1.1 }?.0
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
        let overlay = (item["overlay"] ?? item["thumbnailOverlay"]) as? [String: Any]
        let renderer = overlay?["musicItemThumbnailOverlayRenderer"] as? [String: Any]
        let content = renderer?["content"] as? [String: Any]
        let play = content?["musicPlayButtonRenderer"] as? [String: Any]
        let overlayWatch = (play?["playNavigationEndpoint"] as? [String: Any])?["watchEndpoint"] as? [String: Any]
        let video = playlist?["videoId"] ?? watch?["videoId"] ?? navigation?["videoId"] ?? overlayWatch?["videoId"]
        guard let rawID = video as? String,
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
        let artist = artists.isEmpty ? details.map { $0["text"] as? String ?? "" }
            .first(where: { !$0.isEmpty && $0 != "Song" && $0 != "Video" && duration($0) == nil && !$0.contains(" · ") }) ?? ""
            : artists.joined(separator: ", ")
        let artistID: String? = details.lazy.compactMap { item in
            let endpoint = item["navigationEndpoint"] as? [String: Any]
            return (endpoint?["browseEndpoint"] as? [String: Any])?["browseId"] as? String
        }.first(where: { $0.hasPrefix("UC") })
        let timeRuns = (item["fixedColumns"] as? [[String: Any]] ?? []).flatMap(runs) + details
        let time = timeRuns.compactMap { $0["text"] as? String }.compactMap(duration).last
        return Track(id: "yt:\(id)", source: .youtube, title: title, artist: artist,
                     album: detail("MPRE").first, duration: time, artwork: artwork(item), artistID: artistID)
    }

    static func stream(for track: Track, excluding: Set<URL> = []) async throws -> URL {
        try await media(for: track, excluding: excluding).url
    }

    static func media(for track: Track, excluding: Set<URL> = []) async throws -> PlayableMedia {
        if let media = secureURL(track.media), !excluding.contains(media) {
            if track.source == .link { return PlayableMedia(url: media, duration: track.duration) }
            if await checkRange(media) { return PlayableMedia(url: media, duration: track.duration) }
        }
        if track.source == .youtube, let id = youtubeID(String(track.id.dropFirst(3))),
           let stream = await youtubeStream(id, excluding: excluding) {
            return stream
        }
        try Task.checkCancellation()
        if track.source != .link && track.source != .local, !track.artist.isEmpty {
            if let stream = await matchingStream(track, excluding: excluding) { return stream }
        }
        try Task.checkCancellation()
        throw MusicError.noStream
    }

    private static func matchingStream(_ track: Track, excluding: Set<URL>) async -> PlayableMedia? {
        let firstArtist = track.artist.split(separator: ",").first.map(String.init) ?? track.artist
        let query = "\(RecordingMatcher.core(track.title)) \(firstArtist)"
        let sources: [Source] = [.youtube, .saavn, .monochrome]
        return await withTaskGroup(of: PlayableMedia?.self) { group in
            for source in sources {
                group.addTask {
                    guard let candidates = try? await search(query, source: source) else { return nil }
                    let ranked = candidates.map { ($0, RecordingMatcher.score(track, $0)) }
                        .filter { $0.0.id != track.id && $0.1 >= 0.7 }.sorted { $0.1 > $1.1 }
                    for (candidate, _) in ranked.prefix(3) {
                        if Task.isCancelled { return nil }
                        if let expected = PlaybackDuration.valid(track.duration), let actual = PlaybackDuration.valid(candidate.duration),
                           !PlaybackDuration.close(expected, actual) { continue }
                        if source == .youtube, let id = youtubeID(String(candidate.id.dropFirst(3))),
                           let result = await youtubeStream(id, excluding: excluding) { return result }
                        if let media = secureURL(candidate.media), !excluding.contains(media), await checkRange(media) {
                            return PlayableMedia(url: media, duration: candidate.duration)
                        }
                    }
                    return nil
                }
            }
            for await result in group {
                if let result { group.cancelAll(); return result }
            }
            return nil
        }
    }

    private static func youtubeStream(_ id: String, excluding: Set<URL>) async -> PlayableMedia? {
        await withTaskGroup(of: PlayableMedia?.self) { group in
            group.addTask { await playerStream(id, device: .vision, excluding: excluding) }
            group.addTask { await playerStream(id, device: .phone, excluding: excluding) }
            group.addTask {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return nil }
                return await playerStream(id, device: .pad, excluding: excluding)
            }
            for await result in group {
                if let result { group.cancelAll(); return result }
            }
            return nil
        }
    }

    private enum StreamDevice { case vision, phone, pad }

    private static func playerStream(_ id: String, device: StreamDevice, excluding: Set<URL>) async -> PlayableMedia? {
        let vision = device == .vision
        let version: String
        let agent: String
        var context = ["deviceMake": "Apple"]
        switch device {
        case .vision:
            version = "1.04"
            agent = "com.google.visionos.youtube/1.04 (RealityDevice17,1; U; CPU visionOS 26_6_0 like Mac OS X; US)"
            context.merge(["deviceModel": "RealityDevice17,1", "osName": "visionOS", "osVersion": "26.6.0.23O770",
                           "clientScreen": "WATCH", "platform": "MOBILE"], uniquingKeysWith: { _, new in new })
        case .phone:
            version = "21.03.1"
            agent = "com.google.ios.youtube/21.03.1 (iPhone16,2; U; CPU iOS 18_2 like Mac OS X;)"
            context.merge(["deviceModel": "iPhone16,2", "osName": "iPhone", "osVersion": "18.2.22C152"],
                          uniquingKeysWith: { _, new in new })
        case .pad:
            version = "21.03.3"
            agent = "com.google.ios.youtube/21.03.3 (iPad7,6; U; CPU iPadOS 17_7_10 like Mac OS X; en-US)"
            context.merge(["deviceModel": "iPad7,6", "osName": "iPadOS", "osVersion": "17.7.10.21H450"],
                          uniquingKeysWith: { _, new in new })
        }
        let streamContext = context
        let visitor: String?
        if vision {
            visitor = await visionVisitor.value {
                let response = try? await innerTube(
                    youtube, endpoint: "visitor_id", client: "VISIONOS", version: version, id: "101",
                    agent: agent, platform: streamContext, body: [:]
                )
                return (response?["responseContext"] as? [String: Any])?["visitorData"] as? String
            }
        } else { visitor = nil }
        guard !Task.isCancelled else { return nil }
        let response = try? await innerTube(
            youtube, endpoint: "player", client: vision ? "VISIONOS" : "IOS",
            version: version, id: vision ? "101" : "5",
            agent: agent, platform: streamContext, visitor: visitor, body: ["videoId": id]
        )
        guard let stream = response?["streamingData"] as? [String: Any] else { return nil }
        let details = response?["videoDetails"] as? [String: Any]
        let lengthSeconds = PlaybackDuration.valid(string(details?["lengthSeconds"]).flatMap(Double.init))
        let formats = (stream["adaptiveFormats"] as? [[String: Any]] ?? []).filter {
            ($0["mimeType"] as? String)?.hasPrefix("audio/mp4") == true
        }.sorted { ($0["bitrate"] as? Int ?? 0) > ($1["bitrate"] as? Int ?? 0) }
        for format in formats {
            if Task.isCancelled { return nil }
            let length = string(format["contentLength"]).flatMap(Int.init) ?? 0
            if let url = streamURL(format), !excluding.contains(url),
               await checkRange(url, start: max(0, length - 32)) {
                let formatSeconds = string(format["approxDurationMs"]).flatMap(Double.init).map { $0 / 1000 }
                return PlayableMedia(url: url, duration: lengthSeconds ?? PlaybackDuration.valid(formatSeconds), recordingID: id)
            }
        }
        if let hls = stream["hlsManifestUrl"] as? String, let url = secureURL(URL(string: hls)),
           !excluding.contains(url), await checkRange(url) {
            return PlayableMedia(url: url, duration: lengthSeconds, recordingID: id)
        }
        for format in (stream["formats"] as? [[String: Any]] ?? []).prefix(2) {
            if let url = streamURL(format), !excluding.contains(url), await checkRange(url) {
                return PlayableMedia(url: url, duration: lengthSeconds, recordingID: id)
            }
        }
        return nil
    }

    private static func checkRange(_ url: URL, start: Int = 0) async -> Bool {
        guard !Task.isCancelled else { return false }
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.setValue("bytes=\(start)-\(start + 15)", forHTTPHeaderField: "Range")
        guard let (body, response) = try? await session.bytes(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              !(http.mimeType ?? "").hasPrefix("text/html") else { return false }
        if start > 0 {
            guard http.statusCode == 206,
                  http.value(forHTTPHeaderField: "Content-Range")?.hasPrefix("bytes \(start)-") == true else { return false }
        }
        var iterator = body.makeAsyncIterator()
        return (try? await iterator.next()) != nil
    }

    struct LyricMatch: Sendable {
        let text: String
        let source: String
        var attribution: LyricAttribution? = nil
    }

    struct LyricAttribution: Codable, Sendable {
        let sourceURL: URL
        let contributor: String?
        let contributorURL: URL?
    }

    static func lyrics(for track: Track, excluding source: String? = nil) async -> LyricMatch? {
        let key = track.id + "|" + (source ?? "")
        return await lyricRequests.value(for: key) { await findLyrics(for: track, excluding: source) }
    }

    static func lyricTimingMap(for id: String, lyrics: Lyrics) async -> SongVideoMap? {
        guard youtubeID(id) == id, lyrics.timingQuality > 0, lyrics.lines.count >= 4 else { return nil }
        let tracks = await captionTracks(id)
        return await captionAlignment(lyrics, tracks: tracks)?.map
    }

    static func lyricTranslation(for id: String, language: String, lyrics: Lyrics, map: SongVideoMap?) async -> [String?]? {
        guard youtubeID(id) == id, lyrics.timingQuality > 0 else { return nil }
        let text = lyrics.lines.prefix(24).map(\.text).joined(separator: " ")
        if let detected = NLLanguageRecognizer.dominantLanguage(for: text)?.rawValue,
           sameCaptionLanguage(detected, language) { return nil }
        let tracks = await captionTracks(id)
        guard let target = tracks.first(where: {
            ($0["kind"] as? String) != "asr" && sameCaptionLanguage($0["languageCode"] as? String ?? "", language)
        }) else { return nil }
        let original = tracks.filter { !sameCaptionLanguage($0["languageCode"] as? String ?? "", language) }
        let timing: SongVideoMap
        if let map { timing = map }
        else if let alignment = await captionAlignment(lyrics, tracks: original) { timing = alignment.map }
        else { return nil }
        guard let cues = await captionCues(target) else { return nil }
        let translated = CaptionAligner.assignCues(lyrics: lyrics, map: timing, cues: cues)
        let wanted = lyrics.lines.filter { !$0.background && !$0.text.isEmpty }.count
        return translated.compactMap { $0 }.count * 2 >= wanted ? translated : nil
    }

    private static func sameCaptionLanguage(_ lhs: String, _ rhs: String) -> Bool {
        let code = lhs.lowercased()
        switch rhs.lowercased() {
        case "zh-cn", "zh-hans": return ["zh", "zh-hans", "zh-cn", "zh-sg"].contains(code)
        case "zh-tw", "zh-hant": return ["zh-hant", "zh-tw", "zh-hk"].contains(code)
        default:
            let aliases = ["iw": "he", "jw": "jv", "tl": "fil"]
            let left = code.components(separatedBy: "-")[0]
            let right = rhs.lowercased().components(separatedBy: "-")[0]
            return (aliases[left] ?? left) == (aliases[right] ?? right)
        }
    }

    private static func captionTracks(_ id: String) async -> [[String: Any]] {
        guard let response = try? await innerTube(youtube, endpoint: "player", client: "IOS", version: "21.03.1", id: "5",
            agent: "com.google.ios.youtube/21.03.1 (iPhone16,2; U; CPU iOS 18_2 like Mac OS X;)",
            body: ["videoId": id]) else { return [] }
        let captions = (response["captions"] as? [String: Any])?["playerCaptionsTracklistRenderer"] as? [String: Any]
        return captions?["captionTracks"] as? [[String: Any]] ?? []
    }

    private static func captionAlignment(_ lyrics: Lyrics, tracks: [[String: Any]]) async -> CaptionAligner.Alignment? {
        let ranked = tracks.filter { ($0["kind"] as? String) == "asr" } + tracks.filter { ($0["kind"] as? String) != "asr" }
        var best: CaptionAligner.Alignment?
        for entry in ranked.prefix(3) {
            guard !Task.isCancelled else { break }
            guard let cues = await captionCues(entry), let alignment = CaptionAligner.align(lyrics: lyrics, cues: cues) else { continue }
            if (entry["kind"] as? String) == "asr" { return alignment }
            if alignment.matchedLines > (best?.matchedLines ?? 0) { best = alignment }
        }
        return best
    }

    private static func captionCues(_ entry: [String: Any]) async -> [CaptionAligner.Cue]? {
        guard let raw = entry["baseUrl"] as? String, let url = secureURL(URL(string: raw)),
              let host = url.host, host == "www.youtube.com" || host == "youtube.com" || host == "m.youtube.com",
              url.path == "/api/timedtext", var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        parts.queryItems = (parts.queryItems ?? []).filter { $0.name != "fmt" } + [.init(name: "fmt", value: "json3")]
        guard let endpoint = parts.url, let data = try? await lyricData(endpoint),
              let body = try? JSONDecoder().decode(TimedCaptionResponse.self, from: data) else { return nil }
        return body.cues
    }

    private struct TimedCaptionResponse: Decodable {
        struct Event: Decodable {
            struct Segment: Decodable { let utf8: String?; let tOffsetMs: Int? }
            let tStartMs: Int?
            let dDurationMs: Int?
            let segs: [Segment]?
        }
        let events: [Event]
        var cues: [CaptionAligner.Cue] {
            events.flatMap { event in
                guard let start = event.tStartMs, (0...86_400_000).contains(start) else { return [CaptionAligner.Cue]() }
                let segments = event.segs ?? []
                let duration = min(60_000, max(0, event.dDurationMs ?? 0))
                return segments.enumerated().compactMap { index, segment -> CaptionAligner.Cue? in
                    guard let text = segment.utf8?.nonEmpty, !text.hasPrefix("[") else { return nil }
                    let from = min(60_000, max(0, segment.tOffsetMs ?? 0))
                    let next = segments.indices.contains(index + 1) ? segments[index + 1].tOffsetMs : nil
                    let to = max(from, min(60_000, next ?? duration))
                    return CaptionAligner.Cue(startMs: start + from, endMs: start + to, text: text)
                }
            }
        }
    }

    private static func findLyrics(for track: Track, excluding source: String?) async -> LyricMatch? {
        await withTaskGroup(of: LyricMatch?.self) { group in
            let id = track.source == .youtube ? youtubeID(String(track.id.dropFirst(3))) : nil
            let sources = ["YouTube Music", "LRCLIB", "SimpMusic", "LyricsPlus", "Unison", "Better Lyrics"]
            if track.artist.nonEmpty != nil {
                if source != "LyricsPlus" { group.addTask { await fromLyricsPlus(track) } }
                if source != "LRCLIB" { group.addTask { await fromLRCLIB(track) } }
                if source != "Better Lyrics" { group.addTask { await fromBetterLyrics(track) } }
            }
            if let id {
                if source != "SimpMusic" { group.addTask { await fromSimpMusic(track, id: id) } }
                if source != "YouTube Music" {
                    group.addTask { await fromYouTubeMusic(track, id: id, allowBetterLyrics: source != "Better Lyrics") }
                }
            }
            if source != "Unison", id != nil || track.artist.nonEmpty != nil {
                group.addTask { await fromUnison(track, id: id) }
            }
            var best: LyricMatch?
            var quality = -1
            for await candidate in group {
                guard !Task.isCancelled else { break }
                guard let candidate else { continue }
                let timing = Lyrics(candidate.text).timingQuality
                let rank = timing * sources.count + (sources.firstIndex(of: candidate.source) ?? 0)
                if rank > quality { best = candidate; quality = rank }
                if timing == 2 { group.cancelAll(); break }
            }
            return best
        }
    }

    private static func lyricData(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.setValue("Mochy iOS (+https://github.com/realidkroo/mochy-music)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw MusicError.invalidData }
        guard (200..<300).contains(http.statusCode) else { throw MusicError.badResponse(http.statusCode) }
        return data
    }

    private struct LRCLIBRecord: Decodable {
        let trackName: String?
        let artistName: String?
        let albumName: String?
        let duration: Double?
        let syncedLyrics: String?
        let plainLyrics: String?
        var text: String? { syncedLyrics?.nonEmpty ?? plainLyrics?.nonEmpty }
    }

    private static func fromLRCLIB(_ track: Track) async -> LyricMatch? {
        var fields = [URLQueryItem(name: "track_name", value: track.title),
                      URLQueryItem(name: "artist_name", value: track.artist)]
        if let album = track.album?.nonEmpty { fields.append(.init(name: "album_name", value: album)) }
        if let duration = track.duration, (1...3600).contains(duration) {
            fields.append(.init(name: "duration", value: String(Int(duration.rounded()))))
        }
        var exact: String?
        do {
            let data = try await lyricData(url(lrc.appending(path: "get"), fields))
            let record = try JSONDecoder().decode(LRCLIBRecord.self, from: data)
            exact = record.text
            if let synced = record.syncedLyrics?.nonEmpty { return LyricMatch(text: synced, source: "LRCLIB") }
        } catch MusicError.badResponse(429) { return nil }
        catch { if Task.isCancelled { return nil } }
        let title = track.title.replacingOccurrences(
            of: #"\s*(?:[-–]\s*|\(|\[)(?:official\s+)?(?:music\s+)?(?:video|audio|lyrics?|visuali[sz]er)[)\]]?\s*$"#,
            with: "", options: [.regularExpression, .caseInsensitive])
        let artist = track.artist.components(separatedBy: ",").first?.nonEmpty ?? track.artist
        let search = url(lrc.appending(path: "search"), [.init(name: "track_name", value: title),
                                                        .init(name: "artist_name", value: artist)])
        let candidates = (try? await lyricData(search)).flatMap { try? JSONDecoder().decode([LRCLIBRecord].self, from: $0) } ?? []
        let ranked = candidates.compactMap { record -> (String, Double)? in
            guard let text = record.text, let title = record.trackName, let artist = record.artistName else { return nil }
            if let expected = track.duration, expected > 0, let actual = record.duration, abs(expected - actual) > 10 { return nil }
            let candidate = Track(id: "", source: .link, title: title, artist: artist, duration: record.duration)
            let score = RecordingMatcher.score(track, candidate)
            guard score >= 0.85 else { return nil }
            let album = track.album?.caseInsensitiveCompare(record.albumName ?? "") == .orderedSame ? 0.025 : 0
            return (text, score + album + (record.syncedLyrics?.nonEmpty == nil ? 0 : 0.04))
        }
        return (ranked.max { $0.1 < $1.1 }?.0 ?? exact).map { LyricMatch(text: $0, source: "LRCLIB") }
    }

    private struct SimpLyricsResponse: Decodable {
        struct Record: Decodable {
            let durationSeconds: Double?
            let richSyncLyrics: String?
            let syncedLyrics: String?
            let plainLyric: String?
        }
        let type: String?
        let data: [Record]?
    }

    private static func fromSimpMusic(_ track: Track, id: String) async -> LyricMatch? {
        guard let data = try? await lyricData(simpMusic.appending(path: id)),
              let response = try? JSONDecoder().decode(SimpLyricsResponse.self, from: data), response.type == "success" else { return nil }
        let matches = (response.data ?? []).compactMap { record -> (String, Double)? in
            let difference = track.duration.flatMap { actual in record.durationSeconds.map { abs(actual - $0) } } ?? 0
            guard difference <= 10 else { return nil }
            let lyric = [record.richSyncLyrics, record.syncedLyrics, record.plainLyric].compactMap { $0?.nonEmpty }
                .max { Lyrics($0).timingQuality < Lyrics($1).timingQuality }
            return lyric.map { ($0, Double(Lyrics($0).timingQuality) * 20 - difference) }
        }
        return matches.max { $0.1 < $1.1 }.map { LyricMatch(text: $0.0, source: "SimpMusic") }
    }

    struct LyricsPlusResponse: Decodable {
        struct Line: Decodable {
            struct Syllable: Decodable {
                let text: String?
                let time: Int?
                let duration: Int?
                let isBackground: Bool?
            }
            struct Element: Decodable { let singer: String? }
            let text: String?
            let time: Int?
            let syllabus: [Syllable]?
            let element: Element?
        }
        let syncedLyrics: String?
        let plainLyrics: String?
        let lyrics: [Line]?

        var text: String? {
            let timed = (lyrics ?? []).compactMap { line -> String? in
                guard let start = line.time else { return nil }
                let words = (line.syllabus ?? []).filter { $0.time != nil && $0.text?.isEmpty == false }
                let marker = words.contains { $0.isBackground == true } ? "{bg}" :
                    line.element?.singer.map { "{agent:\($0)}" } ?? ""
                let separated = words.dropLast().contains { $0.text?.last?.isWhitespace == true }
                var syllables = words.enumerated().map { index, word in
                    let space = !separated && index < words.count - 1 ? " " : ""
                    return Lyrics.stamp(milliseconds: word.time ?? start, word: true) + (word.text ?? "") + space
                }.joined()
                if let last = words.last, let end = last.duration, end > 0, let time = last.time,
                   time <= 86_400_000, end <= 86_400_000 {
                    syllables += Lyrics.stamp(milliseconds: time + end, word: true)
                }
                return Lyrics.stamp(milliseconds: start) + marker + (syllables.isEmpty ? line.text ?? "" : syllables)
            }.joined(separator: "\n")
            if let timed = timed.nonEmpty, Lyrics(timed).timingQuality > 0 { return timed }
            return syncedLyrics?.nonEmpty ?? plainLyrics?.nonEmpty
        }
    }

    private static func fromLyricsPlus(_ track: Track) async -> LyricMatch? {
        var fields: [URLQueryItem] = [.init(name: "title", value: track.title), .init(name: "artist", value: track.artist)]
        if let album = track.album?.nonEmpty { fields.append(.init(name: "album", value: album)) }
        if let duration = track.duration, (1...3600).contains(duration) { fields.append(.init(name: "duration", value: String(duration))) }
        if let isrc = track.isrc?.nonEmpty { fields.append(.init(name: "isrc", value: isrc)) }
        for server in [lyricsPlus, lyricsPlusMirror] where !Task.isCancelled {
            if let data = try? await lyricData(url(server, fields)),
               let response = try? JSONDecoder().decode(LyricsPlusResponse.self, from: data), let text = response.text {
                return LyricMatch(text: text, source: "LyricsPlus")
            }
        }
        return nil
    }

    private struct BetterLyricsResponse: Decodable { let ttml: String? }

    private static func fromBetterLyrics(_ track: Track) async -> LyricMatch? {
        var fields: [URLQueryItem] = [.init(name: "s", value: track.title), .init(name: "a", value: track.artist)]
        if let duration = track.duration, (1...3600).contains(duration) {
            fields.append(.init(name: "d", value: String(Int(duration.rounded()))))
        }
        if let album = track.album?.nonEmpty { fields.append(.init(name: "al", value: album)) }
        guard let bytes = try? await lyricData(url(betterLyrics, fields)),
              let response = try? JSONDecoder().decode(BetterLyricsResponse.self, from: bytes),
              let text = response.ttml.flatMap(TTMLLyrics.convert) else { return nil }
        return LyricMatch(text: text, source: "Better Lyrics")
    }

    private struct UnisonResponse: Decodable {
        struct Entry: Decodable {
            struct Submitter: Decodable {
                let keyId: String?
                let displayName: String?
            }
            let videoId: String?
            let lyrics: String
            let format: String?
            let submitter: Submitter?
        }
        let success: Bool
        let data: Entry?
    }

    private static func fromUnison(_ track: Track, id: String?) async -> LyricMatch? {
        var lookups: [[URLQueryItem]] = []
        if let id { lookups.append([.init(name: "v", value: id)]) }
        if track.artist.nonEmpty != nil {
            var fields: [URLQueryItem] = [.init(name: "song", value: track.title), .init(name: "artist", value: track.artist)]
            if let duration = track.duration, (1...3600).contains(duration) {
                fields.append(.init(name: "duration", value: String(Int(duration.rounded()))))
            }
            if let album = track.album?.nonEmpty { fields.append(.init(name: "album", value: album)) }
            lookups.append(fields)
        }
        for lookup in lookups where !Task.isCancelled {
            guard let bytes = try? await lyricData(url(unison.appending(path: "lyrics"), lookup)),
                  let response = try? JSONDecoder().decode(UnisonResponse.self, from: bytes),
                  response.success, let entry = response.data, let raw = entry.lyrics.nonEmpty else { continue }
            let body = entry.format?.lowercased() == "ttml" || raw.hasPrefix("<") ? TTMLLyrics.convert(raw) : raw
            guard let body else { continue }
            let song = entry.videoId.flatMap(youtubeID).map { unison.appending(path: "song/\($0)") } ?? unison
            let contributor = entry.submitter?.displayName?.nonEmpty
            let profile = entry.submitter?.keyId?.nonEmpty.map { unison.appending(component: "curator").appending(component: $0) }
            let attribution = LyricAttribution(sourceURL: song, contributor: contributor, contributorURL: profile)
            return LyricMatch(text: body, source: "Unison", attribution: attribution)
        }
        return nil
    }

    private static func fromYouTubeMusic(_ track: Track, id: String, allowBetterLyrics: Bool) async -> LyricMatch? {
        guard let next = try? await nextResponse(RadioCursor(videoID: id, playlistID: nil)),
              !Task.isCancelled else { return nil }
        // A pasted video link may not have a title and artist until the watch page loads.
        if allowBetterLyrics, track.artist.nonEmpty == nil, let matched = radioTracks(next).first(where: { $0.id == track.id }),
           matched.artist.nonEmpty != nil {
            async let better = fromBetterLyrics(matched)
            async let fallback = fromYouTubeLyricsTab(next)
            if let timed = await better { return timed }
            return await fallback
        }
        return await fromYouTubeLyricsTab(next)
    }

    private static func fromYouTubeLyricsTab(_ next: [String: Any]) async -> LyricMatch? {
        guard let endpoint = youtubeLyricsEndpoint(next) else { return nil }
        var body: [String: Any] = ["browseId": endpoint.id]
        body["params"] = endpoint.params
        guard let page = try? await musicRequest("browse", body: body),
              let text = renderers(page, keys: ["musicDescriptionShelfRenderer"])
                .map({ displayText($0["description"]) }).first?.nonEmpty else { return nil }
        return LyricMatch(text: text, source: "YouTube Music")
    }

    static func youtubeLyricsEndpoint(_ watchResponse: [String: Any]) -> (id: String, params: String?)? {
        let tabs = renderers(watchResponse, keys: ["watchNextTabbedResultsRenderer"]).first?["tabs"] as? [[String: Any]] ?? []
        let lyrics = tabs.dropFirst().compactMap { item -> (String, String?)? in
            let tab = item["tabRenderer"] as? [String: Any]
            let endpoint = (tab?["endpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any]
            guard let id = endpoint?["browseId"] as? String,
                  id.hasPrefix("MPLY") || (tab?["title"] as? String)?.caseInsensitiveCompare("Lyrics") == .orderedSame else { return nil }
            return (id, endpoint?["params"] as? String)
        }.first
        return lyrics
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

private actor LyricRequests {
    private var pending: [String: Task<Catalog.LyricMatch?, Never>] = [:]

    func value(for key: String, fetch: @escaping @Sendable () async -> Catalog.LyricMatch?) async -> Catalog.LyricMatch? {
        if let task = pending[key] { return await task.value }
        let task = Task { await fetch() }
        pending[key] = task
        defer { pending[key] = nil }
        return await task.value
    }
}

// The source's native playback client opens an anonymous visitor session before streaming.
// Keep it in memory and share one in-flight request across overlapping track resolutions.
private actor VisitorSession {
    private var cached: String?
    private var expires = Date.distantPast
    private var fetchTask: Task<String?, Never>?

    func value(fetch: @escaping @Sendable () async -> String?) async -> String? {
        if let task = fetchTask { return await task.value }
        if Date() < expires { return cached }
        let task = Task { await fetch() }
        fetchTask = task
        let value = await task.value
        cached = value
        expires = Date().addingTimeInterval(value == nil ? 90 : 5 * 3600)
        fetchTask = nil
        return value
    }
}
