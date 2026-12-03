import SwiftUI

enum CustomisationPreference {
    static let elementBlur = "elementBlur"
    static let playerStatusBar = "playerStatusBar"
    static let swipeDownAnywhere = "playerSwipeDownAnywhere"
}

private struct ElementFocus: ViewModifier {
    var radius: CGFloat
    func body(content: Content) -> some View { content.blur(radius: radius) }
}

extension AnyTransition {
    static func elementFocus(radius: CGFloat) -> AnyTransition {
        .modifier(active: ElementFocus(radius: radius), identity: ElementFocus(radius: 0))
    }
}

struct CustomisationScreen: View {
    @State private var query = ""
    @AppStorage("appearance") private var appearance = "Dark"
    @AppStorage("playerStyle") private var playerStyle = "Artwork"
    @AppStorage(CustomisationPreference.swipeDownAnywhere) private var swipeDownAnywhere = false

    private enum Section: String, CaseIterable {
        case theme = "theme system light dark"
        case cover = "cover rounding corner radius square rounded art"
        case playlist = "playlist styles flow classic minimal header album"
        case player = "player styles flagship compact"
        case home = "home styles mochyy listen now hop in hero"
        case elementBlur = "element blur lyrics lines cover zoom titles menus page swipes"
        case animation = "animation speed motion transitions off faster slower"
        case lyrics = "lyrics animation style 1 2 boring plain glow wave translation"
        case topBar = "top bar status bar player clock battery icons hide"
        case gesture = "gesture swipe down anywhere close player"

        func matches(_ query: String) -> Bool {
            query.lowercased().split(whereSeparator: \.isWhitespace).allSatisfy { rawValue.contains($0) }
        }
    }

