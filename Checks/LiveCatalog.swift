import AVFoundation
import Foundation

@main
struct LiveCatalogChecks {
    @MainActor
    static func main() async {
        do {
            try await run()
        } catch {
            report("LIVE FAIL \(error.localizedDescription)")
            exit(1)
        }
    }

    @MainActor
    private static func run() async throws {
        async let home = Catalog.discovery(explore: false)
        async let explore = Catalog.discovery(explore: true)
        async let moods = Catalog.moods()
        let sections = try await (home, explore, moods)
        guard !sections.0.isEmpty, !sections.1.isEmpty, !sections.2.isEmpty else {
            throw MusicError.invalidData
        }
        report("LIVE PASS Home, Explore, and mood browsing")
        if let suggestions = try? await Catalog.suggestions(for: "Rick Ast"), !suggestions.queries.isEmpty {
            report("LIVE PASS Android catalog search suggestions")
        } else {
            report("LIVE FAIL no catalog search suggestions returned")
        }

        let result = try await Catalog.find("Rick Astley Never Gonna Give You Up", filter: .videos)
        guard let track = result.compactMap(\.track).first(where: { $0.id == "yt:dQw4w9WgXcQ" }) else {
            throw MusicError.invalidData
        }
        if let match = await Catalog.lyrics(for: track) {
            let parsed = Lyrics(match.text)
            report("LIVE PASS lyrics from \(match.source), \(parsed.lines.count) timed lines, timing level \(parsed.timingQuality)")
        } else {
            report("LIVE FAIL none of the lyrics sources found a usable match")
        }
        let station = try await Catalog.station(track)
        guard !station.tracks.isEmpty, !station.tracks.contains(where: { $0.id == track.id }) else {
            throw MusicError.invalidData
        }
        if let cursor = station.cursor {
            let continued = try await Catalog.station(track, cursor: cursor)
            guard !continued.tracks.isEmpty else { throw MusicError.invalidData }
            report("LIVE PASS loaded a subsequent page of the same station")
        }
        report("LIVE PASS unified search and radio")

        let results = try await Catalog.find("Hello Adele", filter: .songs)
        guard let adele = results.compactMap(\.track).first(where: {
            $0.title.caseInsensitiveCompare("Hello") == .orderedSame && $0.artist.localizedCaseInsensitiveContains("Adele")
        }) else { throw MusicError.invalidData }
        var failed = false
        for sample in [track, adele] {
            do {
                try await verifyAudio(sample)
                report("LIVE PASS AVPlayer advanced for \(sample.title) by \(sample.artist)")
            } catch {
                failed = true
                report("LIVE FAIL \(sample.title) by \(sample.artist): \(error.localizedDescription)")
            }
        }
        if failed { throw MusicError.noStream }
    }

    private static func report(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }

    @MainActor
    private static func verifyAudio(_ track: Track) async throws {
        var tried: Set<URL> = []
        for _ in 0..<4 {
            let media = try await Catalog.media(for: track, excluding: tried)
            let stream = media.url
            tried.insert(stream)
            report("Resolved \(track.title) to \(stream.host ?? "unknown host")")
            if let observed = try? await advances(stream) {
                let duration = PlaybackDuration.displayed(catalog: track.duration, provider: media.duration,
                                                          item: observed, local: false)
                report("LIVE duration for \(track.title): catalog=\(track.duration ?? 0) provider=\(media.duration ?? 0) AVPlayer=\(observed) display=\(duration)")
                if let expected = track.duration ?? media.duration, !PlaybackDuration.close(expected, duration) {
                    throw MusicError.invalidData
                }
                return
            }
            report("AVPlayer did not advance for \(track.title) on that stream; trying another")
        }
        throw MusicError.noStream
    }

    @MainActor
    private static func advances(_ stream: URL) async throws -> Double? {
        let asset = AVURLAsset(url: stream)
        guard try await asset.load(.isPlayable), !(try await asset.loadTracks(withMediaType: .audio)).isEmpty else {
            return nil
        }
        let player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        player.isMuted = true
        player.play()
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(400))
            if player.currentTime().seconds > 1 {
                player.pause()
                return player.currentItem?.duration.seconds ?? .nan
            }
        }
        return nil
    }
}
