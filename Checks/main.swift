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
