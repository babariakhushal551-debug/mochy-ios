import SwiftUI
import UIKit

struct DiscoveryScreen: View {
    private struct HeroCycle: Equatable {
        let ids: [String]
        let motion: MochyMotion
    }

    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @AppStorage("discovery.cache.v1") private var cache = Data()
    @State private var home: [CatalogShelf] = []
    @State private var explore: [CatalogShelf] = []
    @State private var picked: [CatalogShelf] = []
    @State private var heroIndex: Int? = 0
    @State private var heroVisible = true
    @Environment(\.mochyMotion) private var motion
    private var reduceMotion: Bool { !motion.enabled }
    @State private var loading = false
    @State private var loaded = false
    @State private var failed = false
    var openSearch: () -> Void
    var openProfile: () -> Void

    var body: some View {
        GeometryReader { frame in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    heroArea(height: max(320, min(620, (frame.size.height + frame.safeAreaInsets.top) * 0.61)),
                             topInset: frame.safeAreaInsets.top)
                    VStack(alignment: .leading, spacing: 25) {
                        if !recent.isEmpty { CatalogRail(title: "Recently Played", entries: recent.map(CatalogEntry.track)) }
                        ForEach(picked) { shelf in
                            CatalogRail(title: shelf.title, entries: shelf.entries)
                        }
                        ForEach(Array(visibleShelves.enumerated()), id: \.offset) { _, shelf in
                            CatalogRail(title: shelf.title, entries: shelf.entries)
                        }
                        if !explore.isEmpty {
                            NavigationLink {
                                HomeExploreScreen(shelves: explore)
                            } label: {
                                MochyPageCard(title: "Explore", detail: nil, icon: "safari")
                            }.buttonStyle(.plain)
                                .padding(.horizontal, MochyUI.margin)
                        }
                    }.padding(.bottom, 14).mochyLaunchRise(2)
                }
            }
            .scrollIndicators(.hidden)
            .coordinateSpace(name: "mochy-home-scroll")
            .ignoresSafeArea(edges: .top)
        }
        .foregroundStyle(.white)
        .background(MochyUI.page.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await reload() }
        .task { if !loaded { await reload() } }
        .task(id: seeds.map(\.id)) { await loadPicks(seeds) }
        .task(id: HeroCycle(ids: heroes.map(\.entry.id), motion: motion)) {
            heroIndex = 0
            guard !reduceMotion && heroes.count > 1 else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(5500)) } catch { return }
                guard !Task.isCancelled else { return }
                guard heroVisible, !heroes.isEmpty else { continue }
                withAnimation(motion.animate(.timingCurve(0.32, 0, 0.15, 1, duration: 1.15))) {
                    heroIndex = ((heroIndex ?? 0) + 1) % heroes.count
                }
            }
        }
    }

    private var visibleShelves: [CatalogShelf] {
        home + explore.filter { $0.title.localizedCaseInsensitiveContains("trending") ||
                                $0.title.localizedCaseInsensitiveContains("new albums") }
    }

    private struct HeroCard {
        let entry: CatalogEntry
        let reason: String
    }

    private var heroes: [HeroCard] {
        var seen = Set<String>()
        let own = recent.map { HeroCard(entry: .track($0), reason: "Recently played") }
        let shelves = (picked + visibleShelves).flatMap { shelf in
            shelf.entries.prefix(2).map { HeroCard(entry: $0, reason: shelf.title) }
        }
        let unique = (own + shelves).filter { $0.entry.artwork != nil && seen.insert($0.entry.id).inserted }
        return Array(unique.prefix(7))
    }

    private var seeds: [Track] { ListeningTaste(library.data).seeds(in: library.data) }

    private var recent: [Track] {
        var seen = Set<String>()
        let unique = library.data.history.filter { seen.insert($0.trackID).inserted }
        return Array(unique.lazy.compactMap { library.data.tracks[$0.trackID] }.prefix(14))
    }

    private func heroArea(height: CGFloat, topInset: CGFloat) -> some View {
        ZStack(alignment: .top) {
            if !heroes.isEmpty {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 0) {
                        ForEach(Array(heroes.enumerated()), id: \.element.entry.id) { index, card in
                            featured(card).containerRelativeFrame(.horizontal).id(index)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $heroIndex)
            } else if failed {
                VStack(spacing: 14) {
                    Text("Couldn’t load music").font(MochyUI.font(19, .semibold))
                    Button("Try again") { Task { await reload() } }
                    Button("Search", action: openSearch)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                RoundedRectangle(cornerRadius: 0).fill(
                    LinearGradient(colors: [MochyUI.tileHigh, .black], startPoint: .top, endPoint: .bottom)
                ).overlay { MochyLoadingDots(label: "Loading music") }
                    .mochyLaunchRise(0)
            }
            HStack {
                MochyGlyph(name: "MochyMark", width: 27, height: 28)
                    .mochyLaunchMark()
                    .padding(.leading, 3)
                Spacer()
                ProfileAvatar(action: openProfile)
            }
            .foregroundStyle(.white)
            .padding(.leading, MochyUI.margin).padding(.trailing, MochyUI.margin - 4)
            .padding(.top, topInset + 12)
        }
        .frame(height: height)
        .background {
            GeometryReader { geometry in
                let onScreen = geometry.frame(in: .named("mochy-home-scroll")).minY >= -height * 0.08
                Color.clear.onChange(of: onScreen, initial: true) { _, visible in heroVisible = visible }
            }
        }
        .accessibilityIdentifier("mochy-home-hero")
    }

    private func featured(_ card: HeroCard) -> some View {
        let entry = card.entry
        return GeometryReader { geometry in
            ZStack(alignment: .bottomLeading) {
                CatalogArtwork(url: entry.artwork, artist: false, pixels: 1200)
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                LinearGradient(stops: [.init(color: .black.opacity(0.55), location: 0),
                                       .init(color: .clear, location: 0.36),
                                       .init(color: .black.opacity(0.35), location: 0.62),
                                       .init(color: .black, location: 1)],
                               startPoint: .top, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 4) {
                    if !card.reason.isEmpty {
                        Text(card.reason).font(MochyUI.font(15, .semibold))
                            .foregroundStyle(.white.opacity(0.69)).lineLimit(1)
                    }
                    Text(entry.title).font(MochyUI.font(24, .bold, relative: .title2)).tracking(-0.9).lineLimit(2)
                    CatalogEntryAction(entry: entry) {
                        HStack(spacing: 5) {
                            if entry.track != nil { Image(systemName: "play.fill").font(.system(size: 10)) }
                            Text(entry.track == nil ? "View" : "Play").font(MochyUI.font(14, .semibold))
                            if entry.track == nil { Image(systemName: "arrow.right").font(.system(size: 11, weight: .medium)) }
                        }
                        .foregroundStyle(Color(hex: 0x2F2F2F))
                        .padding(.horizontal, 16).frame(height: 32)
                        .background(Color.white.opacity(0.68), in: Capsule())
                    }
                    .padding(.top, 7)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, MochyUI.margin + 7)
                .padding(.bottom, 40)
            }
            .clipped()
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

private struct HomeExploreScreen: View {
    let shelves: [CatalogShelf]

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 25) {
                ForEach(shelves) { shelf in CatalogRail(title: shelf.title, entries: shelf.entries) }
            }.padding(.vertical, 18)
        }
        .foregroundStyle(.white)
        .background(MochyUI.page.ignoresSafeArea())
        .navigationTitle("Explore")
    }
}

