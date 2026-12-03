import Foundation

func verify(_ condition: @autoclosure () -> Bool, _ description: String) {
    if !condition() { fatalError(description) }
    print("PASS \(description)")
}

let csv = "\u{FEFF}Type,Playlist name,Track name,Artist name,Album,Duration (ms),Video ID,Thumbnail\r\n"
    + "Favorite,,Hello,Adele,25,295000,YQHsXMglC9A,https://example.com/a.jpg\r\n"
    + "Playlist,Road trip,\"Song, with \"\"quotes\"\"\",Artist,,,dQw4w9WgXcQ,\r\n"
    + "Playlist,Empty,,,,,,\r\n"
let library = PlaylistCSV.importInto(LibraryData(), text: csv, fallback: "Imported")
verify(library?.liked == ["yt:YQHsXMglC9A"], "import Android favorites with BOM and CRLF")
verify(library?.tracks["yt:dQw4w9WgXcQ"]?.title == "Song, with \"quotes\"", "decode quoted CSV fields")
verify(library?.playlists.last?.name == "Empty" && library?.playlists.last?.tracks.isEmpty == true, "keep empty playlists")
let roundTrip = PlaylistCSV.importInto(LibraryData(), text: PlaylistCSV.export(library!), fallback: "Imported")
verify(roundTrip?.liked == library?.liked && roundTrip?.playlists.map(\.tracks) == library?.playlists.map(\.tracks), "round-trip playlists")
let merged = PlaylistCSV.importInto(library!, text: csv, fallback: "Imported")
verify(merged?.liked.count == 1 && merged?.playlists.count == 2, "reimport without adding duplicates")
let lyrics = Lyrics("[offset:+500]\n[00:03.00]Second\n[00:01.05][00:05.400]First")
verify(lyrics.lines.map(\.text) == ["First", "Second", "First"], "expand and order lyric timestamps")
verify(abs(lyrics.lines[0].seconds - 0.55) < 0.00001, "apply LRC offset")
let enhanced = Lyrics("[offset:+500]\n[00:02.00][00:06.00]{agent:v2}<00:02.00>One <00:02.40>two<00:03.00>\n[00:08.00]{bg}<00:08.00>Echo")
verify(enhanced.timingQuality == 2 && enhanced.lines.map(\.text) == ["One two", "One two", "Echo"],
       "retain enhanced LRC words and hide their markup")
verify(enhanced.lines[0].words[1].end == 2.5 && enhanced.lines[1].words[0].start == 5.5,
       "apply lyric offsets and repeat offsets to word timestamps")
verify(enhanced.lines[0].voice == "v2" && enhanced.lines[2].background && enhanced.activeIndex(at: 6) == 1,
       "identify duet lines, background vocals and the active row")
let plusJSON = #"{"lyrics":[{"time":1000,"element":{"singer":"v2"},"syllabus":[{"time":1000,"text":"Try "},{"time":1500,"text":"again","duration":750}]}]}"#
let plus = try JSONDecoder().decode(Catalog.LyricsPlusResponse.self, from: Data(plusJSON.utf8))
let converted = Lyrics(plus.text ?? "")
verify(converted.lines.first?.text == "Try again" && converted.lines.first?.words.last?.end == 2.25,
       "convert LyricsPlus syllables and preserve final word duration")
let ttml = #"<tt xmlns:ttm="http://www.w3.org/ns/ttml#metadata"><body><div><p begin="00:02.100" ttm:agent="v2"><span begin="2.1s" end="2300ms">Try</span> <span begin="2.4s" end="3s">again</span></p></div></body></tt>"#
let ttmlLyrics = Lyrics(TTMLLyrics.convert(ttml) ?? "")
verify(ttmlLyrics.timingQuality == 2 && ttmlLyrics.lines.first?.voice == "v2" &&
       ttmlLyrics.lines.first?.text == "Try again" && ttmlLyrics.lines.first?.words.last?.end == 3,
       "convert Android-compatible TTML with word timing and singer attribution")