    var body: some View {
        GeometryReader { frame in
            let wide = frame.size.width >= 600 && frame.size.width > frame.size.height
            let shown = Section.allCases.filter { $0.matches(query) }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Customize").font(MochyUI.font(34, .bold, relative: .largeTitle))
                        .accessibilityAddTraits(.isHeader)
                    MochySearchField(placeholder: "Search settings", identifier: "customisation-search", text: $query)
                    if shown.isEmpty {
                        Text("Nothing matches “\(query)”").foregroundStyle(.white.opacity(0.6))
                    } else if wide {
                        HStack(alignment: .top, spacing: 20) {
                            sections(shown.enumerated().compactMap { $0.offset % 2 == 0 ? $0.element : nil })
                            sections(shown.enumerated().compactMap { $0.offset % 2 == 1 ? $0.element : nil })
                        }
                    } else {
                        sections(shown)
                    }
                }
                .padding(.horizontal, MochyUI.margin)
                .padding(.bottom, 32)
                .frame(maxWidth: wide ? 1080 : 680)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .foregroundStyle(.white)
        .background(MochyUI.page.ignoresSafeArea())
        .navigationTitle("Customisation")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func sections(_ sections: [Section]) -> some View {
        LazyVStack(alignment: .leading, spacing: 22) {
            ForEach(sections, id: \.self) { section in
                if section != sections.first { Divider().overlay(.white.opacity(0.09)) }
                content(section)
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func content(_ section: Section) -> some View {
        switch section {
        case .theme:
            Picker("Theme", selection: $appearance) {
                ForEach(["System", "Light", "Dark"], id: \.self) { Text($0) }
            }.pickerStyle(.segmented)
        case .cover:
            CoverRoundingSection()
        case .playlist:
            PlaylistStyleSection()
        case .player:
            VStack(alignment: .leading, spacing: 10) {
                Text("Player styles").font(MochyUI.font(24, .bold))
                Picker("Player style", selection: $playerStyle) {
                    Text("Flagship").tag("Artwork")
                    Text("Compact").tag("Compact")
                }.pickerStyle(.segmented)
            }
        case .home:
            HomeStyleSection()
        case .elementBlur:
            ElementBlurSection()
        case .animation:
            AnimationSettingsSection()
        case .lyrics:
            LyricsAppearanceSection()
        case .topBar:
            PlayerStatusBarSection()
        case .gesture:
            VStack(alignment: .leading, spacing: 12) {
                Text("Gesture").font(MochyUI.font(24, .bold))
                Toggle("Swipe down anywhere to close", isOn: $swipeDownAnywhere)
                    .tint(.gray).padding(18)
                    .background(Color(hex: 0x1C1C1E), in: RoundedRectangle(cornerRadius: 22))
                    .accessibilityIdentifier("player-swipe-down-anywhere")
            }
        }
    }
}

enum CoverRounding {
    static let key = "thumbnailCornerRadius"
    static let standard = 25.0
    static let maximum = 45.0

    static func radius(_ value: Double, scale: Double = 1, cap: Double = 45) -> CGFloat {
        CGFloat(min(cap, min(maximum, max(0, value)) * scale))
    }
}

enum PlaylistAppearance: String, CaseIterable {
    case flow = "Flow"
    case classic = "Classic"
    case minimal = "Minimal"

    static let key = "playlistStyle"
}

enum HomeAppearance: String, CaseIterable {
    case mochyy = "Mochyy"
    case listenNow = "Listen now"
    case hopIn = "Hop in"

    static let key = "homeStyle"
}

private struct HomeStyleSection: View {
    @AppStorage(HomeAppearance.key) private var selection = HomeAppearance.mochyy
    @AppStorage(CoverRounding.key) private var rounding = CoverRounding.standard

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Home styles").font(MochyUI.font(24, .bold)).accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                HStack(spacing: 11) {
                    ForEach(HomeAppearance.allCases, id: \.self) { style in
                        Button {
                            selection = style
                        } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(style.rawValue).font(MochyUI.font(15, .semibold))
                                    .padding([.leading, .top], 22)
                                Spacer(minLength: 10)
                                preview(style)
                            }
                            .frame(width: 160, height: 187, alignment: .leading)
                            .background(Color(hex: 0x1C1C1E), in: RoundedRectangle(cornerRadius: 22))
                            .overlay {
                                RoundedRectangle(cornerRadius: 22)
                                    .strokeBorder(selection == style ? .white.opacity(0.9) : .clear, lineWidth: 2)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selection == style ? .isSelected : [])
                        .accessibilityIdentifier("home-style-\(style.rawValue)")
                    }
                }
            }.scrollIndicators(.hidden)
        }
    }

    private func preview(_ style: HomeAppearance) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if style == .mochyy {
                RoundedRectangle(cornerRadius: 4).fill(.white.opacity(0.28)).frame(height: 66)
                    .overlay(alignment: .bottomLeading) { bar(width: 45).padding(6) }
            } else {
                bar(width: style == .listenNow ? 54 : 34)
                if style == .listenNow {
                    ForEach(0..<3) { _ in
                        HStack(spacing: 5) {
                            tile.frame(width: 14, height: 14)
                            bar(width: 29)
                        }
                    }
                } else {
                    ForEach(0..<2) { _ in
                        HStack(spacing: 5) {
                            tile.frame(height: 24)
                            tile.frame(height: 24)
                        }
                    }
                }
            }
            bar(width: 36)
            HStack(spacing: 5) {
                tile.frame(height: 17)
                tile.frame(height: 17)
                tile.frame(height: 17)
            }
        }
        .padding(10)
        .frame(width: 108, height: 126, alignment: .topLeading)
        .background(Color(hex: 0x2B2B2D))
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 15, topTrailingRadius: 15))
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.trailing, 12)
        .accessibilityHidden(true)
    }

    private var tile: some View {
        RoundedRectangle(cornerRadius: CoverRounding.radius(rounding, scale: 0.2))
            .fill(.white.opacity(0.28))
    }

    private func bar(width: CGFloat) -> some View {
        Capsule().fill(.white.opacity(0.54)).frame(width: width, height: 4)
    }
}

struct CoverRoundingSection: View {
    @AppStorage(CoverRounding.key) private var value = CoverRounding.standard

    private var radius: CGFloat { CoverRounding.radius(value) }
    private var isDefault: Bool { abs(value - CoverRounding.standard) < 0.5 }
    private var label: String { "\(Int(radius.rounded()))px" }

