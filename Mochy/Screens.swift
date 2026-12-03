import AVKit
import SwiftUI
import UniformTypeIdentifiers

struct SearchScreen: View {
    var openProfile: () -> Void
    var requestFocus: Int
    @Environment(\.mochyMotion) private var motion
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @AppStorage("pauseSearchHistory") private var pauseHistory = false
    @State private var query = ""
    @State private var submitted = ""
    @State private var focused = false
    @State private var dismissFocus = 0
    @State private var suggestions = Catalog.SearchSuggestions()
    @State private var filter = CatalogFilter.all
    @State private var entries: [CatalogEntry] = []
    @State private var moods: [CatalogMood] = []
    @State private var loading = false
    @State private var error: String?
    @State private var moodError = false
    private var collapsedHeader: Bool { focused || query.nonEmpty != nil }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                MochyScreenHeader(title: "Search") { ProfileAvatar(action: openProfile) }
                    .frame(height: collapsedHeader ? 0 : 62, alignment: .bottom)
                    .opacity(collapsedHeader ? 0 : 1)
                    .clipped()
                    .accessibilityHidden(collapsedHeader)
                    .animation(motion.animate(.timingCurve(0.57, 0.53, 0, 1, duration: 0.9)),
                               value: collapsedHeader)
                MochySearchField(placeholder: "Search for tracks, albums, lyrics…", identifier: "catalog-search",
                                 text: $query, requestFocus: requestFocus, dismissFocus: dismissFocus,
                                 onFocusChanged: { focused = $0 }, submit: commitSearch)
                    .padding(.horizontal, MochyUI.margin)
                if focused || (query.nonEmpty != nil && submitted != query.nonEmpty) {
                    suggestionRows
                } else if query.nonEmpty == nil {
                    moodBrowser
                } else {
                    searchResults
                }
            }
            .padding(.top, 18)
            .padding(.bottom, 18)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .foregroundStyle(.white)
        .background(MochyUI.page.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task(id: SearchRequest(query: submitted, filter: filter)) { await search() }
        .task(id: SuggestionRequest(query: query, showing: focused || (query.nonEmpty != nil && submitted != query.nonEmpty))) {
            await loadSuggestions()
        }
        .task { if moods.isEmpty { await loadMoods() } }
    }

    @ViewBuilder private var suggestionRows: some View {
        let recent = (library.data.recentSearches ?? []).filter {
            query.nonEmpty == nil || $0.localizedCaseInsensitiveContains(query)
        }
        VStack(alignment: .leading, spacing: 9) {
            if !recent.isEmpty {
                MochySectionHeading(title: "Search history")
                ForEach(recent.prefix(10), id: \.self) { term in suggestionRow(term, recent: true) }
            }
            if !suggestions.queries.isEmpty {
                MochySectionHeading(title: "Suggestions")
                ForEach(suggestions.queries.prefix(10), id: \.self) { term in suggestionRow(term, recent: false) }
            }
            ForEach(suggestions.recommendations.prefix(6)) { entry in
                CatalogEntryRow(entry: entry, tracks: []).frame(minHeight: 62)
            }
            if let term = query.nonEmpty, suggestions.queries.isEmpty {
                Button("Search for \(term)") { commitSearch(term) }
                    .font(MochyUI.font(15, .semibold)).padding(.vertical, 8)
            }
        }.padding(MochyUI.margin)
    }

    private func suggestionRow(_ term: String, recent: Bool) -> some View {
        HStack(spacing: 15) {
            Button { commitSearch(term) } label: {
                Label(term, systemImage: recent ? "clock.arrow.circlepath" : "magnifyingglass")
                    .font(MochyUI.font(15)).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
            Button {
                if recent { library.change { $0.recentSearches?.removeAll { $0 == term } } }
                else { query = term }
            } label: {
                Image(systemName: recent ? "xmark" : "arrow.up.left")
                    .frame(width: 42, height: 44)
            }.buttonStyle(.plain)
                .accessibilityLabel(recent ? "Remove \(term) from history" : "Fill search with \(term)")
        }
    }

    private func commitSearch(_ value: String) {
        guard let text = value.nonEmpty else { return }
        query = text
        focused = false
        dismissFocus += 1
        if let url = URL(string: text), url.scheme != nil, let id = youtubeID(text) {
            submitted = ""
            query = ""
            let fallback = Track(id: "yt:\(id)", source: .youtube, title: "YouTube Music", artist: "",
                                 artwork: URL(string: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg"))
            player.startRadio(library.data.tracks[fallback.id] ?? fallback)
        } else {
            submitted = text
            filter = .all
        }
        if !pauseHistory {
            library.change {
                let prior = ($0.recentSearches ?? []).filter { $0.caseInsensitiveCompare(text) != .orderedSame }
                $0.recentSearches = Array(([text] + prior).prefix(40))
            }
        }
    }

    private func loadSuggestions() async {
        suggestions = Catalog.SearchSuggestions()
        guard focused || (query.nonEmpty != nil && submitted != query.nonEmpty), let input = query.nonEmpty else { return }
        do {
            try await Task.sleep(for: .milliseconds(250))
            let result = try await Catalog.suggestions(for: input)
            guard !Task.isCancelled else { return }
            suggestions = result
        } catch {}
    }

    @ViewBuilder private var moodBrowser: some View {
        if moodError {
            Button("Reload moods") { Task { await loadMoods() } }
                .font(MochyUI.font(15, .semibold)).padding(24)
        } else if moods.isEmpty {
            MochyLoadingDots(label: "Loading moods").frame(maxWidth: .infinity).frame(height: 220)
        }
        ForEach(groups, id: \.self) { group in
            VStack(alignment: .leading, spacing: 15) {
                MochySectionHeading(title: group, divider: true)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(moods.filter { $0.group == group }) { mood in
                        NavigationLink {
                            CollectionScreen(collection: mood.collection)
                        } label: { AndroidMoodTile(mood: mood) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(mood.collection.title)
                    }
                }
            }
            .padding(.horizontal, MochyUI.margin)
            .padding(.top, 27)
        }
    }

    private var groups: [String] {
        var unique = Set<String>()
        return moods.map(\.group).filter { unique.insert($0).inserted }
    }

    @ViewBuilder private var searchResults: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(CatalogFilter.allCases) { option in
                    CategoryChip(title: option.rawValue, selected: filter == option) { filter = option }
                }
            }
            .padding(.horizontal, MochyUI.margin)
        }
        .scrollIndicators(.hidden)
        .padding(.vertical, 17)

        if loading {
            MochyLoadingDots(label: "Searching").frame(maxWidth: .infinity).frame(height: 110)
        } else if let error {
            Text(error).font(MochyUI.font(14)).foregroundStyle(MochyUI.secondary).padding(MochyUI.margin)
        } else if entries.isEmpty {
            Text("No results for \(query)").font(MochyUI.font(14)).foregroundStyle(MochyUI.secondary).padding(MochyUI.margin)
        } else {
            ForEach(entries) { entry in
                CatalogEntryRow(entry: entry, tracks: [])
                    .frame(minHeight: 62)
                    .padding(.horizontal, MochyUI.margin)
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
        guard let text = submitted.nonEmpty else { loading = false; return }
        loading = true
        do {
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

    private struct SuggestionRequest: Hashable {
        let query: String
        let showing: Bool
    }
}

private struct AndroidMoodTile: View {
    let mood: CatalogMood
    @State private var artwork: [URL] = []

    var body: some View {
        GeometryReader { geometry in
            let tilesFit = geometry.size.width >= 130
            ZStack(alignment: .leading) {
                MochyUI.tile
                LinearGradient(colors: [tint.opacity(0.55), tint.opacity(0.16)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                if tilesFit {
                    ZStack(alignment: .topLeading) {
                        if let second = artwork.dropFirst().first {
                            cover(second, size: 44).rotationEffect(.degrees(-24)).offset(x: 1, y: 16)
                        }
                        if let first = artwork.first {
                            cover(first, size: 48).rotationEffect(.degrees(-6)).offset(x: 28, y: 25)
                        }
                    }
                    .frame(width: 84, height: 76)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, 2)
                }
                Text(mood.collection.title)
                    .font(MochyUI.font(15, .semibold)).lineLimit(2)
                    .foregroundStyle(.white)
                    .padding(.leading, 14).padding(.trailing, tilesFit ? 70 : 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
        }
        .frame(height: 76)
        .task(id: mood.id) {
            artwork = await MoodArtwork.shared.covers(for: mood)
        }
    }

    private var tint: Color {
        let value = mood.color
        if value & 0xFFFFFF == 0 { return Color(hex: 0x3A3A44) }
        func lift(_ v: UInt32) -> Double {
            let channel = Double(v & 255)
            return max(40, min(220, channel + (170 - channel) * 0.45)) / 255
        }
        return Color(red: lift(value >> 16), green: lift(value >> 8), blue: lift(value))
    }

    private func cover(_ url: URL, size: CGFloat) -> some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image { image.resizable().scaledToFill() }
            else { Color.clear }
        }.frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .shadow(color: .black.opacity(0.23), radius: 4, x: 0, y: 2)
            .accessibilityHidden(true)
    }
}

private actor MoodArtwork {
    static let shared = MoodArtwork()
    private var cached: [String: [URL]] = [:]
    private var requests: [String: Task<[URL], Never>] = [:]
    private var permits = 3
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func covers(for mood: CatalogMood) async -> [URL] {
        if let result = cached[mood.id] { return result }
        if let request = requests[mood.id] { return await request.value }
        let request = Task {
            await acquire()
            defer { release() }
            guard let page = try? await Catalog.browsePage(mood.collection) else { return [URL]() }
            var seen = Set<URL>()
            let entries = page.sections.flatMap(\.entries) + page.entries
            let unique = entries.compactMap(\.artwork).filter { seen.insert($0).inserted }
            return Array(unique.prefix(2))
        }
        requests[mood.id] = request
        let result = await request.value
        requests[mood.id] = nil
        if !result.isEmpty { cached[mood.id] = result }
        return result
    }

    private func acquire() async {
        if permits > 0 { permits -= 1; return }
        await withCheckedContinuation { waiting.append($0) }
    }

    private func release() {
        if waiting.isEmpty { permits += 1 }
        else { waiting.removeFirst().resume() }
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
    private var listContext: Bool { collection.filter == .albums || collection.filter == .playlists }

    var body: some View {
        MochyDetailSurface(title: collection.title, detail: collection.detail, artwork: collection.artwork,
                           followsPlaylistAppearance: listContext) {
            if let first = tracks.first, collection.filter != .all {
                HStack(spacing: 9) {
                    MochyDetailActions(play: { player.start(first, in: tracks) }, shuffle: {
                        let mixed = tracks.shuffled()
                        if let item = mixed.first { player.start(item, in: mixed) }
                    })
                    if listContext {
                        Button(action: save) {
                            Image(systemName: saved ? "checkmark" : "plus")
                                .font(.system(size: 16, weight: .semibold))
                                .frame(width: 42, height: 42).background(.white.opacity(0.13), in: Circle())
                        }.buttonStyle(.plain).disabled(saved).accessibilityLabel(saved ? "Saved" : "Save")
                    }
                }
            }
        } content: {
            if loading {
                MochyLoadingDots(label: "Loading music").frame(maxWidth: .infinity).frame(height: 100)
            } else if let failure {
                VStack(alignment: .leading, spacing: 10) {
                    Text(failure).font(MochyUI.font(14)).foregroundStyle(MochyUI.secondary)
                    Button("Try again") { Task { await load() } }.font(MochyUI.font(14, .semibold))
                }.padding(MochyUI.margin)
            } else if page.sections.isEmpty && page.entries.isEmpty {
                Text("No music found").font(MochyUI.font(14)).foregroundStyle(MochyUI.secondary)
                    .padding(MochyUI.margin)
            } else {
                if !listContext {
                    ForEach(page.sections) { shelf in
                        CatalogRail(title: shelf.title, entries: shelf.entries).padding(.vertical, 10)
                    }
                }
                if listContext || page.sections.isEmpty {
                    ForEach(page.entries) {
                        CatalogEntryRow(entry: $0, tracks: tracks, radio: !listContext)
                            .frame(minHeight: 57).padding(.horizontal, MochyUI.margin)
                    }
                }
            }
        }
        .task(id: collection.id + (collection.params ?? "")) { await load() }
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
    @State private var selected = Shelf.all
    @State private var create = false
    @State private var name = ""
    @State private var delete: Playlist?
    @State private var showImport = false
    var openProfile: () -> Void
    var importFiles: () -> Void
    var openLink: () -> Void

    private enum Shelf: String, CaseIterable, Identifiable {
        case all = "All", local = "Local", cached = "Cached", history = "History", genres = "Genres", imported = "Imported"
        var id: Self { self }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 15) {
                VStack(spacing: 0) {
                    MochyScreenHeader(title: "Library") { ProfileAvatar(action: openProfile) }
                    MochySearchField(placeholder: prompt, identifier: "library-search", text: $query)
                        .padding(.horizontal, MochyUI.margin)
                }
                tabs.padding(.top, 15)
                VStack(alignment: .leading, spacing: 14) {
                    if let term = query.nonEmpty {
                        libraryResults(term)
                    } else {
                        shelfContent
                    }
                }.padding(.horizontal, MochyUI.margin)
            }.padding(.top, 18).padding(.bottom, 16)
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollIndicators(.hidden)
        .foregroundStyle(.white)
        .background(MochyUI.page.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .confirmationDialog("Import your music here!", isPresented: $showImport, titleVisibility: .visible) {
            Button("Import files or playlist CSV") { importFiles() }
            Button("Open a track link") { openLink() }
            Button("New playlist") { presentCreate() }
        }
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

    private var prompt: String {
        switch selected {
        case .local: return "Search local music"
        case .cached: return "Search cached music"
        default: return "Search your library"
        }
    }

    private var tabs: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 4) {
                ForEach(Shelf.allCases) { shelf in
                    Button { selected = shelf } label: {
                        Text(shelf.rawValue).font(MochyUI.font(12, .medium, relative: .caption))
                            .fixedSize().padding(.horizontal, 12).frame(minHeight: 32)
                            .background(Color(hex: selected == shelf ? 0x3D3D41 : 0x232326), in: Capsule())
                    }.buttonStyle(.plain).accessibilityAddTraits(selected == shelf ? .isSelected : [])
                }
            }
            .padding(3).background(Color(hex: 0x161618), in: Capsule())
            .padding(.horizontal, MochyUI.margin)
        }.scrollIndicators(.hidden)
    }

    @ViewBuilder private var shelfContent: some View {
        switch selected {
        case .all:
            importCard
            if library.data.liked.isEmpty && library.data.saved.isEmpty && library.data.playlists.isEmpty {
                shelfEmpty("Nothing here yet. Import your music above to fill your library.", height: 120)
            } else {
                let saved = tracks(library.data.saved)
                let liked = tracks(library.data.liked)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 9) {
                    libraryTile("Liked songs", icon: "heart.fill", tracks: liked)
                    libraryTile("Songs", icon: "music.note", tracks: saved)
                    libraryTile("Artists", icon: "person.crop.circle", tracks: saved, group: .artists)
                    libraryTile("Albums", icon: "square.stack", tracks: saved, group: .albums)
                }
                playlistSection(library.data.playlists)
            }
        case .local:
            let local = tracks(library.data.saved).filter { $0.source == .local }
            if local.isEmpty {
                Button(action: importFiles) {
                    MochyPageCard(title: "Import from this phone", detail: "Add music from Files", icon: "folder")
                }.buttonStyle(.plain)
                shelfEmpty("Your local music will appear here.")
            } else {
                libraryTile("Local songs", icon: "music.note", tracks: local)
                rows(local)
            }
        case .cached:
            let cached = tracks(library.data.saved).filter { library.fileURL(library.data.downloads[$0.id]) != nil }
            if cached.isEmpty { shelfEmpty("No cached music yet.") }
            else { rows(cached) }
        case .history:
            NavigationLink { HistoryScreen() } label: {
                MochyPageCard(title: "History", detail: "Your listening activity", icon: "clock")
            }.buttonStyle(.plain)
            let recent = tracks(library.data.history.map(\.trackID))
            if recent.isEmpty { shelfEmpty("Music you play will appear here.") }
            else { rows(recent) }
        case .genres:
            shelfEmpty("Genres from your library will appear here.")
        case .imported:
            importCard
            let imported = library.data.playlists.filter { $0.imported == true }
            if imported.isEmpty { shelfEmpty("Imported playlists will appear here.") }
            else { playlistSection(imported) }
        }
    }

    private var importCard: some View {
        Button { showImport = true } label: {
            VStack(alignment: .leading, spacing: 13) {
                LibraryProviderMarquee()
                Text("Import your music here!").font(MochyUI.font(19, .semibold, relative: .headline)).tracking(-0.45)
            }
            .padding(.leading, 20).padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(MochyUI.tile)
            .clipShape(RoundedRectangle(cornerRadius: 24))
        }
        .buttonStyle(.plain).accessibilityIdentifier("library-import")
        .accessibilityLabel("Import your music here!")
    }

    private func shelfEmpty(_ title: String, height: CGFloat = 92) -> some View {
        Text(title).font(MochyUI.font(12)).foregroundStyle(MochyUI.secondary).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: height)
    }

    private func playlistSection(_ playlists: [Playlist]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                MochySectionHeading(title: "Playlists")
                Button(action: presentCreate) {
                    Image(systemName: "plus").frame(width: 42, height: 42)
                }.buttonStyle(.plain).accessibilityLabel("New playlist")
            }
            ForEach(playlists) { playlist in
                NavigationLink { PlaylistScreen(id: playlist.id) } label: { playlistLabel(playlist) }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Delete playlist", role: .destructive) { delete = playlist }
                    }
            }
        }
    }

    private func playlistLabel(_ playlist: Playlist) -> some View {
        HStack(spacing: 13) {
            if let song = playlist.tracks.first.flatMap({ library.data.tracks[$0] }) {
                Cover(track: song, size: 52)
            } else {
                Image(systemName: "music.note.list").frame(width: 52, height: 52)
                    .background(MochyUI.tileHigh, in: RoundedRectangle(cornerRadius: 9))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(playlist.name).font(MochyUI.font(15, .semibold)).lineLimit(1)
                Text("\(playlist.tracks.count) songs").font(MochyUI.font(12)).foregroundStyle(MochyUI.secondary)
            }
            Spacer()
        }.contentShape(Rectangle())
    }

    private func libraryTile(_ title: String, icon: String, tracks: [Track], group: CatalogFilter? = nil) -> some View {
        NavigationLink {
            if let group { GroupedLibrary(title: title, tracks: tracks, group: group) }
            else { TrackList(title: title, tracks: tracks) }
        } label: {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 17).fill(MochyUI.tileHigh)
                if let artwork = tracks.first?.artwork {
                    CatalogArtwork(url: artwork, artist: false)
                        .frame(width: 62, height: 62).clipShape(RoundedRectangle(cornerRadius: 9))
                        .rotationEffect(.degrees(9))
                        .frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 7)
                        .opacity(0.66)
                }
                VStack(alignment: .leading, spacing: 9) {
                    Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                    Text(title).font(MochyUI.font(15, .semibold))
                }.padding(13)
            }.frame(minHeight: 88)
            .clipShape(RoundedRectangle(cornerRadius: 17))
        }.buttonStyle(.plain)
    }

    @ViewBuilder private func libraryResults(_ term: String) -> some View {
        let playlists = library.data.playlists.filter { $0.name.localizedCaseInsensitiveContains(term) }
        let ids = library.data.liked + library.data.saved + library.data.playlists.flatMap(\.tracks)
        let matches = tracks(ids).filter { ($0.title + " " + $0.subtitle).localizedCaseInsensitiveContains(term) }
        if playlists.isEmpty && matches.isEmpty {
            shelfEmpty("No results for \(term)")
        } else {
            if !playlists.isEmpty { playlistSection(playlists) }
            if !matches.isEmpty {
                MochySectionHeading(title: "Songs")
                rows(matches)
            }
        }
    }

    private func rows(_ entries: [Track]) -> some View {
        ForEach(entries) { TrackRow(track: $0, context: entries).frame(minHeight: 60) }
    }

    private func tracks(_ ids: [String]) -> [Track] {
        var seen = Set<String>()
        return ids.filter { seen.insert($0).inserted }.compactMap { library.data.tracks[$0] }
    }

    private func presentCreate() {
        name = ""
        create = true
    }
}

