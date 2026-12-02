import SwiftUI
import UIKit

struct DiscoveryScreen: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @AppStorage("username") private var username = ""
    @AppStorage("discovery.cache.v1") private var cache = Data()
    @State private var home: [CatalogShelf] = []
    @State private var explore: [CatalogShelf] = []
    @State private var picked: [CatalogShelf] = []
    @State private var exploring = false
    @State private var loading = false
    @State private var loaded = false
    @State private var failed = false
    var openSearch: () -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 25) {
                HStack(spacing: 8) {
                    CategoryChip(title: "For you", selected: !exploring) { exploring = false }
                    CategoryChip(title: "Explore", selected: exploring) { exploring = true }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 20)
                if let hero { featured(hero) }
                if !exploring {
                    if !recent.isEmpty { CatalogRail(title: "Recently played", entries: recent.map(CatalogEntry.track)) }
                    ForEach(picked) { shelf in
                        CatalogRail(title: shelf.title, entries: shelf.entries)
                    }
                }
                ForEach(Array(visibleShelves.enumerated()), id: \.offset) { _, shelf in
                    CatalogRail(title: shelf.title, entries: shelf.entries)
                }
                if visibleShelves.isEmpty {
                    if loading {
                        ProgressView("Loading music…").frame(maxWidth: .infinity).padding(34)
                    } else if failed {
                        ContentUnavailableView {
                            Label("Couldn’t load music", systemImage: "wifi.exclamationmark")
                        } actions: {
                            Button("Try again") { Task { await reload() } }
                            Button("Search", action: openSearch)
                        }
                    }
                }
            }
            .padding(.top, 12)
            .padding(.bottom, 22)
        }
        .navigationTitle("Home")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Image("MochyMark").resizable().scaledToFit().frame(width: 25, height: 26)
                    .foregroundStyle(.primary).accessibilityHidden(true)
            }
            ToolbarItem(placement: .principal) {
                Text(username.nonEmpty.map { "Hi, \($0)" } ?? "Mochy").font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .refreshable { await reload() }
        .task {
            if !loaded { await reload() }
        }
        .task(id: seeds.map(\.id)) {
            await loadPicks(seeds)
        }
    }

    private var visibleShelves: [CatalogShelf] {
        if exploring { return explore }
        return home + explore.filter { $0.title.localizedCaseInsensitiveContains("trending") ||
                                       $0.title.localizedCaseInsensitiveContains("new albums") }
    }

    private var hero: CatalogEntry? {
        ((!exploring ? picked : []) + visibleShelves).lazy.flatMap(\.entries).first(where: { $0.artwork != nil })
    }

    private var seeds: [Track] { ListeningTaste(library.data).seeds(in: library.data) }

    private var recent: [Track] {
        var seen = Set<String>()
        return Array(library.data.history.lazy.filter { seen.insert($0.trackID).inserted }
            .compactMap { library.data.tracks[$0.trackID] }.prefix(14))
    }

    private func featured(_ entry: CatalogEntry) -> some View {
        CatalogEntryAction(entry: entry) {
            GeometryReader { geometry in
                CatalogArtwork(url: entry.artwork, artist: false)
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                    .overlay(alignment: .bottomLeading) {
                        LinearGradient(colors: [.clear, .black.opacity(0.94)], startPoint: .top, endPoint: .bottom)
                        VStack(alignment: .leading, spacing: 7) {
                            Text(entry.title).font(.title.bold()).lineLimit(2)
                            if !entry.detail.isEmpty {
                                Text(entry.detail).font(.subheadline).lineLimit(1).foregroundStyle(.white.opacity(0.86))
                            }
                            Label(entry.track == nil ? "View" : "Play", systemImage: entry.track == nil ? "arrow.right" : "play.fill")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 15).padding(.vertical, 9)
                                .background(.white, in: Capsule()).foregroundStyle(.black)
                                .padding(.top, 4)
                        }.foregroundStyle(.white).padding(20)
                    }
            }
            .frame(height: 355)
        }
    }

    private func loadPicks(_ seeds: [Track]) async {
        let taste = ListeningTaste(library.data)
        let fetched = await withTaskGroup(of: (Int, [Track]).self) { group in
            for (index, seed) in seeds.enumerated() {
                group.addTask { (index, (try? await Catalog.related(to: seed)) ?? []) }
            }
            var rows: [(Int, [Track])] = []
            for await row in group { rows.append(row) }
            return rows.sorted { $0.0 < $1.0 }
        }
        guard !Task.isCancelled else { return }
        var shown: [Track] = []
        picked = fetched.compactMap { index, candidates in
            let songs = taste.station(candidates, after: shown + seeds, limit: 10)
            guard songs.count >= 4 else { return nil }
            shown.append(contentsOf: songs)
            return CatalogShelf(id: index, title: "Because you played \(seeds[index].title)",
                               entries: songs.map(CatalogEntry.track))
        }
    }

    private func reload() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        if home.isEmpty { home = (try? JSONDecoder().decode([CatalogShelf].self, from: cache)) ?? [] }
        async let homeRequest = Catalog.discovery(explore: false)
        async let exploreRequest = Catalog.discovery(explore: true)
        if let fresh = try? await homeRequest, !fresh.isEmpty, !Task.isCancelled {
            home = fresh
            if let encoded = try? JSONEncoder().encode(fresh) { cache = encoded }
        }
        if let fresh = try? await exploreRequest, !Task.isCancelled { explore = fresh }
        if !Task.isCancelled {
            loaded = !home.isEmpty || !explore.isEmpty
            failed = !loaded
        }
    }
}