let lyricsTab: [String: Any] = ["watchNextTabbedResultsRenderer": ["tabs": [
    ["tabRenderer": ["title": "Up next"]],
    ["tabRenderer": ["title": "Paroles", "endpoint": ["browseEndpoint": ["browseId": "MPLYtExample", "params": "lyrics"]]]],
    ["tabRenderer": ["title": "Related", "endpoint": ["browseEndpoint": ["browseId": "MPTRExample"]]]]
]]]
verify(Catalog.youtubeLyricsEndpoint(lyricsTab)?.params == "lyrics", "find the Android lyrics browse tab across languages")
let smallCover = URL(string: "https://lh3.googleusercontent.com/a-sample=w60-h60-l90-rj")!
verify(ArtworkRenditions.candidates(smallCover, pixels: 1200).map(\.absoluteString) == [
    "https://lh3.googleusercontent.com/a-sample=w1200-h1200-p-l90-rj", smallCover.absoluteString
], "request the original Google artwork at player resolution and retain the fallback")
let ytCover = URL(string: "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg")!
verify(ArtworkRenditions.candidates(ytCover, pixels: 1200).first?.lastPathComponent == "maxresdefault.jpg",
       "request the high-resolution YouTube cover")
verify(PlaybackDuration.displayed(catalog: 120, provider: 120, item: 240, local: false) == 120,
       "keep the two-minute catalog total when a ready stream reports four minutes")
verify(PlaybackDuration.displayed(catalog: nil, provider: 213, item: 426, local: false) == 213,
       "use provider time for a pasted video link when its AV timeline is doubled")
verify(PlaybackDuration.displayed(catalog: 120, provider: 120, item: 184, local: true) == 184,
       "use measured media timing for local files")
verify(PlaybackDuration.displayed(catalog: nil, provider: nil, item: 184, local: false) == 184 &&
       PlaybackDuration.displayed(catalog: nil, provider: .infinity, item: 0, local: false) == 0,
       "support direct links when item time arrives and leave indefinite streams unknown")
verify(PlaybackDuration.endBoundary(catalog: 214, provider: 213, item: 426.131, local: false) == 213 &&
       PlaybackDuration.endBoundary(catalog: 120, provider: nil, item: 240, local: false) == 120,
       "terminate doubled AV timelines at the actual stream boundary")
verify(PlaybackDuration.endBoundary(catalog: 120, provider: nil, item: 180, local: false) == nil &&
       PlaybackDuration.endBoundary(catalog: 120, provider: 120, item: 240, local: true) == nil &&
       PlaybackDuration.endBoundary(catalog: 120, provider: 120, item: 119, local: false) == nil,
       "leave local files, unmapped editions and shorter streams with their natural end")
let verse = ["Listen for the turning tide", "Carry the lantern down", "Follow the valley road", "Let the colors turn to gold"]
let lateLyrics = Lyrics(verse.enumerated().map { index, line in
    Lyrics.stamp(milliseconds: (index + 2) * 5000 + 8500) + line
}.joined(separator: "\n"))
let captionCues = verse.enumerated().map { CaptionAligner.Cue(startMs: ($0.offset + 2) * 5_000,
                                                          endMs: ($0.offset + 2) * 5_000 + 2_800, text: $0.element) }
let captionMatch = CaptionAligner.align(lyrics: lateLyrics, cues: captionCues)
verify(captionMatch?.map.delta(at: 18_500) == -8_500,
       "recover an 8.5 second lyric delay from the actual recording's captions")
verify(CaptionAligner.align(lyrics: lateLyrics, cues: Array(captionCues.prefix(2))) == nil,
       "reject sparse caption alignment")
let longerVerse = verse + ["Over the fields of silver grass", "Under the fading evening star",
                          "There is a letter on the sill", "And all the clocks have fallen still"]
let albumLyrics = Lyrics(longerVerse.enumerated().map { index, line in
    Lyrics.stamp(milliseconds: 10_000 + index * 5_000) + line
}.joined(separator: "\n"))
let editedCaptions = longerVerse.enumerated().flatMap { index, line -> [CaptionAligner.Cue] in
    let songTime = 10_000 + index * 5_000
    let videoTime = songTime + 5_000 + songTime * 3 / 100 + (index >= 4 ? 20_000 : 0)
    return line.split(separator: " ").enumerated().map { word, label in
        let start = videoTime + word * 300
        return CaptionAligner.Cue(startMs: start, endMs: start + 280, text: String(label))
    }
}
let editedMap = CaptionAligner.align(lyrics: albumLyrics, cues: editedCaptions)?.map
verify(editedMap?.runs.count == 2, "separate album-to-video timing before and after an inserted skit")
verify(editedMap.map { abs($0.delta(at: 20_000) - 5_600) <= 250 && abs($0.delta(at: 40_000) - 26_200) <= 250 } == true,
       "follow gradual timing drift on both sides of a video edit")
