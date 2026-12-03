import AVFoundation
import Foundation

@MainActor
final class Library: ObservableObject {
    @Published private(set) var data = LibraryData()
    @Published var error: String?
    let directory: URL
    private let libraryFile: URL
    private var isReadable = true

    init() {
        directory = URL.applicationSupportDirectory.appending(path: "Mochy", directoryHint: .isDirectory)
        libraryFile = directory.appending(path: "library.json")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: libraryFile.path) {
                data = try JSONDecoder().decode(LibraryData.self, from: Data(contentsOf: libraryFile))
            }
        } catch {
            isReadable = false
            self.error = "The library could not be opened. Its existing data has been preserved. \(error.localizedDescription)"
        }
    }

    @discardableResult
    func change(_ edit: (inout LibraryData) -> Void) -> Bool {
        guard isReadable else { return false }
        var copy = data
        edit(&copy)
        do {
            try JSONEncoder().encode(copy).write(to: libraryFile, options: .atomic)
            data = copy
            return true
        } catch {
            self.error = "Mochy couldn't save the library. \(error.localizedDescription)"
            return false
        }
    }

    func fileURL(_ filename: String?) -> URL? {
        guard let filename, !filename.isEmpty, filename != ".", filename != "..",
              !filename.contains("/"), !filename.contains("\\") else { return nil }
        let url = directory.appending(path: filename)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func playableURL(_ track: Track, excluding: Set<URL> = []) async throws -> URL {
        try await playableMedia(track, excluding: excluding).url
    }

    func playableMedia(_ track: Track, excluding: Set<URL> = []) async throws -> PlayableMedia {
        if let url = fileURL(track.filename ?? data.downloads[track.id]), !excluding.contains(url) {
            return PlayableMedia(url: url, duration: track.duration)
        }
        if track.source == .local { throw MusicError.missingFile }
        return try await Catalog.media(for: track, excluding: excluding)
    }

    func storeLyrics(_ text: String, source: String, attribution: Catalog.LyricAttribution?, trackID: String) {
        change {
            if $0.lyrics[trackID] != text {
                $0.lyricCaptionOffsets = $0.lyricCaptionOffsets?.filter { !$0.key.hasPrefix(trackID + "|") }
                $0.lyricCaptionMaps = $0.lyricCaptionMaps?.filter { !$0.key.hasPrefix(trackID + "|") }
                $0.lyricCaptionTranslations = $0.lyricCaptionTranslations?.filter { !$0.key.hasPrefix(trackID + "|") }
            }
            $0.lyrics[trackID] = text
            var sources = $0.lyricSources ?? [:]
            sources[trackID] = source
            $0.lyricSources = sources
            var attributions = $0.lyricAttributions ?? [:]
            attributions[trackID] = attribution
            $0.lyricAttributions = attributions
        }
    }

    func importDocument(_ url: URL) async throws {
        let secured = url.startAccessingSecurityScopedResource()
        defer { if secured { url.stopAccessingSecurityScopedResource() } }
        if url.pathExtension.lowercased() == "csv" {
            guard let imported = PlaylistCSV.importInto(
                data, text: try String(contentsOf: url, encoding: .utf8),
                fallback: url.deletingPathExtension().lastPathComponent
            ) else { throw MusicError.invalidData }
            change { $0 = imported }
            return
        }
        let filename = UUID().uuidString + "." + url.pathExtension.lowercased()
        let destination = directory.appending(path: filename)
        try await Task.detached(priority: .userInitiated) { try FileManager.default.copyItem(at: url, to: destination) }.value
        do {
            let asset = AVURLAsset(url: destination)
            let (playable, metadata, duration) = try await asset.load(.isPlayable, .commonMetadata, .duration)
            guard playable, !(try await asset.loadTracks(withMediaType: .audio)).isEmpty else { throw MusicError.noStream }
            var title = url.deletingPathExtension().lastPathComponent
            var artist = ""
            var album: String?
            var cover: String?
            for item in metadata {
                switch item.commonKey {
                case .commonKeyTitle:
                    title = (try? await item.load(.stringValue))?.nonEmpty ?? title
                case .commonKeyArtist:
                    artist = (try? await item.load(.stringValue)) ?? ""
                case .commonKeyAlbumName:
                    album = try? await item.load(.stringValue)
                case .commonKeyArtwork:
                    if let image = try? await item.load(.dataValue), image.count < 16 * 1024 * 1024 {
                        let name = filename + ".cover"
                        try? image.write(to: directory.appending(path: name), options: .atomic)
                        cover = name
                    }
                default: break
                }
            }
            let track = Track(id: "file:\(filename)", source: .local, title: title, artist: artist, album: album,
                              duration: duration.seconds.isFinite ? duration.seconds : nil, filename: filename)
            if !change({ $0.save(track) }) {
                try? FileManager.default.removeItem(at: destination)
                if let cover { try? FileManager.default.removeItem(at: directory.appending(path: cover)) }
            }
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    private var activeDownloads = Set<String>()

    func download(_ track: Track) async throws {
        guard data.downloads[track.id] == nil, activeDownloads.insert(track.id).inserted else { return }
        defer { activeDownloads.remove(track.id) }
        let url = try await playableURL(track)
        let (temp, response) = try await URLSession.shared.download(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw MusicError.badResponse((response as? HTTPURLResponse)?.statusCode ?? 0)
        }
        let kind = http.mimeType?.lowercased() ?? ""
        let extensions = ["audio/mpeg": "mp3", "audio/mp4": "m4a", "audio/aac": "aac", "audio/flac": "flac",
                          "audio/x-flac": "flac", "audio/wav": "wav", "audio/x-wav": "wav", "video/mp4": "mp4"]
        let sniffed = try FileHandle(forReadingFrom: temp)
        defer { try? sniffed.close() }
        let isFLAC = try sniffed.read(upToCount: 4) == Data("fLaC".utf8)
        let fallback = url.pathExtension.lowercased()
        let supported = ["mp3", "m4a", "mp4", "aac", "flac", "wav", "aiff", "alac"]
        guard let ext = extensions[kind] ?? (isFLAC ? "flac" : nil) ?? (supported.contains(fallback) ? fallback : nil) else {
            throw MusicError.notDownloadable
        }
        let filename = "download-\(UUID().uuidString).\(ext)"
        let destination = directory.appending(path: filename)
        try FileManager.default.moveItem(at: temp, to: destination)
        do {
            let asset = AVURLAsset(url: destination)
            guard try await asset.load(.isPlayable), !(try await asset.loadTracks(withMediaType: .audio)).isEmpty else {
                throw MusicError.noStream
            }
            if !change({ $0.save(track); $0.downloads[track.id] = filename }) {
                try? FileManager.default.removeItem(at: destination)
            }
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    func removeDownload(_ track: Track) {
        let file = fileURL(data.downloads[track.id])
        if change({ $0.downloads.removeValue(forKey: track.id) }), let file {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
