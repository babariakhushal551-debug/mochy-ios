// Mochy Music was created by realidkroo (https://github.com/realidkroo/mochy-music).
import AVKit
import SwiftUI
import UniformTypeIdentifiers

@main
@MainActor
struct MochyApp: App {
    @StateObject private var library: Library
    @StateObject private var player: Player
    @AppStorage("appearance") private var appearance = "Dark"
    @Environment(\.scenePhase) private var phase

    init() {
        let library = Library()
        _library = StateObject(wrappedValue: library)
        _player = StateObject(wrappedValue: Player(library: library))
    }

    var body: some Scene {
        WindowGroup {
            MochyHome()
                .modifier(LaunchMotion())
                .modifier(MochyMotionScope())
                .environmentObject(library)
                .environmentObject(player)
                .tint(Color(red: 0.73, green: 0.58, blue: 0.96))
                .preferredColorScheme(appearance == "Dark" ? .dark : appearance == "Light" ? .light : nil)
                .onChange(of: phase) { _, phase in if phase != .active { player.checkpoint() } }
        }
    }
}

struct MochyHome: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @Environment(\.mochyMotion) private var motion
    @State private var tab = 0
    @State private var searchFocus = 0
    @State private var lastSearchTap = Date.distantPast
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
            NavigationStack {
                DiscoveryScreen(openSearch: { tab = 1 }, openProfile: openProfile)
                    .toolbar(.hidden, for: .tabBar)
            }
                .tabItem { Label("Home", systemImage: "house") }.tag(0)
            NavigationStack {
                SearchScreen(openProfile: openProfile, requestFocus: searchFocus).toolbar(.hidden, for: .tabBar)
            }
                .tabItem { Label("Search", systemImage: "magnifyingglass") }.tag(1)
            NavigationStack {
                LibraryScreen(openProfile: openProfile, importFiles: { showFiles = true }, openLink: { link = ""; showLink = true })
                    .toolbar(.hidden, for: .tabBar)
            }
                .tabItem { Label("Library", systemImage: "rectangle.stack") }.tag(2)
            NavigationStack { MochyProfileScreen(exportLibrary: exportLibrary).toolbar(.hidden, for: .tabBar) }
                .tabItem { Label("Profile", systemImage: "person.crop.circle") }.tag(3)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 6) {
                miniPlayer
                navigationBar
            }
            .padding(.top, 4).padding(.bottom, 5)
            .background(alignment: .bottom) {
                LinearGradient(colors: [.clear, .black.opacity(0.9)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea(edges: .bottom)
            }
            .foregroundStyle(.white)
            .mochyLaunchRise(3)
            .animation(motion.animate(.spring(response: 0.34, dampingFraction: 0.86)), value: player.track != nil)
        }
        .fullScreenCover(isPresented: $showPlayer) { NowPlayingScreen() }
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
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? library.error ?? player.error ?? "") }
        .onOpenURL { url in
            if url.isFileURL { importFiles([url]) }
            else if url.scheme == "mochy-ios", let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "url" })?.value { openLink(value) }
        }
    }

    private func openProfile() { tab = 3 }

    private var navigationBar: some View {
        GeometryReader { geometry in
            let slot = max(1, (geometry.size.width - 12) / 4)
            HStack(spacing: 0) {
                tabButton("Home", icon: "NavHome", index: 0)
                tabButton("Search", icon: "NavSearch", index: 1)
                tabButton("Library", icon: "NavLibrary", index: 2)
                tabButton("Profile", icon: "NavMochy", index: 3)
            }
            .padding(.horizontal, 6).frame(height: 64)
            .background(alignment: .leading) {
                NavigationHighlight(tab: tab, slot: slot)
                    .allowsHitTesting(false)
            }
            .background(MochyUI.field.opacity(0.93), in: Capsule())
            .overlay { Capsule().strokeBorder(.white.opacity(0.055)).allowsHitTesting(false) }
            .clipShape(Capsule())
            .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { drag in
                guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                tab = Int((max(0, min(slot * 3.999, drag.location.x - 6)) / slot).rounded(.down))
            })
        }
        .frame(height: 64)
        .padding(.horizontal, MochyUI.margin)
    }

    private func tabButton(_ title: String, icon: String, index: Int) -> some View {
        Button {
            if index == 1 {
                let now = Date()
                if tab == 1 && now.timeIntervalSince(lastSearchTap) < 0.45 { searchFocus += 1 }
                lastSearchTap = now
            }
            tab = index
        } label: {
            ZStack {
                MochyGlyph(name: icon, width: index < 2 ? 22 : 24).opacity(tab == index ? 0 : 0.7)
                MochyGlyph(name: icon + "Filled", width: index < 2 ? 22 : 24).opacity(tab == index ? 1 : 0)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .animation(motion.animate(.easeOut(duration: 0.2)), value: tab == index)
        }
        .buttonStyle(MochyPressStyle(scale: 0.85))
        .accessibilityLabel(title)
        .accessibilityIdentifier("tab-\(title.lowercased())")
        .accessibilityAddTraits(tab == index ? .isSelected : [])
    }

    @ViewBuilder private var miniPlayer: some View {
            if let track = player.track {
                HStack(spacing: 9) {
                    Button { showPlayer = true } label: {
                        HStack(spacing: 11) {
                            Cover(track: track, size: 48, width: 78)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title).font(MochyUI.font(13, .semibold)).lineLimit(1)
                                if !track.artist.isEmpty {
                                    Text(track.artist).font(MochyUI.font(11)).foregroundStyle(MochyUI.secondary).lineLimit(1)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("Now playing, \(track.title)")
                    if player.loading {
                        MochyLoadingDots(label: "Loading track").frame(width: 40)
                    } else {
                        Button(action: player.toggle) {
                            MochyPlayGlyph(playing: player.playing, compact: true).frame(width: 40, height: 44)
                        }.accessibilityLabel(player.playing ? "Pause" : "Play")
                    }
                    MochySkipButton(backwards: false, compact: true) { player.next() }
                        .frame(width: 38, height: 44)
                }
                .padding(.horizontal, 8).frame(minHeight: 64)
                .background(MochyUI.tile.opacity(0.96), in: RoundedRectangle(cornerRadius: 19))
                .overlay { RoundedRectangle(cornerRadius: 19).strokeBorder(.white.opacity(0.04)) }
                .simultaneousGesture(DragGesture(minimumDistance: 38).onEnded { gesture in
                    if gesture.translation.height < -47, abs(gesture.translation.height) > abs(gesture.translation.width) {
                        showPlayer = true
                    } else if gesture.translation.width < -45 { player.next() }
                    else if gesture.translation.width > 45 { player.previous() }
                })
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .accessibilityIdentifier("miniplayer")
                .padding(.horizontal, MochyUI.margin)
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
            player.startRadio(track)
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
    @AppStorage(CoverRounding.key) private var rounding = CoverRounding.standard
    let track: Track
    let size: CGFloat
    var width: CGFloat? = nil

    var body: some View {
        Group {
            if let file = track.filename.flatMap({ library.fileURL($0 + ".cover") }),
               let image = UIImage(contentsOfFile: file.path) {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let url = track.artwork {
                RemoteArtwork(url: url, pixels: size > 160 ? 900 : size > 70 ? 380 : 240) { fallback }
            } else { fallback }
        }
        .frame(width: width ?? size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: CoverRounding.radius(rounding, scale: size > 80 ? 1 : 0.56, cap: size > 80 ? 45 : 20)))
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
    var radio = false
    var removeFromPlaylist: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 10) {
            Button { if radio { player.startRadio(track) } else { player.start(track, in: context) } } label: {
                HStack(spacing: 11) {
                    Cover(track: track, size: 39)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(track.title).font(MochyUI.font(15, .semibold)).lineLimit(1)
                        Text(track.subtitle.nonEmpty ?? "Track").font(MochyUI.font(12))
                            .foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Menu {
                Button("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") { player.append(track, next: true) }
                Button("Add to queue", systemImage: "text.append") { player.append(track) }
                if track.source == .youtube || track.source == .saavn {
                    Button("Start radio", systemImage: "dot.radiowaves.left.and.right") { player.startRadio(track) }
                    Button("Don’t recommend this song", systemImage: "hand.thumbsdown") {
                        library.change {
                            var hidden = $0.hiddenTracks ?? []
                            hidden.insert(track.id)
                            $0.hiddenTracks = hidden
                        }
                    }
                }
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
