import SwiftUI

struct NavigationHighlight: View {
    let tab: Int
    let slot: CGFloat
    @Environment(\.mochyMotion) private var motion
    @State private var leading: CGFloat?
    @State private var trailing: CGFloat?

    var body: some View {
        let start = leading ?? CGFloat(tab)
        let end = trailing ?? CGFloat(tab)
        Capsule().fill(Color.white.opacity(0.102))
            .frame(width: max(0, (end + 1 - start) * slot - 4), height: 48)
            .offset(x: 8 + start * slot)
            .onAppear {
                leading = CGFloat(tab)
                trailing = CGFloat(tab)
            }
            .onChange(of: tab) { previous, current in
                let lead = Animation.spring(response: 0.24, dampingFraction: 0.82)
                let trail = Animation.spring(response: 0.37, dampingFraction: 0.82)
                withAnimation(motion.animate(current > previous ? trail : lead)) { leading = CGFloat(current) }
                withAnimation(motion.animate(current > previous ? lead : trail)) { trailing = CGFloat(current) }
            }
    }
}

struct MochyPressStyle: ButtonStyle {
    let scale: CGFloat
    @Environment(\.mochyMotion) private var motion
    private var reduceMotion: Bool { !motion.enabled }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1)
            .animation(motion.animate(.spring(response: 0.22, dampingFraction: 0.68)), value: configuration.isPressed)
    }
}

struct MochyPlayGlyph: View {
    let playing: Bool
    var compact = false
    @Environment(\.mochyMotion) private var motion
    private var reduceMotion: Bool { !motion.enabled }
    @State private var showsPause: Bool?
    @State private var squash = 1.0

    var body: some View {
        MochyTransportIcon(kind: (showsPause ?? playing) ? .pause : .play, compact: compact)
            .scaleEffect(squash)
            .task(id: [playing, motion.enabled]) {
                guard let showsPause, !reduceMotion else {
                    self.showsPause = playing
                    squash = 1
                    return
                }
                if showsPause != playing {
                    withAnimation(motion.animate(.easeIn(duration: 0.11))) { squash = 0.5 }
                    do { try await Task.sleep(for: .seconds(motion.seconds(0.11))) } catch { return }
                    guard !Task.isCancelled else { return }
                    self.showsPause = playing
                }
                withAnimation(motion.animate(.spring(response: 0.31, dampingFraction: 0.34))) { squash = 1 }
            }
    }
}

// Android TransportIcons.kt cycles the same three triangles through each skip.
struct MochySkipButton: View {
    var backwards = false
    var compact = false
    var action: () -> Void
    @Environment(\.mochyMotion) private var motion
    private var reduceMotion: Bool { !motion.enabled }
    @State private var cycle = 0.0

    var body: some View {
        Button {
            if !reduceMotion {
                withAnimation(motion.animate(.interpolatingSpring(stiffness: 320, damping: 21.47))) { cycle += 1 }
            }
            action()
        } label: {
            SkipTriangles(phase: cycle, compact: compact)
                .scaleEffect(x: backwards ? -1 : 1, y: 1)
                .frame(maxWidth: .infinity, minHeight: compact ? 44 : 72)
                .contentShape(Rectangle())
        }
        .buttonStyle(MochyPressStyle(scale: 0.88))
        .accessibilityLabel(backwards ? "Previous track" : "Next track")
    }
}

private struct SkipTriangles: View, Animatable {
    var phase: Double
    let compact: Bool
    var animatableData: Double {
        get { phase }
        set { phase = newValue }
    }

    var body: some View {
        let value = max(0, phase)
        let progress = value - floor(value)
        let step: CGFloat = compact ? 7 : 20
        return ZStack(alignment: .leading) {
            triangle.opacity(min(1, progress * 2.5)).scaleEffect(progress)
            triangle.offset(x: step * progress)
            triangle.opacity(1 - progress).scaleEffect(1 - progress).offset(x: step * (1 + 0.8 * progress))
        }
        .frame(width: compact ? 19 : 53, height: compact ? 14 : 43, alignment: .leading)
    }

