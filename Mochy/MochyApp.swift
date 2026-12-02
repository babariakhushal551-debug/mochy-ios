// Mochy Music was created by realidkroo (https://github.com/realidkroo/mochy-music).
import AVKit
import SwiftUI
import UniformTypeIdentifiers

@main
@MainActor
struct MochyApp: App {
    @StateObject private var library: Library
    @StateObject private var player: Player
    @AppStorage("appearance") private var appearance = "System"
    @Environment(\.scenePhase) private var phase

    init() {
        let library = Library()
        _library = StateObject(wrappedValue: library)
        _player = StateObject(wrappedValue: Player(library: library))
    }

    var body: some Scene {
        WindowGroup {
            MochyHome()
                .environmentObject(library)
                .environmentObject(player)
                .tint(Color(red: 0.63, green: 0.34, blue: 0.94))
                .preferredColorScheme(appearance == "Dark" ? .dark : appearance == "Light" ? .light : nil)
                .onChange(of: phase) { _, phase in if phase != .active { player.checkpoint() } }
        }
    }
}

struct MochyHome: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @AppStorage("username") private var username = ""
    @State private var tab = 0
    @State private var showPlayer = false
    @State private var showFiles = false
    @State private var showLink = false
    @State private var showExport = false
    @State private var link = ""
    @State private var busy = false
    @State private var message: String?
    @State private var export = TextDocument(text: "")

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { home }
                .tabItem { Label("Home", systemImage: "house") }.tag(0)
            NavigationStack { SearchScreen().toolbar { importMenu } }
                .tabItem { Label("Search", systemImage: "magnifyingglass") }.tag(1)
            NavigationStack { LibraryScreen().toolbar { importMenu } }
                .tabItem { Label("Library", systemImage: "music.note.house") }.tag(2)
            NavigationStack { SettingsScreen(exportLibrary: exportLibrary) }
                .tabItem { Label("Profile", systemImage: "person.crop.circle") }.tag(3)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let track = player.track {
                HStack(spacing: 12) {
                    Button { showPlayer = true } label: {
                        HStack(spacing: 10) {
                            Cover(track: track, size: 43)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                if !track.artist.isEmpty {
                                    Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("Now playing, \(track.title)")
                    if player.loading {
                        ProgressView().padding(.horizontal, 7)
                    } else {
                        Button(action: player.toggle) {
                            Image(systemName: player.playing ? "pause.fill" : "play.fill").frame(width: 44, height: 44)
                        }.accessibilityLabel(player.playing ? "Pause" : "Play")
                    }
                    Button { player.next() } label: {
                        Image(systemName: "forward.end.fill").frame(width: 38, height: 44)
                    }.accessibilityLabel("Next track")
                }
                .padding(7)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 17))
                .padding(.horizontal, 12)
                .padding(.bottom, 3)
            }
        }
        .sheet(isPresented: $showPlayer) { NowPlayingScreen() }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.audio, .commaSeparatedText], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): importFiles(urls)
            case .failure(let error): message = error.localizedDescription
            }
        }
        .fileExporter(isPresented: $showExport, document: export, contentType: .commaSeparatedText, defaultFilename: "Mochy Library") {
            if case .failure(let error) = $0 { message = error.localizedDescription }
        }
        .alert("Open a track link", isPresented: $showLink) {
            TextField("https://", text: $link).keyboardType(.URL).textInputAutocapitalization(.never)
            Button("Open") { openLink(link) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Paste a YouTube video link or an HTTPS audio URL.") }
        .alert("Mochy", isPresented: Binding(
            get: { message != nil || library.error != nil || player.error != nil },
            set: { if !$0 { message = nil; library.error = nil; player.error = nil } }
        )) {
            if let url = player.track?.webPage, player.error != nil {
                Link("Open original", destination: url)
            }
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? library.error ?? player.error ?? "") }
        .onOpenURL { url in
            if url.isFileURL { importFiles([url]) }
            else if url.scheme == "mochy-ios", let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "url" })?.value { openLink(value) }
        }
    }

    private var home: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    Image(systemName: "waveform").font(.system(size: 31, weight: .semibold))
                    Text(username.nonEmpty.map { "Hi, \($0)" } ?? "Mochy Music")
                        .font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    Text("Your music, in one place").foregroundStyle(.white.opacity(0.9))
                    HStack {
                        Button { tab = 1 } label: { Label("Search", systemImage: "magnifyingglass") }
                        Button { showFiles = true } label: { Label("Import", systemImage: "square.and.arrow.down") }
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
                .background(LinearGradient(colors: [Color(red: 0.40, green: 0.21, blue: 0.66),
                                                     Color(red: 0.25, green: 0.11, blue: 0.45)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 24))
                let recent = recentTracks
                if !recent.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Recently played").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        ForEach(recent) { track in TrackRow(track: track, context: recent) }
                    }
                }
                let saved = Array(library.data.saved.compactMap { library.data.tracks[$0] }.prefix(8))
                if !saved.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("From your library").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        ForEach(saved) { track in TrackRow(track: track, context: saved) }
                    }
                }
            }.padding(18)
        }
        .navigationTitle("Home")
        .toolbar { importMenu }
    }

    private var recentTracks: [Track] {
        var ids = Set<String>()
        return Array(library.data.history.lazy.filter { ids.insert($0.trackID).inserted }
            .compactMap { library.data.tracks[$0.trackID] }.prefix(12))
    }

    @ToolbarContentBuilder private var importMenu: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if busy { ProgressView().accessibilityLabel("Importing") }
            else {
                Menu {
                    Button("Import from Files", systemImage: "square.and.arrow.down") { showFiles = true }
                    Button("Open a track link", systemImage: "link") { link = ""; showLink = true }
                } label: { Label("Add music", systemImage: "plus.circle") }
            }
        }
    }

    private func importFiles(_ urls: [URL]) {
        guard !busy else { return }
        busy = true
        Task {
            var failed: [String] = []
            for url in urls {
                do { try await library.importDocument(url) }
                catch { failed.append("\(url.lastPathComponent) · \(error.localizedDescription)") }
            }
            busy = false
            tab = 2
            if !failed.isEmpty { message = failed.joined(separator: "\n") }
        }
    }

    private func openLink(_ value: String) {
        if let id = youtubeID(value) {
            let track = library.data.tracks["yt:\(id)"]
                ?? Track(id: "yt:\(id)", source: .youtube, title: "YouTube Music", artist: "",
                         artwork: URL(string: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg"))
            player.start(track)
        } else if let url = secureURL(URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines))) {
            player.start(Track(id: "url:\(url.absoluteString)", source: .link,
                               title: url.deletingPathExtension().lastPathComponent.nonEmpty ?? url.host ?? "Audio",
                               artist: url.host ?? "", media: url))
        } else { message = MusicError.invalidURL.localizedDescription }
    }

    private func exportLibrary() {
        export = TextDocument(text: PlaylistCSV.export(library.data))
        showExport = true
    }
}

