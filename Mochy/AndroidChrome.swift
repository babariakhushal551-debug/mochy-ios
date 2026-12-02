import SwiftUI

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
            .frame(width: width, height: height ?? width).accessibilityHidden(true)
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
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(MochyUI.placeholder))
                .font(MochyUI.font(15))
                .foregroundStyle(.white)
                .focused($focused)
                .submitLabel(.search)
                .onSubmit { focused = false }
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

struct MochyLoadingDots: View {
    let label: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.12, paused: reduceMotion)) { context in
            let tick = Int((context.date.timeIntervalSinceReferenceDate * 4).truncatingRemainder(dividingBy: 3))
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
                MochyGlyph(name: kind == .play ? "ChromePlay" : kind == .pause ? "ChromePause" : "ChromeSkip",
                           width: kind == .next || kind == .previous ? 19 : 21)
                    .scaleEffect(x: kind == .previous ? -1 : 1, y: 1)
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
    let title: String
    let detail: String
    var artwork: URL? = nil
    @ViewBuilder var actions: () -> Actions
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { frame in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    header(height: min(460, max(260, (frame.size.height + frame.safeAreaInsets.top) * 0.56)))
                    content()
                }.padding(.bottom, 14)
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea(edges: artwork == nil ? [] : .top)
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

    @ViewBuilder private func header(height: CGFloat) -> some View {
        if let artwork {
            GeometryReader { frame in
                ZStack(alignment: .bottomLeading) {
                    CatalogArtwork(url: artwork, artist: false)
                        .frame(width: frame.size.width, height: frame.size.height)
                        .clipped()
                    LinearGradient(stops: [.init(color: .black.opacity(0.34), location: 0),
                                           .init(color: .clear, location: 0.38),
                                           .init(color: .black.opacity(0.60), location: 0.69),
                                           .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom)
                    titleAndActions
                }.clipped()
            }.frame(height: height)
        } else {
            titleAndActions.padding(.top, 60)
        }
    }

    private var titleAndActions: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(MochyUI.font(34, .bold, relative: .largeTitle)).tracking(-1.2)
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
