// Port of Mochy's CsvImport.kt and MochyCsvExporter.kt by the Mochy contributors.
import Foundation

enum PlaylistCSV {
    static func parseRows(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var cursor = text.startIndex
        while cursor < text.endIndex {
            let character = text[cursor]
            cursor = text.index(after: cursor)
            if character == "\"" {
                if quoted, cursor < text.endIndex, text[cursor] == "\"" {
                    field.append("\"")
                    cursor = text.index(after: cursor)
                } else if quoted || field.isEmpty {
                    quoted.toggle()
                } else {
                    field.append(character)
                }
            } else if !quoted && character == "," {
                row.append(field)
                field = ""
            } else if !quoted && character.isNewline {
                row.append(field)
                rows.append(row)
                row = []
                field = ""
            } else {
                field.append(character)
            }
        }
        if !row.isEmpty || !field.isEmpty { rows.append(row + [field]) }
        return rows.filter { $0.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
    }

    static func importInto(_ original: LibraryData, text: String, fallback: String) -> LibraryData? {
        let rows = parseRows(text.first == "\u{FEFF}" ? String(text.dropFirst()) : text)
        guard let names = rows.first else { return nil }
        let header = names.map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                .replacingOccurrences(of: #"[\s_]+"#, with: " ", options: .regularExpression)
        }
        func column(_ aliases: String...) -> Int? {
            aliases.lazy.compactMap { header.firstIndex(of: $0) }.first
        }
        guard let titleColumn = column("track name", "track", "title", "song", "song name", "name") else { return nil }
        let artistColumn = column("artist name", "artist name(s)", "artist", "artists", "artist names")
        let albumColumn = column("album", "album name", "album title")
        let playlistColumn = column("playlist name", "playlist")
        let typeColumn = column("type")
        let timeColumn = column("duration (ms)", "duration ms", "track duration (ms)")
        let secondsColumn = column("duration", "length", "time")
        let youtubeColumn = column("video id", "youtube id", "videoid")
        let artworkColumn = column("thumbnail", "thumbnail url")
        var library = original
        var newPlaylists: [Playlist] = []
        var groups: [String: Int] = [:]
        var importedLikes: [String] = []

        for row in rows.dropFirst() {
            func cell(_ index: Int?) -> String? {
                guard let index, row.indices.contains(index) else { return nil }
                let text = row[index].trimmingCharacters(in: .whitespacesAndNewlines)
                return text.isEmpty ? nil : text
            }
            let type = cell(typeColumn)?.lowercased()
            let favorite = ["favorite", "favorites", "liked", "liked songs"].contains(type ?? "")
            guard type == nil || favorite || ["playlist", "track", "song"].contains(type ?? "") else { continue }
            let title = cell(titleColumn)
            let artist = cell(artistColumn) ?? ""
            let ytid = cell(youtubeColumn).flatMap(youtubeID)
            let track: Track?
            if let title, !artist.isEmpty || ytid != nil {
                let values: [Double]? = cell(secondsColumn)?.split(separator: ":").compactMap { Double($0) }
                let milliseconds: Double? = cell(timeColumn).flatMap { Double($0) }
                let seconds: Double? = values?.reduce(0.0) { $0 * 60.0 + $1 }
                let length: Double? = milliseconds.map { $0 / 1000.0 } ?? seconds
                let album = cell(albumColumn)
                let localMatch = library.tracks.values.first {
                    $0.source == .local && $0.title.compare(title, options: .caseInsensitive) == .orderedSame
                        && $0.artist.compare(artist, options: .caseInsensitive) == .orderedSame
                }
                let id = ytid.map { "yt:\($0)" }
                    ?? library.tracks.values.first(where: { $0.source == .metadata && $0.title == title && $0.artist == artist && $0.album == album })?.id
                    ?? "metadata:\(UUID().uuidString)"
                track = ytid == nil && localMatch != nil ? localMatch : Track(
                    id: id, source: ytid == nil ? .metadata : .youtube, title: title, artist: artist,
                    album: album, duration: length.flatMap { $0.isFinite && $0 > 0 ? $0 : nil },
                    artwork: secureURL(cell(artworkColumn).flatMap(URL.init(string:)))
                )
                if let track, library.tracks[track.id] == nil { library.tracks[track.id] = track }
            } else {
                track = nil
                if title != nil { continue }
            }
            if favorite {
                if let track, !library.liked.contains(track.id), !importedLikes.contains(track.id) {
                    importedLikes.append(track.id)
                }
            } else if cell(playlistColumn) != nil || track != nil {
                let name = cell(playlistColumn) ?? fallback
                let index = groups[name] ?? newPlaylists.count
                if groups[name] == nil {
                    groups[name] = index
                    newPlaylists.append(Playlist(name: name))
                }
                if let track, !newPlaylists[index].tracks.contains(track.id) {
                    newPlaylists[index].tracks.append(track.id)
                }
            }
        }
        library.liked.insert(contentsOf: importedLikes, at: 0)
        for playlist in newPlaylists {
            if let index = library.playlists.firstIndex(where: { $0.name == playlist.name }) {
                for id in playlist.tracks where !library.playlists[index].tracks.contains(id) {
                    library.playlists[index].tracks.append(id)
                }
            } else {
                var imported = playlist
                imported.imported = true
                library.playlists.append(imported)
            }
        }
        return library
    }

    static func export(_ library: LibraryData) -> String {
        var rows = [["Type", "Playlist name", "Track name", "Artist name", "Album", "Duration (ms)", "Video ID", "Thumbnail"]]
        func row(_ type: String, _ playlist: String, _ track: Track?) -> [String] {
            let milliseconds = track?.duration.flatMap { value in
                value.isFinite && value > 0 && value < 1e12 ? String(Int(value * 1000)) : nil
            } ?? ""
            let video = track.flatMap { $0.source == .youtube ? String($0.id.dropFirst(3)) : nil } ?? ""
            return [type, playlist, track?.title ?? "", track?.artist ?? "", track?.album ?? "",
                    milliseconds, video, track?.artwork?.absoluteString ?? ""]
        }
        for id in library.liked {
            if let track = library.tracks[id] { rows.append(row("Favorite", "", track)) }
        }
        var names = Set<String>()
        for playlist in library.playlists {
            var name = playlist.name
            var suffix = 2
            while !names.insert(name).inserted {
                name = "\(playlist.name) (\(suffix))"
                suffix += 1
            }
            let tracks = playlist.tracks.compactMap { library.tracks[$0] }
            if tracks.isEmpty { rows.append(row("Playlist", name, nil)) }
            else { rows.append(contentsOf: tracks.map { row("Playlist", name, $0) }) }
        }
        return rows.map { fields in
            fields.map { field in "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }.joined(separator: ",")
        }.joined(separator: "\r\n") + "\r\n"
    }
}