private struct GroupedLibrary: View {
    let title: String
    let tracks: [Track]
    let group: CatalogFilter

    var body: some View {
        let groups = Dictionary(grouping: tracks) { track in group == .albums ? track.album ?? "" : track.artist }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 11) {
                ForEach(groups.keys.filter { !$0.isEmpty }.sorted(), id: \.self) { name in
                    if let items = groups[name] {
                        NavigationLink { TrackList(title: name, tracks: items) } label: {
                            MochyPageCard(title: name, detail: "\(items.count) songs",
                                          icon: group == .albums ? "square.stack" : "person.crop.circle")
                        }.buttonStyle(.plain)
                    }
                }
            }.padding(MochyUI.margin)
        }.background(MochyUI.page.ignoresSafeArea()).navigationTitle(title)
    }
}

struct TrackList: View {
    @EnvironmentObject private var player: Player
    let title: String
    let tracks: [Track]

    var body: some View {
        MochyDetailSurface(title: title, detail: "\(tracks.count) songs") {
            if let first = tracks.first {
                MochyDetailActions(play: { player.start(first, in: tracks) }, shuffle: {
                    let mixed = tracks.shuffled()
                    if let item = mixed.first { player.start(item, in: mixed) }
                })
            }
        } content: {
            if tracks.isEmpty {
                Text("No tracks yet").font(MochyUI.font(14)).foregroundStyle(MochyUI.secondary).padding(MochyUI.margin)
            } else {
                ForEach(tracks) { TrackRow(track: $0, context: tracks).frame(minHeight: 57).padding(.horizontal, MochyUI.margin) }
            }
        }
    }
}