let shiftedWords = enhanced.retimed(using: SongVideoMap(runs: [
    .init(fromSongMs: 0, toSongMs: 10_000, deltaMs: 12_000)
]))
verify(shiftedWords.lines[0].seconds == 13.5 && shiftedWords.lines[0].words[1].end == 14.5 &&
       shiftedWords.lines.map(\.text) == enhanced.lines.map(\.text), "retime both captions and their word highlights")
let labels = verse.enumerated().map { index, _ in
    let start = (index + 2) * 5_000
    return CaptionAligner.Cue(startMs: start, endMs: start + 3_500, text: "Translation \(index)")
}
verify(captionMatch.map { CaptionAligner.assignCues(lyrics: lateLyrics, map: $0.map, cues: labels) } ==
       labels.map { Optional($0.text) }, "assign each uploaded translation to its timed lyric row")
verify(enhanced.retimed(using: SongVideoMap(runs: [
    .init(fromSongMs: 0, toSongMs: 20_000, deltaMs: 80)
])).lines == enhanced.lines, "keep Android's tolerance for slight caption timing noise")
let japanese = ["沈むように溶けてゆくように", "二人だけの空が広がる夜に", "さよならだけだった",
                "その一言で全てが分かった", "日が沈み出した空と君の姿", "フェンス越しに重なっていた"]
let japaneseLyrics = Lyrics(japanese.enumerated().map { index, text in
    Lyrics.stamp(milliseconds: 10_000 + index * 4_000) + text
}.joined(separator: "\n"))
let japaneseCues = japanese.enumerated().map { index, text in
    let start = 7_000 + index * 4_000
    return CaptionAligner.Cue(startMs: start, endMs: start + 2_000,
                             text: text.replacingOccurrences(of: "フェンス", with: "ふぇんす"))
}
verify(CaptionAligner.align(lyrics: japaneseLyrics, cues: japaneseCues)
       .map { abs($0.map.delta(at: 18_000) + 3_000) <= 250 } == true,
       "match Japanese captions without spaces and normalize kana variation")
verify(lateLyrics.highlightedIndex(at: 18.25) == 0 && lateLyrics.highlightedIndex(at: 100) == nil,
       "use Android's 300 millisecond lead and clear the last line during the outro")
verify(youtubeID("https://youtu.be/dQw4w9WgXcQ?si=x") == "dQw4w9WgXcQ", "read YouTube short links")
verify(youtubeID("https://youtube.com.invalid/watch?v=dQw4w9WgXcQ") == nil, "reject unrelated hosts")
verify(secureURL(URL(string: "https://name:secret@example.com/audio.mp3")) == nil, "reject user info in URLs")
let trackJSON: [String: Any] = [
    "tracks": [
        ["trackId": "157948484734181376", "title": "Eastside", "artistNames": ["benny blanco", "Halsey"],
         "duration": 173799, "playable": true],
        ["trackId": "42", "title": "Unavailable", "playable": false]
    ]
]
let tracks = Catalog.monochromeTracks(trackJSON)
verify(tracks.count == 1 && tracks.first?.duration == 173.799 && tracks.first?.media?.path.hasSuffix("/157948484734181376") == true,
       "parse playable Monochrome recordings")
let album: [String: Any] = ["musicResponsiveListItemRenderer": [
    "flexColumns": [["musicResponsiveListItemFlexColumnRenderer": [
        "text": ["runs": [["text": "Album title", "navigationEndpoint": ["browseEndpoint": ["browseId": "MPREb_test"]]]]]
    ]]]
]]
let albums = Catalog.youtubeCollections(["contents": [album, album]], filter: .albums)
verify(albums.count == 1 && albums.first?.id == "MPREb_test" && albums.first?.title == "Album title",
       "read and deduplicate album search browse links")
let suggestion: [String: Any] = ["searchSuggestionRenderer": [
    "suggestion": ["runs": [["text": "Blue "], ["text": "Sky"]]]
]]
let searchSuggestions = Catalog.parseSuggestions(["contents": [
    ["searchSuggestionsSectionRenderer": ["contents": [suggestion, suggestion]]],
    ["searchSuggestionsSectionRenderer": ["contents": [album]]]
]])
verify(searchSuggestions.queries == ["Blue Sky"] && searchSuggestions.recommendations.first?.title == "Album title",
       "parse the original search suggestion and recommendation response")