struct CategoryChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(MochyUI.font(14, .semibold))
                .padding(.horizontal, 15).padding(.vertical, 9)
                .foregroundStyle(selected ? .black : .white)
                .background(selected ? Color.white : MochyUI.tileHigh, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct CatalogArtwork: View {
    let url: URL?
    let artist: Bool
    var pixels = 380

    var body: some View {
        RemoteArtwork(url: url, pixels: pixels) {
                Rectangle()
                    .fill(LinearGradient(colors: [Color(red: 0.25, green: 0.18, blue: 0.36),
                                                  Color(red: 0.13, green: 0.12, blue: 0.18)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay { Image(systemName: artist ? "person.crop.circle" : "music.note").font(.title2).foregroundStyle(.white) }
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
    @AppStorage(CoverRounding.key) private var rounding = CoverRounding.standard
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
                        Text(title).font(MochyUI.font(17, .semibold, relative: .headline))
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }.buttonStyle(.plain).padding(.horizontal, MochyUI.margin)
            }
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 13) {
                    ForEach(entries.prefix(16)) { entry in
                        CatalogEntryAction(entry: entry) {
                            VStack(alignment: .leading, spacing: 5) {
                                CatalogArtwork(url: entry.artwork, artist: entry.isArtist)
                                    .frame(width: 132, height: 132)
                                    .clipShape(RoundedRectangle(cornerRadius: entry.isArtist ? 66 : CoverRounding.radius(rounding)))
                                Text(entry.title).font(MochyUI.font(14, .semibold)).lineLimit(2)
                                if !entry.detail.isEmpty {
                                    Text(entry.detail).font(MochyUI.font(12)).foregroundStyle(MochyUI.secondary).lineLimit(1)
                                }
                            }.frame(width: 132, alignment: .leading)
                        }.accessibilityLabel(entry.title + (entry.detail.isEmpty ? "" : ", " + entry.detail))
                    }
                }.padding(.horizontal, MochyUI.margin)
            }.scrollIndicators(.hidden)
        }
    }

}

struct CatalogEntryRow: View {
    @AppStorage(CoverRounding.key) private var rounding = CoverRounding.standard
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
                        .clipShape(RoundedRectangle(cornerRadius: entry.isArtist ? 24 : CoverRounding.radius(rounding, scale: 0.56, cap: 20)))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.title).font(MochyUI.font(14, .semibold)).lineLimit(2)
                        if !entry.detail.isEmpty {
                            Text(entry.detail).font(MochyUI.font(12)).foregroundStyle(MochyUI.secondary).lineLimit(1)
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