struct PlaylistScreen: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    let id: UUID
    @State private var rename = false
    @State private var editing = false
    @State private var name = ""

    private var playlist: Playlist? { library.data.playlists.first { $0.id == id } }
    private var tracks: [Track] { playlist?.tracks.compactMap { library.data.tracks[$0] } ?? [] }

    var body: some View {
        MochyDetailSurface(title: playlist?.name ?? "Playlist", detail: "\(tracks.count) songs",
                           artwork: tracks.first?.artwork, followsPlaylistAppearance: true) {
            HStack(spacing: 9) {
                if let first = tracks.first {
                    MochyDetailActions(play: { player.start(first, in: tracks) }, shuffle: {
                        let mixed = tracks.shuffled()
                        if let item = mixed.first { player.start(item, in: mixed) }
                    })
                }
                Menu {
                    Button("Rename", systemImage: "pencil") { name = playlist?.name ?? ""; rename = true }
                    if !tracks.isEmpty { Button("Edit order", systemImage: "line.3.horizontal") { editing = true } }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 42, height: 42)
                        .background(.white.opacity(0.13), in: Circle())
                }.buttonStyle(.plain).accessibilityLabel("Playlist options")
            }
        } content: {
            if tracks.isEmpty {
                Text("Use a track’s menu to add it here.")
                    .font(MochyUI.font(14)).foregroundStyle(MochyUI.secondary).padding(MochyUI.margin)
            } else {
                ForEach(tracks) { track in
                    TrackRow(track: track, context: tracks) {
                        library.change {
                            if let index = $0.playlists.firstIndex(where: { $0.id == id }) {
                                $0.playlists[index].tracks.removeAll { $0 == track.id }
                            }
                        }
                    }.frame(minHeight: 57).padding(.horizontal, MochyUI.margin)
                }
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
        .sheet(isPresented: $editing) {
            NavigationStack {
                List {
                    ForEach(tracks) { Text($0.title).font(MochyUI.font(15)) }
                        .onMove { source, target in
                            library.change {
                                if let index = $0.playlists.firstIndex(where: { $0.id == id }) {
                                    $0.playlists[index].tracks.move(fromOffsets: source, toOffset: target)
                                }
                            }
                        }
                }.navigationTitle("Edit order")
                    .environment(\.editMode, .constant(.active))
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { editing = false } } }
            }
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

struct NowPlayingScreen: View {
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.mochyMotion) private var motion
    private var reduceMotion: Bool { !motion.enabled }
    @AppStorage("playerStyle") private var style = "Artwork"
    @AppStorage(CustomisationPreference.elementBlur) private var elementBlur = true
    @AppStorage(CustomisationPreference.playerStatusBar) private var statusBarShown = false
    @AppStorage(CustomisationPreference.swipeDownAnywhere) private var swipeDownAnywhere = false
    @State private var panel = Panel.player
    @GestureState private var artworkDrag: CGFloat = 0
    @GestureState private var pagePull: CGFloat = 0
    @State private var cardTransition = true
    @State private var seeking: Double?
    @State private var sleep = false
    @Namespace private var playerPageMotion
    private enum Panel: Int, CaseIterable { case player, lyrics, queue }

    var body: some View {
        GeometryReader { frame in
            ZStack(alignment: .top) {
                AmbientBackdrop(track: player.track).ignoresSafeArea()
                if let track = player.track {
                    switch panel {
                    case .player:
                        flagship(track, frame: frame).transition(.opacity)
                    case .lyrics, .queue:
                        playerPage(track, title: panel == .lyrics ? "Lyrics" : "Queue") {
                            if panel == .lyrics {
                                LyricsView(track: track).id(track.id).transition(.opacity)
                            } else {
                                queue.transition(.opacity)
                            }
                        }
                        .transition(pageTransition)
                    }
                }
                Button {
                    if panel == .player { dismiss() } else { show(.player) }
                } label: {
                    Capsule().fill(Color.white.opacity(0.28)).frame(width: 58, height: 4)
                        .frame(width: 80, height: 35).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(panel == .player ? "Close player" : "Back to player")
                .accessibilityIdentifier("close-player")
                .padding(.top, 0)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .simultaneousGesture(DragGesture(minimumDistance: 39).onEnded { drag in
                let canDismissHere = drag.startLocation.y < 85 || (swipeDownAnywhere && panel == .player)
                if canDismissHere, drag.translation.height > 75, abs(drag.translation.width) < 44 {
                    if panel == .player { dismiss() } else { show(.player) }
                }
            })
        }
        .statusBarHidden(!statusBarShown)
        .confirmationDialog("Sleep timer", isPresented: $sleep) {
            ForEach([5, 15, 30, 45, 60], id: \.self) { value in
                Button("\(value) minutes") { player.setSleepTimer(value) }
            }
            if player.sleepUntil != nil { Button("Turn off timer", role: .destructive) { player.setSleepTimer(nil) } }
            Button("Cancel", role: .cancel) {}
        }
        .onChange(of: player.track?.id) { _, _ in seeking = nil }
    }

    private var pageTransition: AnyTransition {
        guard cardTransition && !reduceMotion else { return .opacity }
        let movement = AnyTransition.offset(y: 28).combined(with: .opacity)
        return elementBlur ? movement.combined(with: .elementFocus(radius: 8)) : movement
    }

    private func flagship(_ track: Track, frame: GeometryProxy) -> some View {
        let totalHeight = frame.size.height + frame.safeAreaInsets.top + frame.safeAreaInsets.bottom
        let artHeight = max(225, min(585, totalHeight * 0.54))
        return ScrollView {
            VStack(spacing: 0) {
                artwork(track, height: artHeight)
                labelsAndProgress(track)
                    .padding(.horizontal, 32)
                    .padding(.top, -2)
                transport
                    .padding(.horizontal, 34)
                    .padding(.top, max(20, totalHeight * 0.069))
                    .padding(.bottom, max(37, totalHeight * 0.08))
                pagesCard(track)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 10)
            }
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .ignoresSafeArea(edges: .top)
    }

    private func artwork(_ track: Track, height: CGFloat) -> some View {
        GeometryReader { frame in
            ZStack {
                ZStack {
                    if let filename = track.filename,
                       let path = library.fileURL(filename + ".cover"), let image = UIImage(contentsOfFile: path.path) {
                        Image(uiImage: image).resizable().interpolation(.high).scaledToFill()
                    } else {
                        CatalogArtwork(url: track.artwork, artist: false, pixels: 1200)
                    }
                }
                .id(track.id)
                .frame(width: frame.size.width, height: frame.size.height)
                .clipped()
                .transition(.opacity)
                .offset(x: reduceMotion ? 0 : artworkDrag * 0.32)
                .animation(motion.animate(.easeInOut(duration: 0.33)), value: track.id)
                .matchedGeometryEffect(id: "artwork", in: playerPageMotion)
                LinearGradient(stops: [.init(color: .black.opacity(0.34), location: 0),
                                       .init(color: .clear, location: 0.22),
                                       .init(color: .clear, location: 0.63),
                                       .init(color: Color(hex: 0x1B1924).opacity(0.94), location: 0.99)],
                               startPoint: .top, endPoint: .bottom)
                    .allowsHitTesting(false)
                if style == "Compact" { Cover(track: track, size: min(max(1, frame.size.width - 48), 235)) }
            }
            .clipped()
            .contentShape(Rectangle())
            .simultaneousGesture(DragGesture(minimumDistance: 18)
                .updating($artworkDrag) { drag, state, _ in
                    if abs(drag.translation.width) > abs(drag.translation.height) {
                        state = min(130, max(-130, drag.translation.width))
                    }
                }
                .onEnded { drag in
                    guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                    if drag.translation.width < -56 { player.next() }
                    else if drag.translation.width > 56 { player.previous() }
                })
        }
        .frame(height: height)
        .accessibilityIdentifier("flagship-artwork")
    }

    private func labelsAndProgress(_ track: Track) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title).font(MochyUI.font(23, .bold, relative: .title2)).tracking(-0.7).lineLimit(1)
                        .accessibilityIdentifier("flagship-track-title")
                    if !track.artist.isEmpty {
                        Text(track.artist).font(MochyUI.font(16)).foregroundStyle(.white.opacity(0.73)).lineLimit(1)
                    }
                }
                .id(track.id)
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(.opacity.combined(with: .offset(y: 7))
                    .combined(with: elementBlur ? .elementFocus(radius: 5) : .identity))
                .animation(motion.animate(.easeInOut(duration: 0.28)), value: track.id)
                .matchedGeometryEffect(id: "title-block", in: playerPageMotion)
                Button { library.change { $0.like(track) } } label: {
                    let liked = library.data.liked.contains(track.id)
                    Image(systemName: liked ? "heart.fill" : "heart")
                        .font(.system(size: 16, weight: .medium)).frame(width: 34, height: 34)
                        .background(.white.opacity(0.14), in: Circle()).frame(minWidth: 40, minHeight: 42)
                }.buttonStyle(.plain).accessibilityLabel(library.data.liked.contains(track.id) ? "Unlike" : "Like")
                Menu {
                    Button("Lyrics") { show(.lyrics) }
                    Button("Queue") { show(.queue) }
                    Button(player.shuffle ? "Turn shuffle off" : "Shuffle") { player.shuffle.toggle() }
                    Button("Repeat \(player.repeatMode.rawValue)") { cycleRepeat() }
                    Button("Sleep timer") { sleep = true }
                    Menu("Playback speed") {
                        ForEach([Float(0.75), 1, 1.25, 1.5, 2], id: \.self) { rate in
                            Button(rate.formatted() + "×") { player.speed = rate }
                        }
                    }
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 13, weight: .semibold)).frame(width: 34, height: 34)
                        .background(.white.opacity(0.14), in: Circle()).frame(minWidth: 40, minHeight: 42)
                }.buttonStyle(.plain).accessibilityLabel("Playback options")
            }
            VStack(spacing: 1) {
                MochySeekBar(value: seeking ?? player.position, duration: player.duration, editing: { seeking = $0 },
                             commit: { value in player.seek(value); seeking = nil })
                HStack {
                    Text(time(seeking ?? player.position))
                    Spacer()
                    Text(time(player.duration)).accessibilityIdentifier("playback-duration")
                }.font(MochyUI.font(11, relative: .caption2)).monospacedDigit().foregroundStyle(.white.opacity(0.72))
            }
        }.foregroundStyle(.white)
    }

    private var transport: some View {
        HStack(spacing: 0) {
            MochySkipButton(backwards: true, action: player.previous)
            Button(action: player.toggle) {
                Group {
                    if player.loading { MochyLoadingDots(label: "Loading track") }
                    else { MochyPlayGlyph(playing: player.playing) }
                }.frame(maxWidth: .infinity, minHeight: 72)
            }.accessibilityLabel(player.playing ? "Pause" : "Play")
            MochySkipButton { player.next() }
        }.buttonStyle(MochyPressStyle(scale: 0.88))
    }

    private func pagesCard(_ track: Track) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            dots
            Button { show(.lyrics) } label: { MiniLyricsTicker(track: track) }
                .accessibilityLabel("Open synced lyrics")
            HStack(spacing: 12) {
                Button { show(.lyrics) } label: { Label("Lyrics", systemImage: "quote.bubble").frame(maxWidth: .infinity) }
                Button { show(.queue) } label: { Label("Queue", systemImage: "list.bullet").frame(maxWidth: .infinity) }
                RoutePicker().frame(width: 39, height: 42).accessibilityLabel("AirPlay")
            }.font(MochyUI.font(13, .semibold))
        }
        .padding(.horizontal, 17).padding(.top, 17).padding(.bottom, 11)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 23, topTrailingRadius: 23)
                .fill(Color(hex: 0x292638).opacity(0.66))
                .matchedGeometryEffect(id: "page-surface", in: playerPageMotion)
        }
        .overlay { UnevenRoundedRectangle(topLeadingRadius: 23, topTrailingRadius: 23).strokeBorder(.white.opacity(0.10)) }
        .buttonStyle(.plain)
        .scaleEffect(y: reduceMotion ? 1 : 1 + pagePull / 450, anchor: .bottom)
        .offset(y: reduceMotion ? 0 : -pagePull * 0.45)
        .animation(motion.animate(.interpolatingSpring(stiffness: 280, damping: 33.47)), value: pagePull == 0)
        .simultaneousGesture(DragGesture(minimumDistance: 18)
            .updating($pagePull) { drag, state, _ in
                if abs(drag.translation.height) > abs(drag.translation.width) {
                    state = min(100, max(0, -drag.translation.height))
                }
            }
            .onEnded { drag in
                guard abs(drag.translation.height) > abs(drag.translation.width) else { return }
                if -drag.predictedEndTranslation.height > 61 { show(.lyrics) }
            })
    }

    private var dots: some View {
        HStack(spacing: 7) {
            ForEach(Panel.allCases, id: \.rawValue) { item in
                Button { show(item) } label: {
                    Circle().fill(.white.opacity(item == panel ? 0.98 : 0.28))
                        .frame(width: item == panel ? 8 : 6, height: item == panel ? 8 : 6)
                        .frame(width: 13, height: 18)
                }.buttonStyle(.plain)
                    .accessibilityLabel(item == .player ? "Player" : item == .lyrics ? "Lyrics page" : "Queue page")
                    .accessibilityAddTraits(item == panel ? .isSelected : [])
            }
        }
    }

    private func playerPage<Content: View>(_ track: Track, title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 17) {
                Cover(track: track, size: 55).matchedGeometryEffect(id: "artwork", in: playerPageMotion)
                VStack(alignment: .leading, spacing: 4) {
                    Text(track.title).font(MochyUI.font(16, .bold)).lineLimit(1)
                        .accessibilityIdentifier("lyrics-track-title")
                    Text(track.artist).font(MochyUI.font(12)).foregroundStyle(.white.opacity(0.72)).lineLimit(1)
                }.matchedGeometryEffect(id: "title-block", in: playerPageMotion)
                Spacer()
            }.padding(.horizontal, 36).padding(.top, 47)
            dots.padding(.leading, 38).padding(.top, 53).padding(.bottom, 16)
            if panel == .queue {
                Text(title).font(MochyUI.font(21, .semibold)).padding(.horizontal, 36).padding(.bottom, 8)
            }
            content()
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 23, topTrailingRadius: 23)
                .fill(Color(hex: 0x292638).opacity(0.09))
                .matchedGeometryEffect(id: "page-surface", in: playerPageMotion)
                .allowsHitTesting(false)
        }
        .simultaneousGesture(DragGesture(minimumDistance: 46).onEnded { value in
            guard abs(value.translation.width) > abs(value.translation.height) else { return }
            if value.translation.width < -70 { show(panel == .lyrics ? .queue : .player) }
            else if value.translation.width > 70 { show(panel == .queue ? .lyrics : .player) }
        })
    }

    private var queue: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(Array(player.queue.enumerated()), id: \.offset) { index, track in
                    Button { player.select(index) } label: {
                        HStack(spacing: 12) {
                            Cover(track: track, size: 47)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(track.title).font(MochyUI.font(15, .semibold)).lineLimit(1)
                                Text(track.artist).font(MochyUI.font(12)).foregroundStyle(.white.opacity(0.64)).lineLimit(1)
                            }
                            Spacer()
                            if index == player.index { Image(systemName: "waveform").accessibilityLabel("Current track") }
                        }.frame(minHeight: 52).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .contextMenu {
                            Button("Remove from queue", role: .destructive) { player.remove(at: IndexSet(integer: index)) }
                        }
                }
            }.padding(.horizontal, 33).padding(.bottom, 16)
        }.scrollIndicators(.hidden)
    }

    private func show(_ page: Panel) {
        guard page != panel else { return }
        cardTransition = page == .player || panel == .player
        let animation: Animation
        if page == .player { animation = .interpolatingSpring(stiffness: 280, damping: 33.47) }
        else if panel == .player { animation = .interpolatingSpring(stiffness: 230, damping: 24.87) }
        else { animation = .timingCurve(0.4, 0, 0.2, 1, duration: 0.42) }
        withAnimation(motion.animate(animation)) { panel = page }
    }

    private func cycleRepeat() {
        switch player.repeatMode {
        case .off: player.repeatMode = .all
        case .all: player.repeatMode = .one
        case .one: player.repeatMode = .off
        }
    }

    private func time(_ seconds: Double) -> String {
        guard seconds.isFinite, (0..<1e9).contains(seconds) else { return "0:00" }
        return String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
    }
}