let video: [String: Any] = ["musicTwoRowItemRenderer": [
    "title": ["runs": [["text": "Music video"]]],
    "navigationEndpoint": ["watchEndpoint": ["videoId": "dQw4w9WgXcQ"]]
]]
verify(Catalog.youtubeTracks(["contents": [video]]).first?.title == "Music video", "read a video shelf's playable rows")
let mixedShelf: [String: Any] = ["musicCarouselShelfRenderer": [
    "header": ["musicCarouselShelfBasicHeaderRenderer": ["title": ["runs": [["text": "Discover"]]]]],
    "contents": [video, album, video]
]]
let shelves = Catalog.youtubeShelves(["contents": [mixedShelf]])
verify(shelves.first?.entries.count == 2 && shelves.first?.title == "Discover", "parse a mixed live Home shelf")
let mood: [String: Any] = ["musicNavigationButtonRenderer": [
    "buttonText": ["runs": [["text": "Chill"]]],
    "clickCommand": ["browseEndpoint": ["browseId": "FEmusic_moods_and_genres_category", "params": "chill"]],
    "solid": ["leftStripeColor": 4288988671]
]]
verify(Catalog.youtubeMoods(["contents": [mood, mood]]).map(\.collection.params) == ["chill"],
       "preserve the mood browse parameters and collapse duplicates")
let radio: [String: Any] = ["playlistPanelVideoRenderer": [
    "videoId": "dQw4w9WgXcQ", "title": ["runs": [["text": "Song"]]],
    "longBylineText": ["runs": [["text": "Artist"]]], "lengthText": ["runs": [["text": "3:30"]]]
]]
let queue = Catalog.radioTracks(["contents": [radio, radio]])
verify(queue.first?.artist == "Artist" && queue.first?.duration == 210 && queue.count == 1,
       "read a playable radio queue without duplicate tracks")
verify(CatalogFilter.all.parameter == nil, "use the unified unfiltered search on first launch")
let recommended: [String: Any] = ["playlistPanelVideoRenderer": [
    "videoId": "YQHsXMglC9A", "title": ["runs": [["text": "Hello"]]]
]]
let radioResponse: [String: Any] = ["contents": ["playlistPanelRenderer": [
    "contents": [radio, recommended], "playlistId": "RDAMVMdQw4w9WgXcQ",
    "continuations": [["nextRadioContinuationData": ["continuation": "page-two"]]]
]]]
let cursor = RadioCursor(videoID: "dQw4w9WgXcQ", playlistID: "RDAMVMdQw4w9WgXcQ")
let station = Catalog.radioPage(radioResponse, for: cursor)
verify(station.tracks.map(\.id) == ["yt:YQHsXMglC9A"] && station.cursor?.continuation == "page-two",
       "keep the selected song out of its own recommendations and carry the radio cursor")
verify(Catalog.radioPage(radioResponse, for: station.cursor!).cursor == nil, "stop repeated continuation loops")
let seed = Track(id: "seed", source: .youtube, title: "Tum Hi Ho (Official Video)", artist: "Arijit Singh", duration: 260)
let alternate = Track(id: "alt", source: .saavn, title: "Tum Hi Ho (From Aashiqui 2)", artist: "Mithoon, Arijit Singh", duration: 262)
let cover = Track(id: "cover", source: .saavn, title: "Tum Hi Ho (Acoustic Cover)", artist: "Arijit Singh", duration: 262)
verify(RecordingMatcher.score(seed, alternate) >= 0.7 && RecordingMatcher.score(seed, cover) < 0.7,
       "use a matching recording and reject a different arrangement")
let now = Date(timeIntervalSince1970: 1_700_000_000)
var preference = LibraryData()
preference.tracks[seed.id] = seed
preference.liked = [seed.id]
preference.skips = [ListeningSkip(trackID: alternate.id, artist: alternate.artist, date: now)]
preference.hiddenTracks = [cover.id]
let taste = ListeningTaste(preference, now: now)
let next = Track(id: "next", source: .youtube, title: "Song", artist: "Another artist")
verify(taste.seeds(in: preference).map(\.id) == [seed.id], "build recommendation seeds from favorites")
verify(taste.station([seed, alternate, cover, next, next], after: [seed]).map(\.id) == [next.id],
       "station removes current, hidden, recently skipped, and duplicate songs")