    private var triangle: some View {
        MochyGlyph(name: "TransportSkip", width: compact ? 12 : 33, height: compact ? 14 : 38)
    }
}

// The portrait values are shared by Mochy's Android Search, Library and Settings screens.
enum MochyUI {
    static let page = Color.black
    static let field = Color(hex: 0x141416)
    static let focused = Color(hex: 0x1E1E21)
    static let tile = Color(hex: 0x121214)
    static let tileHigh = Color(hex: 0x1C1C1F)
    static let divider = Color(hex: 0x232326)
    static let secondary = Color(hex: 0x9A9AA0)
    static let placeholder = Color(hex: 0x77777D)
    static let margin: CGFloat = 24

    enum Weight: String { case regular = "Regular", medium = "Medium", semibold = "SemiBold", bold = "Bold" }

    static func font(_ size: CGFloat, _ weight: Weight = .regular, relative: Font.TextStyle = .body) -> Font {
        .custom("Inter24pt-" + weight.rawValue, size: size, relativeTo: relative)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
                  blue: Double(hex & 255) / 255)
    }
}

struct MochyGlyph: View {
    let name: String
    var width: CGFloat = 24
    var height: CGFloat? = nil

    var body: some View {
        Image(name).renderingMode(.template).resizable().scaledToFit()
            .frame(width: width, height: height ?? width)
    }
}

struct ProfileAvatar: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            MochyGlyph(name: "AndroidPerson", width: 15)
                .foregroundStyle(Color.white.opacity(0.74))
                .frame(width: 36, height: 36)
                .background(MochyUI.tileHigh, in: Circle())
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.plain).accessibilityLabel("Profile")
    }
}

struct MochyScreenHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            Text(title).font(MochyUI.font(34, .bold, relative: .largeTitle)).tracking(-1.45)
                .lineLimit(1).minimumScaleFactor(0.65).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            trailing()
        }
        .foregroundStyle(.white)
        .frame(minHeight: 62)
        .padding(.leading, MochyUI.margin)
        .padding(.trailing, MochyUI.margin - 4)
    }
}

struct MochySearchField: View {
    let placeholder: String
    let identifier: String
    @Binding var text: String
    var requestFocus: Int = 0
    var dismissFocus: Int = 0
    var onFocusChanged: ((Bool) -> Void)?
    var submit: ((String) -> Void)?
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(MochyUI.placeholder))
                .font(MochyUI.font(15))
                .foregroundStyle(.white)
                .focused($focused)
                .submitLabel(.search)
                .onSubmit { submit?(text); focused = false }
                .autocorrectionDisabled()
                .accessibilityLabel(placeholder)
                .accessibilityIdentifier(identifier)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(MochyUI.secondary).frame(width: 32, height: 42)
                }.buttonStyle(.plain).accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 17).padding(.trailing, text.isEmpty ? 17 : 8)
        .frame(minHeight: 48)
        .background(focused ? MochyUI.focused : MochyUI.field, in: Capsule())
        .onChange(of: requestFocus) { _, _ in focused = true }
        .onChange(of: dismissFocus) { _, _ in focused = false }
        .onChange(of: focused) { _, value in onFocusChanged?(value) }
    }
}

struct MochySectionHeading: View {
    let title: String
    var divider = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(MochyUI.font(21, .semibold, relative: .title3)).tracking(-0.55)
                .foregroundStyle(.white).accessibilityAddTraits(.isHeader)
            if divider { Rectangle().fill(MochyUI.divider).frame(height: 1) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

// LibraryImport.kt scrolls one set of four services every 10.4 seconds.
struct LibraryProviderMarquee: View {
    @Environment(\.mochyMotion) private var motion
    private var reduceMotion: Bool { !motion.enabled }
    @Environment(\.scenePhase) private var scenePhase
    @State private var start = Date()
    private let providers = ["ProviderSpotify", "ProviderApple", "ProviderTidal", "ProviderYouTube"]

    var body: some View {
        GeometryReader { area in
            let setWidth: CGFloat = 70 * CGFloat(providers.count)
            let sets = Int(ceil(area.size.width / setWidth)) + 1
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || scenePhase != .active)) { frame in
                let elapsed = max(0, frame.date.timeIntervalSince(start)) * motion.rate
                let travel = reduceMotion ? 0 : setWidth * elapsed.truncatingRemainder(dividingBy: 10.4) / 10.4
                HStack(spacing: 14) {
                    ForEach(0..<(sets * providers.count), id: \.self) { index in
                        Image(providers[index % providers.count]).resizable().scaledToFill()
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 15))
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .offset(x: -travel)
            }
        }
        .frame(height: 56)
        .clipped()
        .accessibilityHidden(true)
        .onAppear { start = Date() }
    }
}

