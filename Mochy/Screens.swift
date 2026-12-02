import AVKit
import SwiftUI
import UniformTypeIdentifiers

struct SearchScreen: View {
    @State private var query = ""
    @State private var filter = CatalogFilter.all
    @State private var entries: [CatalogEntry] = []
    @State private var moods: [CatalogMood] = []
    @State private var loading = false
    @State private var error: String?
    @State private var moodError = false

    var body: some View {
        List {
            if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                moodBrowser
                    .listRowInsets(EdgeInsets(top: 5, leading: 20, bottom: 16, trailing: 20))
                    .listRowSeparator(.hidden).listRowBackground(Color.clear)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 7) {
                        ForEach(CatalogFilter.allCases) { option in
                            CategoryChip(title: option.rawValue, selected: filter == option) { filter = option }
                        }
                    }
                }.scrollIndicators(.hidden).listRowSeparator(.hidden).listRowBackground(Color.clear)
                if loading {
                    ProgressView("Searching…").frame(maxWidth: .infinity)
                } else if let error {
                    ContentUnavailableView("Search unavailable", systemImage: "wifi.exclamationmark", description: Text(error))
                } else if entries.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    ForEach(entries) { CatalogEntryRow(entry: $0, tracks: []) }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Search")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Songs, artists, albums, playlists")
        .task(id: SearchRequest(query: query, filter: filter)) { await search() }
        .task { if moods.isEmpty { await loadMoods() } }
    }

    private var moodBrowser: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Moods & moments").font(.title3.bold()).accessibilityAddTraits(.isHeader)
            if moodError {
                Button("Reload moods") { Task { await loadMoods() } }
            } else if moods.isEmpty {
                ProgressView().frame(maxWidth: .infinity).padding(28)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 11)], spacing: 11) {
                ForEach(moods) { mood in
                    let color = Color(red: Double((mood.color >> 16) & 255) / 255,
                                      green: Double((mood.color >> 8) & 255) / 255,
                                      blue: Double(mood.color & 255) / 255)
                    NavigationLink {
                        CollectionScreen(collection: mood.collection)
                    } label: {
                        ZStack(alignment: .bottomLeading) {
                            RoundedRectangle(cornerRadius: 13).fill(
                                LinearGradient(colors: [color.opacity(0.65), color.opacity(0.22)],
                                               startPoint: .topTrailing, endPoint: .bottomLeading)
                            )
                            Text(mood.collection.title).font(.subheadline.bold())
                                .multilineTextAlignment(.leading).padding(13)
                        }.frame(minHeight: 73)
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private func loadMoods() async {
        do {
            let result = try await Catalog.moods()
            guard !Task.isCancelled else { return }
            moods = result
            moodError = result.isEmpty
        } catch { if !Task.isCancelled { moodError = true } }
    }

    private func search() async {
        error = nil
        entries = []
        guard let text = query.nonEmpty else { loading = false; return }
        loading = true
        do {
            try await Task.sleep(for: .milliseconds(285))
            let result = try await Catalog.find(text, filter: filter)
            try Task.checkCancellation()
            entries = result
        } catch {
            guard !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
        if !Task.isCancelled { loading = false }
    }

    private struct SearchRequest: Hashable {
        let query: String
        let filter: CatalogFilter
    }
}

struct CollectionScreen: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    let collection: CatalogCollection
    @State private var page = CatalogPage()
    @State private var loading = true
    @State private var failure: String?
    @State private var saved = false

    private var tracks: [Track] { page.entries.compactMap(\.track) }
    private var entries: [CatalogEntry] { collection.filter == .all ? [] : page.entries }

    var body: some View {
        List {
            if let url = collection.artwork {
                CatalogArtwork(url: url, artist: collection.filter == .artists)
                    .frame(width: 208, height: 208)
                    .clipShape(RoundedRectangle(cornerRadius: collection.filter == .artists ? 104 : 17))
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            if loading {
                ProgressView("Loading music…").frame(maxWidth: .infinity)
            } else if let failure {
                ContentUnavailableView {
                    Label("Couldn’t open this collection", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(failure)
                } actions: {
                    Button("Try again") { Task { await load() } }
                }
            } else if page.sections.isEmpty && page.entries.isEmpty {
                ContentUnavailableView("No music found", systemImage: "music.note.list")
            } else {
                if let first = tracks.first, collection.filter != .all {
                    HStack {
                        Button { player.start(first, in: tracks) } label: { Label("Play", systemImage: "play.fill") }
                            .buttonStyle(.borderedProminent)
                        Button("Shuffle", systemImage: "shuffle") {
                            let mixed = tracks.shuffled()
                            if let first = mixed.first { player.start(first, in: mixed) }
                        }.buttonStyle(.bordered)
                        if collection.filter == .albums || collection.filter == .playlists {
                            Button(saved ? "Saved" : "Save", systemImage: saved ? "checkmark" : "plus") { save() }
                                .buttonStyle(.bordered).disabled(saved)
                        }
                    }.listRowSeparator(.hidden)
                }
                if collection.filter == .artists || collection.filter == .all {
                    ForEach(page.sections) { shelf in
                        CatalogRail(title: shelf.title, entries: shelf.entries)
                            .listRowInsets(EdgeInsets(top: 12, leading: 0, bottom: 10, trailing: 0))
                            .listRowSeparator(.hidden)
                    }
                }
                if collection.filter != .all || page.sections.isEmpty {
                    ForEach(entries.isEmpty ? page.entries : entries) {
                        CatalogEntryRow(entry: $0, tracks: tracks, radio: collection.filter != .albums && collection.filter != .playlists)
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle(collection.title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: collection.id + (collection.params ?? "")) { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        loading = true
        failure = nil
        defer { loading = false }
        do { page = try await Catalog.browsePage(collection) }
        catch { if !Task.isCancelled { failure = error.localizedDescription } }
    }

    private func save() {
        saved = library.change {
            var playlist = Playlist(name: collection.title)
            for track in tracks {
                $0.tracks[track.id] = track
                playlist.tracks.append(track.id)
            }
            $0.playlists.append(playlist)
        }
    }
}

struct LibraryScreen: View {
    @EnvironmentObject private var library: Library
    @State private var query = ""
    @State private var create = false
    @State private var name = ""
    @State private var delete: Playlist?

    var body: some View {
        List {
            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                libraryResults
            } else {
                Section {
                    NavigationLink { TrackList(title: "Liked songs", tracks: tracks(library.data.liked)) } label: {
                        Label("Liked songs", systemImage: "heart")
                    }
                    NavigationLink { TrackList(title: "Saved songs", tracks: tracks(library.data.saved)) } label: {
                        Label("Saved songs", systemImage: "music.note")
                    }
                }
                Section("Playlists") {
                    ForEach(library.data.playlists) { playlist in
                        playlistLink(playlist)
                            .swipeActions { Button("Delete", role: .destructive) { delete = playlist } }
                    }
                    Button("New playlist", systemImage: "plus") { name = ""; create = true }
                }
                Section {
                    NavigationLink {
                        TrackList(title: "Downloads", tracks: tracks(library.data.saved).filter {
                            library.fileURL($0.filename ?? library.data.downloads[$0.id]) != nil
                        })
                    } label: { Label("Downloads", systemImage: "arrow.down.circle") }
                    NavigationLink { HistoryScreen() } label: { Label("History", systemImage: "clock") }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Library")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search your library")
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

    private func playlistLink(_ playlist: Playlist) -> some View {
        NavigationLink { PlaylistScreen(id: playlist.id) } label: {
            Label(playlist.name, systemImage: "music.note.list")
        }
    }

    @ViewBuilder private var libraryResults: some View {
        let value = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let playlists = library.data.playlists.filter { $0.name.localizedCaseInsensitiveContains(value) }
        let ids = library.data.liked + library.data.saved + library.data.playlists.flatMap(\.tracks)
        let matches = tracks(ids).filter {
            ($0.title + " " + $0.subtitle).localizedCaseInsensitiveContains(value)
        }
        var seen = Set<String>()
        let songs = matches.filter { seen.insert($0.id).inserted }
        if playlists.isEmpty && songs.isEmpty {
            ContentUnavailableView.search(text: value)
        } else {
            if !playlists.isEmpty {
                Section("Playlists") {
                    ForEach(playlists) { playlistLink($0) }
                }
            }
            if !songs.isEmpty {
                Section("Songs") {
                    ForEach(songs) { TrackRow(track: $0, context: songs) }
                }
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
    @EnvironmentObject private var player: Player
    @AppStorage("username") private var username = ""
    @AppStorage("appearance") private var appearance = "Dark"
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
            Section("Playback") {
                Toggle("Autoplay similar music", isOn: $player.autoplay)
            }
            Section("About") {
                LabeledContent("Build", value: "Online catalog")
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
                if panel != .player {
                    Picker("Now Playing section", selection: $panel) {
                        ForEach(Panel.allCases, id: \.self) { Text($0.rawValue) }
                    }.pickerStyle(.segmented).padding(.horizontal, 18)
                }
                if let track = player.track {
                    switch panel {
                    case .player: playerBody(track)
                    case .lyrics: LyricsView(track: track).id(track.id)
                    case .queue: queue
                    }
                } else { ContentUnavailableView("Nothing playing", systemImage: "music.note") }
            }
            .background {
                if let track = player.track, panel == .player {
                    GeometryReader { geo in
                        CatalogArtwork(url: track.artwork, artist: false)
                            .frame(width: geo.size.width, height: geo.size.height * 0.78)
                            .clipped().blur(radius: 65)
                            .overlay {
                                LinearGradient(colors: [Color(uiColor: .systemBackground).opacity(0.57),
                                                        Color(uiColor: .systemBackground)],
                                               startPoint: .top, endPoint: .bottom)
                            }
                    }.ignoresSafeArea()
                }
            }
            .navigationTitle("Now playing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    if panel == .queue { EditButton() }
                    else if panel == .player {
                        Menu {
                            ForEach([Float(0.75), 1, 1.25, 1.5, 2], id: \.self) { rate in
                                Button(rate.formatted() + "×") { player.speed = rate }
                            }
                        } label: { Label("Playback speed", systemImage: "ellipsis.circle") }
                    }
                }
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
        GeometryReader { frame in
            ScrollView {
                VStack(spacing: 19) {
                    albumStage(track, height: min(frame.size.height * 0.57, 472))
                    labelsAndProgress(track)
                        .padding(.horizontal, 23)
                    transport
                        .padding(.horizontal, 28)
                    playerTools
                        .padding(.horizontal, 20)
                        .padding(.bottom, 24)
                }
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func albumStage(_ track: Track, height: CGFloat) -> some View {
        GeometryReader { imageFrame in
            let width = imageFrame.size.width
            ZStack(alignment: .bottom) {
                Color(uiColor: .systemBackground)
                CatalogArtwork(url: track.artwork, artist: false)
                    .frame(width: width, height: height)
                    .clipped()
                LinearGradient(colors: [.clear, .clear, Color(uiColor: .systemBackground)],
                               startPoint: .top, endPoint: .bottom)
                    .allowsHitTesting(false)
            }
            .overlay {
                if style == "Compact" {
                    Cover(track: track, size: min(width - 32, 230))
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 40).onEnded { value in
                if value.translation.width < -55 { player.next() }
                else if value.translation.width > 55 { player.previous() }
            })
        }
        .frame(height: max(120, height))
    }

    private func labelsAndProgress(_ track: Track) -> some View {
        VStack(spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(track.title).font(.title2.bold()).lineLimit(2)
                    if !track.artist.isEmpty {
                        Text(track.artist).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    library.change { $0.like(track) }
                } label: {
                    let liked = library.data.liked.contains(track.id)
                    Image(systemName: liked ? "heart.fill" : "heart")
                        .font(.title3)
                        .frame(width: 44, height: 44)
                        .background(.primary.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(library.data.liked.contains(track.id) ? "Unlike" : "Like")
            }
            VStack(spacing: 2) {
                Slider(value: Binding(get: { min(seeking ?? player.position, max(1, player.duration)) },
                                      set: { seeking = $0 }), in: 0...max(1, player.duration)) { editing in
                    if !editing, let seeking { player.seek(seeking); self.seeking = nil }
                }.disabled(player.duration <= 0).accessibilityLabel("Playback position").tint(.primary)
                HStack {
                    Text(time(seeking ?? player.position))
                    Spacer()
                    Text(time(player.duration))
                }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }

    private var transport: some View {
        HStack {
            Button(action: player.previous) {
                Image(systemName: "backward.fill")
                    .font(.system(size: 36, weight: .bold))
                    .frame(maxWidth: .infinity, minHeight: 60)
            }.accessibilityLabel("Previous track")
            Button(action: player.toggle) {
                Group {
                    if player.loading { ProgressView() }
                    else { Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.system(size: 40, weight: .bold)) }
                }.frame(maxWidth: .infinity, minHeight: 64)
            }.accessibilityLabel(player.playing ? "Pause" : "Play")
            Button { player.next() } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 36, weight: .bold))
                    .frame(maxWidth: .infinity, minHeight: 60)
            }.accessibilityLabel("Next track")
        }.buttonStyle(.plain)
    }

    private var playerTools: some View {
        HStack(spacing: 0) {
            Button { player.shuffle.toggle() } label: {
                Image(systemName: "shuffle").foregroundStyle(player.shuffle ? Color.accentColor : .secondary)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }.accessibilityLabel("Shuffle").accessibilityValue(player.shuffle ? "On" : "Off")
            Button {
                switch player.repeatMode {
                case .off: player.repeatMode = .all
                case .all: player.repeatMode = .one
                case .one: player.repeatMode = .off
                }
            } label: {
                Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                    .foregroundStyle(player.repeatMode == .off ? .secondary : Color.accentColor)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }.accessibilityLabel("Repeat").accessibilityValue(player.repeatMode.rawValue)
            Button { panel = .lyrics } label: {
                Image(systemName: "quote.bubble").frame(maxWidth: .infinity, minHeight: 44)
            }.accessibilityLabel("Lyrics")
            Button { panel = .queue } label: {
                Image(systemName: "list.bullet").frame(maxWidth: .infinity, minHeight: 44)
            }.accessibilityLabel("Queue")
            Button { sleep = true } label: {
                Image(systemName: player.sleepUntil == nil ? "moon" : "moon.fill")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }.accessibilityLabel("Sleep timer")
            RoutePicker().frame(width: 39, height: 44).accessibilityLabel("AirPlay")
        }.font(.headline).buttonStyle(.plain)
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