    var body: some View {
        VStack(spacing: 11) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Text("Cover rounding").font(MochyUI.font(15, .semibold))
                    Button {
                        value = CoverRounding.standard
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .opacity(isDefault ? 0.25 : 0.8)
                    .disabled(isDefault)
                    .accessibilityLabel("Reset cover rounding")
                }
                Spacer(minLength: 14)
                Text(label).font(MochyUI.font(32, .bold))
                    .accessibilityIdentifier("cover-rounding-value")
                    .padding(.bottom, 24)
            }
            .padding(.leading, 22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 186)
            .background(alignment: .topTrailing) {
                // CustomisationCards.kt draws the cover corner and its guide at the upper right.
                Canvas { context, size in
                    let x = size.width - 146
                    let y = CGFloat(135)
                    let corner = CGPoint(x: x + radius, y: y - radius)
                    var cover = Path()
                    cover.move(to: CGPoint(x: x, y: 0))
                    cover.addLine(to: CGPoint(x: x, y: corner.y))
                    cover.addQuadCurve(to: CGPoint(x: corner.x, y: y), control: CGPoint(x: x, y: y))
                    cover.addLine(to: CGPoint(x: size.width, y: y))
                    cover.addLine(to: CGPoint(x: size.width, y: 0))
                    cover.closeSubpath()
                    context.fill(cover, with: .color(Color(hex: 0xD9D9D9)))

                    var arc = Path()
                    arc.move(to: CGPoint(x: x - 19, y: corner.y - 12))
                    arc.addLine(to: CGPoint(x: x - 19, y: corner.y))
                    arc.addRelativeArc(center: corner, radius: radius + 19,
                                       startAngle: .degrees(180), delta: .degrees(-90))
                    arc.addLine(to: CGPoint(x: corner.x + 12, y: y + 19))
                    context.stroke(arc, with: .color(.white), style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                }
                .accessibilityHidden(true)
            }
            .background(Color(hex: 0x1C1C1E))
            .clipShape(RoundedRectangle(cornerRadius: 22))

            VStack(alignment: .leading, spacing: 4) {
                Text("customize it").font(MochyUI.font(13, .bold))
                CustomisationSlider(title: "Cover rounding", value: label, fraction: radius / 45, enabled: true,
                                    change: { value = Double($0) * CoverRounding.maximum },
                                    adjust: { direction in
                    value = Double(CoverRounding.radius(value + (direction == .increment ? 5 : -5)))
                })
                .accessibilityIdentifier("cover-rounding-slider")
                .sensoryFeedback(.selection, trigger: Int((radius / 5).rounded()))
                HStack {
                    Text("square")
                    Spacer()
                    Text("more rounded")
                }
                .font(MochyUI.font(9, .medium)).foregroundStyle(.white.opacity(0.5))
            }
            .padding(.horizontal, 22).padding(.top, 16).padding(.bottom, 12)
            .background(Color(hex: 0x1C1C1E), in: RoundedRectangle(cornerRadius: 20))
        }
    }
}