struct MochyLoadingDots: View {
    let label: String
    @Environment(\.mochyMotion) private var motion
    private var reduceMotion: Bool { !motion.enabled }

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.12, paused: reduceMotion)) { context in
            let tick = motion.enabled ? Int((context.date.timeIntervalSinceReferenceDate * 4 * motion.rate).truncatingRemainder(dividingBy: 3)) : 0
            HStack(spacing: 6) {
                ForEach(0..<3) { index in
                    Circle().fill(Color.white.opacity(index == tick ? 0.86 : 0.25)).frame(width: 6, height: 6)
                }
            }
        }.accessibilityLabel(label)
    }
}

struct MochyPageCard: View {
    let title: String
    let detail: String?
    let icon: String

    var body: some View {
        HStack(spacing: 13) {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold))
                .frame(width: 40, height: 40).background(.white.opacity(0.12), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(MochyUI.font(15, .semibold))
                if let detail { Text(detail).font(MochyUI.font(12)).foregroundStyle(MochyUI.secondary) }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14).padding(.vertical, 9)
        .frame(minHeight: 61)
        .background(MochyUI.tileHigh, in: RoundedRectangle(cornerRadius: 20))
        .contentShape(RoundedRectangle(cornerRadius: 20))
    }
}

struct MochyTransportIcon: View {
    enum Kind { case play, pause, previous, next }
    let kind: Kind
    var compact = false

    var body: some View {
        Group {
            if compact {
                if kind == .next || kind == .previous {
                    ZStack(alignment: .leading) {
                        MochyGlyph(name: "TransportSkip", width: 12, height: 14)
                        MochyGlyph(name: "TransportSkip", width: 12, height: 14).offset(x: 7)
                    }.frame(width: 19, height: 14, alignment: .leading)
                        .scaleEffect(x: kind == .previous ? -1 : 1, y: 1)
                } else {
                    MochyGlyph(name: kind == .play ? "ChromePlay" : "ChromePause", width: 21)
                }
            } else {
                switch kind {
                case .play:
                    MochyGlyph(name: "TransportPlay", width: 40, height: 44).offset(x: 4.3)
                case .pause:
                    HStack(spacing: 5) {
                        Capsule().frame(width: 12, height: 43)
                        Capsule().frame(width: 12, height: 43)
                    }
                case .previous, .next:
                    ZStack(alignment: .leading) {
                        MochyGlyph(name: "TransportSkip", width: 33, height: 38)
                        MochyGlyph(name: "TransportSkip", width: 33, height: 38).offset(x: 20)
                    }
                    .frame(width: 53, height: 43, alignment: .leading)
                    .scaleEffect(x: kind == .previous ? -1 : 1, y: 1)
                }
            }
        }.accessibilityHidden(true)
    }
}