private struct MochySeekBar: View {
    let value: Double
    let duration: Double
    let editing: (Double?) -> Void
    let commit: (Double) -> Void
    @Environment(\.mochyMotion) private var motion
    private var reduceMotion: Bool { !motion.enabled }
    @GestureState private var touching = false
    @State private var stretch: CGFloat = 0

    var body: some View {
        GeometryReader { frame in
            let proportion = duration > 0 ? min(1, max(0, value / duration)) : 0
            let trackHeight: CGFloat = touching && !reduceMotion ? 11 : 6
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.24))
                Capsule().fill(.white).frame(width: max(0, frame.size.width * proportion))
            }.frame(height: trackHeight)
                .scaleEffect(x: 1 + abs(stretch) / max(1, frame.size.width), y: 1, anchor: stretch < 0 ? .trailing : .leading)
                .animation(motion.animate(.interpolatingSpring(stiffness: 420, damping: 18.45)), value: touching)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .updating($touching) { _, state, _ in state = duration > 0 }
                    .onChanged { change in
                        guard duration > 0 else { return }
                        let x = change.location.x
                        let next = time(x, in: frame.size.width)
                        if !reduceMotion { stretch = min(12, max(-12, (x - min(frame.size.width, max(0, x))) * 0.22)) }
                        editing(next)
                    }
                    .onEnded { change in
                        if duration > 0 { commit(time(change.location.x, in: frame.size.width)) }
                        resetDrag()
                    })
        }
        .frame(height: 25)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Playback position")
        .accessibilityIdentifier("playback-seek")
        .accessibilityValue(duration > 0 ? (value / duration).formatted(.percent.precision(.fractionLength(0))) : "Unknown")
        .accessibilityAdjustableAction { direction in
            guard duration > 0 else { return }
            if direction == .increment { commit(min(value + 5, duration)) }
            else if direction == .decrement { commit(max(value - 5, 0)) }
        }
        .onChange(of: touching) { _, active in if !active { resetDrag() } }
    }

    private func resetDrag() {
        editing(nil)
        withAnimation(motion.animate(.interpolatingSpring(stiffness: 420, damping: 18.45))) { stretch = 0 }
    }

    private func time(_ x: CGFloat, in width: CGFloat) -> Double {
        Double(max(0, min(1, x / max(1, width)))) * duration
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