struct PlaylistStyleSection: View {
    @AppStorage(PlaylistAppearance.key) private var selection = PlaylistAppearance.flow
    @AppStorage(CoverRounding.key) private var rounding = CoverRounding.standard

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Playlist styles").font(MochyUI.font(24, .bold)).accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                HStack(spacing: 11) {
                    ForEach(PlaylistAppearance.allCases, id: \.self) { style in
                        Button {
                            selection = style
                        } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(style.rawValue).font(MochyUI.font(15, .semibold))
                                    .padding([.leading, .top], 22)
                                Spacer(minLength: 10)
                                preview(style)
                            }
                            .frame(width: 160, height: 187, alignment: .leading)
                            .background(Color(hex: 0x1C1C1E), in: RoundedRectangle(cornerRadius: 22))
                            .overlay {
                                RoundedRectangle(cornerRadius: 22)
                                    .strokeBorder(selection == style ? .white.opacity(0.9) : .clear, lineWidth: 2)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selection == style ? .isSelected : [])
                        .accessibilityIdentifier("playlist-style-\(style.rawValue.lowercased())")
                    }
                }
            }.scrollIndicators(.hidden)
        }
    }

    private func preview(_ style: PlaylistAppearance) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if style == .classic {
                RoundedRectangle(cornerRadius: CoverRounding.radius(rounding, scale: 0.28, cap: 14))
                    .fill(.white.opacity(0.3)).frame(width: 58, height: 58)
                    .frame(maxWidth: .infinity)
            } else if style == .flow {
                Spacer()
            }
            Capsule().fill(.white.opacity(0.75)).frame(width: 55, height: 5)
            if style == .minimal {
                ForEach(0..<4) { _ in
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: CoverRounding.radius(rounding, scale: 0.12))
                            .fill(.white.opacity(0.3)).frame(width: 12, height: 12)
                        Capsule().fill(.white.opacity(0.45)).frame(width: 30, height: 3)
                    }
                }
            } else {
                Capsule().fill(.white.opacity(0.35)).frame(width: 35, height: 4)
            }
        }
        .padding(12)
        .frame(width: 108, height: 126, alignment: .topLeading)
        .background(style == .flow ?
                    AnyShapeStyle(.linearGradient(colors: [Color(hex: 0x636365), Color(hex: 0x3F3F41)],
                                                   startPoint: .top, endPoint: .bottom)) :
                    AnyShapeStyle(Color(hex: 0x2B2B2D)))
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 15, topTrailingRadius: 15))
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.trailing, 12)
        .accessibilityHidden(true)
    }
}

struct LyricsAppearanceSection: View {
    @AppStorage(LyricMotionStyle.key) private var selection = LyricMotionStyle.rise
    @AppStorage(LyricMotionStyle.translationKey) private var translation = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Lyrics animation").font(MochyUI.font(24, .bold)).accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                HStack(spacing: 11) {
                    ForEach(LyricMotionStyle.allCases, id: \.self) { style in
                        Button {
                            selection = style
                        } label: {
                            VStack(alignment: .leading, spacing: 12) {
                                Text(style.rawValue).font(MochyUI.font(15, .semibold))
                                LyricStylePreview(style: style)
                            }
                            .padding(16).frame(width: 195, height: 157, alignment: .topLeading)
                            .background(Color(hex: 0x1C1C1E), in: RoundedRectangle(cornerRadius: 22))
                            .overlay {
                                RoundedRectangle(cornerRadius: 22)
                                    .strokeBorder(selection == style ? .white.opacity(0.9) : .clear, lineWidth: 2)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selection == style ? .isSelected : [])
                        .accessibilityIdentifier("lyrics-style-\(style.rawValue)")
                    }
                }
            }.scrollIndicators(.hidden)
            Toggle(isOn: $translation) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Translation").font(MochyUI.font(15, .semibold))
                    Text("Show matching translated video captions when available")
                        .font(MochyUI.font(12)).foregroundStyle(.white.opacity(0.55))
                }
            }
            .tint(.gray).padding(18)
            .background(Color(hex: 0x1C1C1E), in: RoundedRectangle(cornerRadius: 22))
            .accessibilityIdentifier("lyrics-appearance-translation")
        }
    }
}

private struct LyricStylePreview: View {
    let style: LyricMotionStyle
    @Environment(\.mochyMotion) private var motion
    @Environment(\.scenePhase) private var phase
    @AppStorage(CustomisationPreference.elementBlur) private var elementBlur = true
    @State private var start = Date()

    private static let sample = Lyrics("""
        [00:00.00]<00:00.00>if <00:00.32>i <00:00.64>am <00:00.96>a <00:01.28>stone
        [00:01.70]<00:01.70>would <00:02.03>you <00:02.36>still <00:02.69>love <00:03.02>me?
        [00:03.90]<00:03.90>of <00:04.21>course, <00:04.52>what <00:04.83>do <00:05.14>you <00:05.45>mean <00:05.76>my <00:06.07>love
        """).lines

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !motion.enabled || phase != .active)) { frame in
            let elapsed = max(0, frame.date.timeIntervalSince(start)) * motion.rate
            let time = motion.enabled ? elapsed.truncatingRemainder(dividingBy: 7.4) : 2.85
            let active = Self.sample.lastIndex { $0.seconds <= time } ?? 0
            VStack(alignment: .leading, spacing: 9) {
                ForEach(Self.sample) { line in
                    style.highlighted(line, at: time, reduced: !motion.enabled)
                        .opacity(line.id == active ? 1 : 0.54)
                        .shadow(color: line.id == active && style.glows && motion.enabled && elementBlur ?
                                .white.opacity(0.22) : .clear, radius: 3)
                        .frame(maxWidth: .infinity, alignment: line.id == 1 ? .trailing : .leading)
                }
            }.font(MochyUI.font(11, .bold))
        }
        .accessibilityHidden(true)
    }
}