struct MochyDetailSurface<Actions: View, Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(PlaylistAppearance.key) private var selectedAppearance = PlaylistAppearance.flow
    @AppStorage(CoverRounding.key) private var rounding = CoverRounding.standard
    let title: String
    let detail: String
    var artwork: URL? = nil
    var followsPlaylistAppearance = false
    @ViewBuilder var actions: () -> Actions
    @ViewBuilder var content: () -> Content

    private var appearance: PlaylistAppearance { followsPlaylistAppearance ? selectedAppearance : .flow }

    var body: some View {
        GeometryReader { frame in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    header(height: min(460, max(260, (frame.size.height + frame.safeAreaInsets.top) * 0.56)),
                           width: frame.size.width)
                    content()
                }.padding(.bottom, 14)
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea(edges: artwork != nil && appearance == .flow ? .top : [])
            .overlay(alignment: .topLeading) {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.left").font(.system(size: 16, weight: .semibold))
                        .frame(width: 46, height: 38)
                        .background(MochyUI.focused.opacity(0.87), in: Capsule())
                        .frame(minHeight: 44)
                }.buttonStyle(.plain).accessibilityLabel("Back")
                    .padding(.leading, MochyUI.margin).padding(.top, 4)
            }
        }
        .foregroundStyle(.white)
        .background(MochyUI.page.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
    }

    @ViewBuilder private func header(height: CGFloat, width: CGFloat) -> some View {
        if let artwork, appearance == .classic {
            VStack(spacing: 0) {
                let size = min(width * 0.72, 340)
                CatalogArtwork(url: artwork, artist: false, pixels: 900)
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: CoverRounding.radius(rounding)))
                    .accessibilityHidden(true)
                    .padding(.bottom, 22)
                titleAndActions
            }
            .padding(.top, 78)
            .background(alignment: .top) {
                CatalogArtwork(url: artwork, artist: false, pixels: 300)
                    .frame(height: sizeForBackdrop(width)).clipped()
                    .blur(radius: 42).opacity(0.29)
                    .mask(LinearGradient(colors: [.white, .white, .clear], startPoint: .top, endPoint: .bottom))
                    .allowsHitTesting(false)
            }
            .clipped()
            .accessibilityIdentifier("playlist-header-classic")
        } else if let artwork, appearance == .flow {
            GeometryReader { frame in
                ZStack(alignment: .bottomLeading) {
                    CatalogArtwork(url: artwork, artist: false, pixels: 1200)
                        .frame(width: frame.size.width, height: frame.size.height)
                        .clipped()
                    LinearGradient(stops: [.init(color: .black.opacity(0.34), location: 0),
                                           .init(color: .clear, location: 0.38),
                                           .init(color: .black.opacity(0.60), location: 0.69),
                                           .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom)
                    titleAndActions
                }.clipped()
            }.frame(height: height)
                .accessibilityIdentifier("playlist-header-flow")
        } else {
            titleAndActions.padding(.top, appearance == .minimal ? 78 : 60)
                .accessibilityIdentifier(appearance == .minimal ? "playlist-header-minimal" : "playlist-header")
        }
    }

    private func sizeForBackdrop(_ width: CGFloat) -> CGFloat { min(width * 0.72, 340) + 175 }

    private var titleAndActions: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(MochyUI.font(appearance == .minimal ? 32 : 34, .bold, relative: .largeTitle)).tracking(-1.2)
                .lineLimit(2).accessibilityAddTraits(.isHeader)
            if !detail.isEmpty {
                Text(detail).font(MochyUI.font(13)).foregroundStyle(.white.opacity(0.62)).lineLimit(2)
            }
            actions().padding(.top, 9)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, MochyUI.margin).padding(.bottom, 15)
    }
}

struct MochyDetailActions: View {
    let play: () -> Void
    let shuffle: () -> Void

    var body: some View {
        HStack(spacing: 9) {
            Button(action: play) {
                HStack(spacing: 8) {
                    MochyTransportIcon(kind: .play, compact: true)
                    Text("Play").font(MochyUI.font(15, .semibold))
                }.padding(.horizontal, 16).frame(height: 42)
                    .foregroundStyle(Color(hex: 0x2F2F2F))
                    .background(.white.opacity(0.78), in: Capsule())
            }
            Button(action: shuffle) {
                Image(systemName: "shuffle").font(.system(size: 17, weight: .medium))
                    .frame(width: 42, height: 42)
                    .background(.white.opacity(0.13), in: Circle())
            }.accessibilityLabel("Shuffle")
        }.buttonStyle(.plain)
    }
}