struct CategoryChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 15).padding(.vertical, 9)
                .foregroundStyle(selected ? Color(uiColor: .systemBackground) : .primary)
                .background(selected ? Color.primary : Color.primary.opacity(0.09), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct CatalogArtwork: View {
    let url: URL?
    let artist: Bool

    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image { image.resizable().scaledToFill() }
            else {
                Rectangle()
                    .fill(LinearGradient(colors: [Color(red: 0.25, green: 0.18, blue: 0.36),
                                                  Color(red: 0.13, green: 0.12, blue: 0.18)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay { Image(systemName: artist ? "person.crop.circle" : "music.note").font(.title2).foregroundStyle(.white) }
            }
        }.accessibilityHidden(true)
    }
}

struct CatalogEntryAction<LabelContent: View>: View {
    @EnvironmentObject private var player: Player
    let entry: CatalogEntry
    @ViewBuilder let label: () -> LabelContent

    var body: some View {
        switch entry {
        case .track(let track):
            Button { player.startRadio(track) } label: { label() }.buttonStyle(.plain)
        case .collection(let collection):
            NavigationLink { CollectionScreen(collection: collection) } label: { label() }.buttonStyle(.plain)
        }
    }
}

struct CatalogRail: View {
    let title: String
    let entries: [CatalogEntry]

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            if !title.isEmpty {
                NavigationLink {
                    List {
                        ForEach(entries) { CatalogEntryRow(entry: $0, tracks: []) }
                    }.navigationTitle(title)
                } label: {
                    HStack {
                        Text(title).font(.title3.bold())
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }.buttonStyle(.plain).padding(.horizontal, 20)
            }
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 13) {
                    ForEach(entries.prefix(16)) { entry in
                        CatalogEntryAction(entry: entry) {
                            VStack(alignment: .leading, spacing: 5) {
                                CatalogArtwork(url: entry.artwork, artist: entry.isArtist)
                                    .frame(width: 138, height: 138)
                                    .clipShape(RoundedRectangle(cornerRadius: entry.isArtist ? 69 : 13))
                                Text(entry.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                                if !entry.detail.isEmpty {
                                    Text(entry.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }.frame(width: 138, alignment: .leading)
                        }.accessibilityLabel(entry.title + (entry.detail.isEmpty ? "" : ", " + entry.detail))
                    }
                }.padding(.horizontal, 20)
            }.scrollIndicators(.hidden)
        }
    }

}

struct CatalogEntryRow: View {
    let entry: CatalogEntry
    let tracks: [Track]
    var radio = true

    var body: some View {
        switch entry {
        case .track(let track):
            TrackRow(track: track, context: tracks, radio: radio)
        case .collection(let collection):
            NavigationLink { CollectionScreen(collection: collection) } label: {
                HStack(spacing: 12) {
                    CatalogArtwork(url: entry.artwork, artist: entry.isArtist)
                        .frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: entry.isArtist ? 24 : 7))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                        if !entry.detail.isEmpty {
                            Text(entry.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
            }
        }
    }
}

private extension CatalogEntry {
    var isArtist: Bool {
        if case .collection(let collection) = self { return collection.filter == .artists }
        return false
    }
}