private struct PlayerStatusBarSection: View {
    @AppStorage(CustomisationPreference.playerStatusBar) private var shown = false
    @Environment(\.mochyMotion) private var motion

    var body: some View {
        CustomisationEffectCard(title: "Top Bar on player",
                                detail: "Show the clock and icons over the open player",
                                identifier: "player-status-bar", enabled: $shown) {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Capsule().fill(.white).frame(width: 18, height: 5)
                    Spacer()
                    Image(systemName: "wifi").font(.system(size: 8))
                    Image(systemName: "battery.75percent").font(.system(size: 8))
                }
                .opacity(shown ? 1 : 0)
                .offset(y: shown ? 0 : -8)
                .animation(motion.animate(.easeInOut(duration: 0.26)), value: shown)
                RoundedRectangle(cornerRadius: 8)
                    .fill(.linearGradient(colors: [Color(hex: 0x636365), Color(hex: 0x3F3F41)],
                                          startPoint: .top, endPoint: .bottom))
                    .frame(height: 63)
                Capsule().fill(.white.opacity(0.54)).frame(width: 36, height: 4)
            }
            .padding(10)
        }
    }
}

private struct ElementBlurSection: View {
    @AppStorage(CustomisationPreference.elementBlur) private var enabled = true
    @Environment(\.mochyMotion) private var motion
    @Environment(\.scenePhase) private var phase
    @State private var start = Date()

    var body: some View {
        CustomisationEffectCard(title: "Element blur", detail: "Lyrics, cover zoom, titles, menus and page swipes",
                                identifier: "element-blur", enabled: $enabled) {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !motion.enabled || phase != .active)) { frame in
                let transition = motion.seconds(0.7)
                let elapsed = max(0, frame.date.timeIntervalSince(start))
                let stage = elapsed.truncatingRemainder(dividingBy: transition * 2 + 1.4)
                let focus = motion.enabled ? min(1, max(0, min(stage / transition, 1 - (stage - transition - 0.9) / transition))) : 1
                Circle().fill(.white).frame(width: 26, height: 26)
                    .scaleEffect(0.62 + 0.38 * focus)
                    .opacity(0.35 + 0.65 * focus)
                    .blur(radius: enabled ? (1 - focus) * 10 : 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .offset(y: -14)
            }
        }
    }
}

private struct CustomisationEffectCard<Preview: View>: View {
    let title: String
    let detail: String
    let identifier: String
    @Binding var enabled: Bool
    @ViewBuilder var preview: () -> Preview

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: $enabled) {
                Text(title).font(MochyUI.font(15, .semibold))
            }.tint(.gray).accessibilityIdentifier(identifier)
            Text(detail).font(MochyUI.font(10, .medium)).foregroundStyle(.white.opacity(0.5))
                .padding(.trailing, 144)
            Spacer(minLength: 0)
        }
        .padding(.leading, 22).padding(.trailing, 18).padding(.top, 16)
        .frame(minHeight: 187)
        .overlay(alignment: .bottomTrailing) {
            preview()
                .frame(width: 133, height: 129, alignment: .top)
                .background(Color(hex: 0x2B2B2D))
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 15, topTrailingRadius: 15))
                .overlay {
                    LinearGradient(stops: [.init(color: .clear, location: 0.72), .init(color: Color(hex: 0x1C1C1E), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
                .padding(.trailing, 18)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
        .background(Color(hex: 0x1C1C1E), in: RoundedRectangle(cornerRadius: 22))
    }
}
