import AVKit
import SwiftUI
import UniformTypeIdentifiers

struct SearchScreen: View {
    @EnvironmentObject private var library: Library
    @AppStorage("source") private var source = Source.youtube
    @State private var query = ""
    @State private var filter = CatalogFilter.songs
    @State private var results: [Track] = []
    @State private var collections: [CatalogCollection] = []
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        List {
            Picker("Source", selection: $source) {
                ForEach([Source.youtube, .monochrome, .saavn, .local]) { source in Text(source.rawValue).tag(source) }
            }.pickerStyle(.menu)
            if source == .youtube {
                Picker("Results", selection: $filter) {
                    ForEach(CatalogFilter.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.menu)
            }
            if loading { ProgressView("Searching…").frame(maxWidth: .infinity) }
            else if let error {
                ContentUnavailableView("Search unavailable", systemImage: "wifi.exclamationmark", description: Text(error))
            } else if results.isEmpty && collections.isEmpty {
                if query.nonEmpty == nil {
                    ContentUnavailableView("Find music", systemImage: "magnifyingglass", description: Text("Search by song, artist, or album name."))
                } else { ContentUnavailableView.search(text: query) }
            } else {
                ForEach(results) { TrackRow(track: $0, context: results) }
                ForEach(collections) { collection in
                    NavigationLink {
                        CollectionScreen(collection: collection)
                    } label: {
                        HStack(spacing: 12) {
                            CollectionCover(collection: collection, size: 46)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(collection.title).font(.subheadline.weight(.semibold))
                                if !collection.detail.isEmpty {
                                    Text(collection.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Search")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Songs, artists, albums")
        .task(id: SearchRequest(query: query, source: source, filter: filter, localCount: library.data.saved.count)) {
            error = nil
            results = []
            collections = []
            guard let text = query.nonEmpty else { loading = false; return }
            loading = true
            do {
                try await Task.sleep(for: .milliseconds(320))
                var found: [Track] = []
                var groups: [CatalogCollection] = []
                if source == .youtube && filter != .songs && filter != .videos {
                    groups = try await Catalog.collections(text, filter: filter)
                } else if source == .local {
                    found = library.data.saved.compactMap { library.data.tracks[$0] }.filter {
                        $0.source == .local && ($0.title + " " + $0.subtitle).localizedCaseInsensitiveContains(text)
                    }
                } else { found = try await Catalog.search(text, source: source, filter: filter) }
                try Task.checkCancellation()
                var seen = Set<String>()
                results = found.filter { seen.insert($0.id).inserted }
                collections = groups
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error.localizedDescription
            }
            if !Task.isCancelled { loading = false }
        }
    }

    private struct SearchRequest: Hashable {
        let query: String
        let source: Source
        let filter: CatalogFilter
        let localCount: Int
    }
}

private struct CollectionCover: View {
    let collection: CatalogCollection
    let size: CGFloat

    var body: some View {
        AsyncImage(url: collection.artwork) { phase in
            if let artwork = phase.image {
                artwork.resizable().scaledToFill()
            } else {
                Rectangle().fill(.purple.opacity(0.2)).overlay {
                    Image(systemName: collection.filter == .artists ? "person" : "music.note.list")
                        .font(.system(size: size * 0.3))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .accessibilityHidden(true)
    }
}

private struct CollectionScreen: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    let collection: CatalogCollection
    @State private var tracks: [Track] = []
    @State private var loading = true
    @State private var failure: String?

    var body: some View {
        List {
            if loading { ProgressView("Loading music…").frame(maxWidth: .infinity) }
            else if let failure {
                ContentUnavailableView("Couldn’t open this collection", systemImage: "wifi.exclamationmark", description: Text(failure))
            } else if tracks.isEmpty {
                ContentUnavailableView("No tracks returned", systemImage: "music.note.list")
            } else {
                Section {
                    HStack(spacing: 14) {
                        CollectionCover(collection: collection, size: 70)
                        Text(collection.detail).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Button("Play all", systemImage: "play.fill") {
                        if let first = tracks.first { player.start(first, in: tracks) }
                    }
                    Button("Save as playlist", systemImage: "bookmark") {
                        library.change {
                            var playlist = Playlist(name: collection.title)
                            for track in tracks {
                                $0.tracks[track.id] = track
                                playlist.tracks.append(track.id)
                            }
                            $0.playlists.append(playlist)
                        }
                    }
                }
                ForEach(tracks) { TrackRow(track: $0, context: tracks) }
            }
        }
        .navigationTitle(collection.title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: collection.id) {
            loading = true
            defer { loading = false }
            do { tracks = try await Catalog.browse(collection) }
            catch { if !Task.isCancelled { failure = error.localizedDescription } }
        }
    }
}

struct LibraryScreen: View {
    @EnvironmentObject private var library: Library
    @State private var create = false
    @State private var name = ""
    @State private var delete: Playlist?

    var body: some View {
        List {
            Section {
                NavigationLink { TrackList(title: "Songs", tracks: tracks(library.data.saved)) } label: {
                    Label("Songs", systemImage: "music.note")
                }
                NavigationLink { TrackList(title: "Liked songs", tracks: tracks(library.data.liked)) } label: {
                    Label("Liked songs", systemImage: "heart")
                }
                NavigationLink {
                    TrackList(title: "Offline", tracks: tracks(library.data.saved).filter {
                        library.fileURL($0.filename ?? library.data.downloads[$0.id]) != nil
                    })
                } label: { Label("Offline", systemImage: "arrow.down.circle") }
                NavigationLink { HistoryScreen() } label: { Label("History", systemImage: "clock") }
            }
            Section("Playlists") {
                ForEach(library.data.playlists) { playlist in
                    NavigationLink { PlaylistScreen(id: playlist.id) } label: {
                        Label(playlist.name, systemImage: "music.note.list")
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) { delete = playlist }
                    }
                }
                Button("New playlist", systemImage: "plus") { name = ""; create = true }
            }
        }
        .navigationTitle("Library")
        .alert("New playlist", isPresented: $create) {
            TextField("Name", text: $name)
            Button("Create") {
                if let text = name.nonEmpty { library.change { $0.playlists.append(Playlist(name: text)) } }
            }.disabled(name.nonEmpty == nil)
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete playlist?", isPresented: Binding(get: { delete != nil }, set: { if !$0 { delete = nil } }),
                            presenting: delete) { playlist in
            Button("Delete \(playlist.name)", role: .destructive) {
                library.change { $0.playlists.removeAll { $0.id == playlist.id } }
            }
        }
    }

    private func tracks(_ ids: [String]) -> [Track] { ids.compactMap { library.data.tracks[$0] } }
}

struct TrackList: View {
    @EnvironmentObject private var player: Player
    let title: String
    let tracks: [Track]

    var body: some View {
        Group {
            if tracks.isEmpty { ContentUnavailableView("No tracks yet", systemImage: "music.note.list") }
            else {
                List {
                    Button("Play all", systemImage: "play.fill") {
                        if let first = tracks.first { player.start(first, in: tracks) }
                    }
                    ForEach(tracks) { TrackRow(track: $0, context: tracks) }
                }
            }
        }.navigationTitle(title)
    }
}

struct PlaylistScreen: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    let id: UUID
    @State private var rename = false
    @State private var name = ""

    var body: some View {
        let playlist = library.data.playlists.first { $0.id == id }
        let tracks = playlist?.tracks.compactMap { library.data.tracks[$0] } ?? []
        List {
            if let first = tracks.first {
                Button("Play all", systemImage: "play.fill") { player.start(first, in: tracks) }
            } else {
                ContentUnavailableView("Empty playlist", systemImage: "music.note.list",
                                       description: Text("Use a track’s menu to add it here."))
            }
            ForEach(tracks) { track in
                TrackRow(track: track, context: tracks) {
                    library.change {
                        if let index = $0.playlists.firstIndex(where: { $0.id == id }) {
                            $0.playlists[index].tracks.removeAll { $0 == track.id }
                        }
                    }
                }
            }
            .onMove { source, destination in
                library.change {
                    if let index = $0.playlists.firstIndex(where: { $0.id == id }) {
                        $0.playlists[index].tracks.move(fromOffsets: source, toOffset: destination)
                    }
                }
            }
        }
        .navigationTitle(playlist?.name ?? "Playlist")
        .toolbar {
            ToolbarItem(placement: .primaryAction) { EditButton() }
            ToolbarItem(placement: .secondaryAction) {
                Button("Rename", systemImage: "pencil") { name = playlist?.name ?? ""; rename = true }
            }
        }
        .alert("Rename playlist", isPresented: $rename) {
            TextField("Name", text: $name)
            Button("Save") {
                if let text = name.nonEmpty {
                    library.change {
                        if let index = $0.playlists.firstIndex(where: { $0.id == id }) { $0.playlists[index].name = text }
                    }
                }
            }.disabled(name.nonEmpty == nil)
            Button("Cancel", role: .cancel) {}
        }
    }
}

struct HistoryScreen: View {
    @EnvironmentObject private var library: Library
    @State private var period = 7

    var body: some View {
        let start = Calendar.current.date(byAdding: .day, value: -period, to: Date()) ?? .distantPast
        let history = library.data.history.filter { $0.date >= start }
        let top = Dictionary(grouping: history, by: \.trackID).sorted {
            $0.value.count == $1.value.count ? $0.key < $1.key : $0.value.count > $1.value.count
        }
        List {
            Picker("Period", selection: $period) {
                Text("Last 7 days").tag(7)
                Text("Last 30 days").tag(30)
                Text("Last year").tag(365)
            }
            LabeledContent("Plays", value: history.count.formatted())
            LabeledContent("Unique tracks", value: top.count.formatted())
            if !top.isEmpty {
                Section("Most played") {
                    ForEach(Array(top.prefix(10)), id: \.key) { entry in
                        if let track = library.data.tracks[entry.key] {
                            LabeledContent(track.title, value: entry.value.count.formatted())
                        }
                    }
                }
            }
            Section("Recently played") {
                ForEach(history.prefix(100)) { entry in
                    if let track = library.data.tracks[entry.trackID] {
                        VStack(alignment: .leading) {
                            TrackRow(track: track)
                            Text(entry.date, format: .dateTime.month().day().hour().minute())
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }.navigationTitle("Listening activity")
    }
}

struct SettingsScreen: View {
    @AppStorage("username") private var username = ""
    @AppStorage("appearance") private var appearance = "System"
    @AppStorage("playerStyle") private var playerStyle = "Artwork"
    let exportLibrary: () -> Void

    var body: some View {
        Form {
            Section("Profile") {
                TextField("Display name", text: $username)
                NavigationLink { HistoryScreen() } label: { Label("Listening activity", systemImage: "chart.bar") }
            }
            Section("Appearance") {
                Picker("Theme", selection: $appearance) {
                    ForEach(["System", "Light", "Dark"], id: \.self) { Text($0) }
                }
                Picker("Player style", selection: $playerStyle) {
                    ForEach(["Artwork", "Compact"], id: \.self) { Text($0) }
                }
            }
            Section("Library") {
                Button("Export liked songs and playlists", systemImage: "square.and.arrow.up", action: exportLibrary)
            }
            Section("About") {
                LabeledContent("Build", value: "iOS preview")
                Text("Mochy Music by realidkroo. Based on ViviMusic and Metrolist. Licensed under GPL-3.0.")
                Link("Original project", destination: URL(string: "https://github.com/realidkroo/mochy-music")!)
                Link("iOS source and credits", destination: URL(string: "https://github.com/babariakhushal551-debug/mochy-ios")!)
            }
        }.navigationTitle("Profile")
    }
}

struct NowPlayingScreen: View {
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @AppStorage("playerStyle") private var style = "Artwork"
    @State private var panel: Panel = .player
    @State private var seeking: Double?
    @State private var sleep = false
    private enum Panel: String, CaseIterable { case player = "Player", lyrics = "Lyrics", queue = "Queue" }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("Now Playing section", selection: $panel) {
                    ForEach(Panel.allCases, id: \.self) { Text($0.rawValue) }
                }.pickerStyle(.segmented).padding(.horizontal, 18)
                if let track = player.track {
                    switch panel {
                    case .player: playerBody(track)
                    case .lyrics: LyricsView(track: track).id(track.id)
                    case .queue: queue
                    }
                } else { ContentUnavailableView("Nothing playing", systemImage: "music.note") }
            }
            .navigationTitle("Now playing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) { if panel == .queue { EditButton() } }
            }
            .confirmationDialog("Sleep timer", isPresented: $sleep) {
                ForEach([5, 15, 30, 45, 60], id: \.self) { value in
                    Button("\(value) minutes") { player.setSleepTimer(value) }
                }
                if player.sleepUntil != nil { Button("Turn off timer", role: .destructive) { player.setSleepTimer(nil) } }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private func playerBody(_ track: Track) -> some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 20) {
                    Cover(track: track, size: min(geo.size.width - 48, style == "Compact" ? 200 : 330))
                    VStack(spacing: 5) {
                        Text(track.title).font(.title2.bold()).multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)
                        Text(track.subtitle.nonEmpty ?? track.source.rawValue).foregroundStyle(.secondary)
                    }
                    VStack(spacing: 4) {
                        Slider(value: Binding(get: { min(seeking ?? player.position, max(1, player.duration)) },
                                              set: { seeking = $0 }), in: 0...max(1, player.duration)) { editing in
                            if !editing, let seeking { player.seek(seeking); self.seeking = nil }
                        }.disabled(player.duration <= 0).accessibilityLabel("Playback position")
                        HStack {
                            Text(time(seeking ?? player.position))
                            Spacer()
                            Text(time(player.duration))
                        }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button { player.shuffle.toggle() } label: {
                            Image(systemName: "shuffle").foregroundStyle(player.shuffle ? Color.accentColor : .secondary)
                        }.accessibilityLabel("Shuffle").accessibilityValue(player.shuffle ? "On" : "Off")
                        Spacer()
                        Button(action: player.previous) { Image(systemName: "backward.end.fill") }
                            .accessibilityLabel("Previous track")
                        Spacer()
                        Button(action: player.toggle) {
                            if player.loading { ProgressView().frame(width: 56, height: 52) }
                            else { Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.largeTitle).frame(width: 56, height: 52) }
                        }.accessibilityLabel(player.playing ? "Pause" : "Play")
                        Spacer()
                        Button { player.next() } label: { Image(systemName: "forward.end.fill") }.accessibilityLabel("Next track")
                        Spacer()
                        Button {
                            switch player.repeatMode {
                            case .off: player.repeatMode = .all
                            case .all: player.repeatMode = .one
                            case .one: player.repeatMode = .off
                            }
                        } label: {
                            Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                                .foregroundStyle(player.repeatMode == .off ? .secondary : Color.accentColor)
                        }.accessibilityLabel("Repeat").accessibilityValue(player.repeatMode.rawValue)
                    }.font(.title3).buttonStyle(.plain)
                    HStack(spacing: 24) {
                        Button {
                            library.change { $0.like(track) }
                        } label: {
                            Image(systemName: library.data.liked.contains(track.id) ? "heart.fill" : "heart")
                        }.accessibilityLabel(library.data.liked.contains(track.id) ? "Unlike" : "Like")
                        Button { sleep = true } label: {
                            Image(systemName: player.sleepUntil == nil ? "moon" : "moon.fill")
                        }.accessibilityLabel("Sleep timer")
                        Menu {
                            ForEach([Float(0.75), 1, 1.25, 1.5, 2], id: \.self) { rate in
                                Button(rate.formatted() + "×") { player.speed = rate }
                            }
                        } label: { Text(player.speed.formatted() + "×").monospacedDigit() }
                        .accessibilityLabel("Playback speed")
                        RoutePicker().frame(width: 42, height: 38).accessibilityLabel("AirPlay")
                    }.buttonStyle(.plain)
                }.padding(.horizontal, 24).padding(.vertical, 14).frame(maxWidth: 500)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var queue: some View {
        List {
            ForEach(Array(player.queue.enumerated()), id: \.offset) { index, track in
                Button { player.select(index) } label: {
                    HStack {
                        Cover(track: track, size: 42)
                        VStack(alignment: .leading) {
                            Text(track.title).foregroundStyle(.primary)
                            Text(track.artist).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if index == player.index { Image(systemName: "waveform").accessibilityLabel("Current track") }
                    }
                }
            }.onDelete(perform: player.remove)
        }.listStyle(.plain)
    }

    private func time(_ seconds: Double) -> String {
        guard seconds.isFinite, (0..<1e9).contains(seconds) else { return "0:00" }
        return String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
    }
}

struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.prioritizesVideoDevices = false
        return view
    }
    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}

struct LyricsView: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    let track: Track
    @State private var lyrics: Lyrics?
    @State private var busy = false
    @State private var failure: String?
    @State private var pickFile = false

    var body: some View {
        VStack {
            if busy { ProgressView("Finding lyrics…").frame(maxHeight: .infinity) }
            else if let lyrics {
                if lyrics.lines.isEmpty {
                    ScrollView { Text(lyrics.raw).frame(maxWidth: .infinity, alignment: .leading).padding(24) }
                } else { timedLyrics(lyrics) }
            } else {
                ContentUnavailableView("Lyrics unavailable", systemImage: "quote.bubble",
                    description: Text(failure ?? "Import a synced LRC or plain-text lyrics file to show it here."))
            }
            Button("Import lyrics", systemImage: "square.and.arrow.down") { pickFile = true }.padding(.bottom)
        }
        .task {
            if let cached = library.data.lyrics[track.id] { lyrics = Lyrics(cached); return }
            busy = true
            defer { busy = false }
            do {
                if let text = try await Catalog.lyrics(for: track), !Task.isCancelled {
                    lyrics = Lyrics(text)
                    library.change { $0.lyrics[track.id] = text }
                }
            } catch { if !Task.isCancelled { failure = error.localizedDescription } }
        }
        .fileImporter(isPresented: $pickFile, allowedContentTypes: [.plainText, UTType(filenameExtension: "lrc") ?? .data]) { result in
            do {
                let url = try result.get()
                let secured = url.startAccessingSecurityScopedResource()
                defer { if secured { url.stopAccessingSecurityScopedResource() } }
                let text = try String(contentsOf: url, encoding: .utf8)
                guard text.nonEmpty != nil else { throw MusicError.invalidData }
                library.change { $0.lyrics[track.id] = text }
                lyrics = Lyrics(text)
            } catch { failure = error.localizedDescription }
        }
    }

    private func timedLyrics(_ lyrics: Lyrics) -> some View {
        let current = lyrics.lines.last(where: { $0.seconds <= player.position })?.id
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 17) {
                    ForEach(lyrics.lines) { line in
                        if !line.text.isEmpty {
                            Button { player.seek(line.seconds) } label: {
                                Text(line.text).font(.title3.weight(line.id == current ? .bold : .medium))
                                    .foregroundStyle(line.id == current ? Color.primary : Color.secondary)
                                    .multilineTextAlignment(.leading)
                            }.buttonStyle(.plain).id(line.id)
                        } else { Color.clear.frame(height: 10).id(line.id) }
                    }
                }.padding(24)
            }
            .onChange(of: current, initial: true) { _, line in
                if let line { withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(line, anchor: .center) } }
            }
        }
    }
}