struct TextDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText, .commaSeparatedText] }
    var text: String
    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents, let text = String(data: data, encoding: .utf8) else {
            throw MusicError.invalidData
        }
        self.text = text
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

struct Cover: View {
    @EnvironmentObject private var library: Library
    let track: Track
    let size: CGFloat

    var body: some View {
        Group {
            if let file = track.filename.flatMap({ library.fileURL($0 + ".cover") }),
               let image = UIImage(contentsOfFile: file.path) {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let url = track.artwork {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                    else { fallback }
                }
            } else { fallback }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size > 80 ? 22 : 8))
        .accessibilityHidden(true)
    }

    private var fallback: some View {
        ZStack {
            LinearGradient(colors: [.purple.opacity(0.65), .indigo.opacity(0.85)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "music.note").font(.system(size: max(15, size * 0.22), weight: .medium)).foregroundStyle(.white)
        }
    }
}

struct TrackRow: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    let track: Track
    var context: [Track] = []
    var removeFromPlaylist: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 10) {
            Button { player.start(track, in: context) } label: {
                HStack(spacing: 11) {
                    Cover(track: track, size: 46)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(track.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(track.subtitle.nonEmpty ?? track.source.rawValue).font(.caption)
                            .foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Menu {
                Button("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") { player.append(track, next: true) }
                Button("Add to queue", systemImage: "text.append") { player.append(track) }
                Button(library.data.liked.contains(track.id) ? "Unlike" : "Like", systemImage: "heart") {
                    library.change { $0.like(track) }
                }
                if library.data.saved.contains(track.id), track.source != .local {
                    Button("Remove from library", systemImage: "bookmark.slash") {
                        library.change { $0.saved.removeAll { $0 == track.id } }
                    }
                } else if !library.data.saved.contains(track.id) {
                    Button("Save to library", systemImage: "bookmark") { library.change { $0.save(track) } }
                }
                if !library.data.playlists.isEmpty {
                    Menu("Add to playlist", systemImage: "music.note.list") {
                        ForEach(library.data.playlists) { playlist in
                            Button(playlist.name) {
                                library.change {
                                    guard let index = $0.playlists.firstIndex(where: { $0.id == playlist.id }),
                                          !$0.playlists[index].tracks.contains(track.id) else { return }
                                    $0.tracks[track.id] = track
                                    $0.playlists[index].tracks.append(track.id)
                                }
                            }
                        }
                    }
                }
                if let removeFromPlaylist {
                    Button("Remove from playlist", systemImage: "minus.circle", role: .destructive, action: removeFromPlaylist)
                }
                if track.source != .local {
                    if library.data.downloads[track.id] != nil {
                        Button("Remove download", systemImage: "trash", role: .destructive) { library.removeDownload(track) }
                    } else {
                        Button("Download", systemImage: "arrow.down.circle") {
                            Task {
                                do { try await library.download(track) }
                                catch { library.error = error.localizedDescription }
                            }
                        }
                    }
                }
                if let page = track.webPage { ShareLink(item: page) }
            } label: {
                Image(systemName: "ellipsis").frame(width: 38, height: 44)
            }.accessibilityLabel("Track options for \(track.title)")
        }
    }
}
